"""Compilación piloto de OCDS y comparación de cambios de negocio."""

from copy import deepcopy
from datetime import datetime, timezone
from decimal import Decimal
import json


META = {'ocid', 'id', 'date', 'tag', 'language'}
CANCELLATIONS = {'cancelled', 'canceled', 'withdrawn'}


def canonical(value):
    """JSON estable que conserva números decimales como números."""
    if isinstance(value, Decimal):
        if not value.is_finite():
            raise ValueError('Número no finito')
        return str(value)
    if isinstance(value, dict):
        return '{' + ','.join(canonical(k) + ':' + canonical(value[k]) for k in sorted(value)) + '}'
    if isinstance(value, (list, tuple)):
        return '[' + ','.join(map(canonical, value)) + ']'
    return json.dumps(value, ensure_ascii=True, allow_nan=False, separators=(',', ':'))


def release_date(value):
    if not isinstance(value, str) or 'T' not in value:
        raise ValueError('Fecha de release ausente o sin hora')
    parsed = datetime.fromisoformat(value.replace('Z', '+00:00'))
    if parsed.tzinfo is None:
        raise ValueError('Fecha de release sin zona horaria')
    return parsed.astimezone(timezone.utc)


def keyed(values):
    if values and all(isinstance(v, dict) and (type(v.get('id')) is int or isinstance(v.get('id'), str) and v['id']) for v in values):
        result = {value['id']: value for value in values}
        if len(result) != len(values):
            raise ValueError('IDs duplicados en un arreglo de objetos')
        return result
    return None


def merge(old, new, strict):
    if new is None and not strict and old is not None:
        return deepcopy(old)
    if isinstance(new, dict):
        result = deepcopy(old) if isinstance(old, dict) else {}
        for key, value in new.items():
            if strict and value is None:
                result.pop(key, None)
                continue
            result[key] = merge(result.get(key), value, strict)
        return result
    if isinstance(new, list):
        incoming = keyed(new)
        previous = keyed(old) if isinstance(old, list) else None
        if incoming is not None:
            if not strict and old and previous is None:
                raise ValueError('Identidad ambigua en el arreglo anterior')
            result = dict(previous or {})
            for key, value in incoming.items():
                result[key] = merge(result.get(key), value, strict)
            return list(result.values())
        if not new and (previous is not None or (not strict and old)):
            return deepcopy(old)
        if not strict and old and any(isinstance(value, dict) for value in new):
            raise ValueError('Arreglo de objetos sin identificadores estables')
    if not strict and old is not None and isinstance(old, (dict, list)) and not isinstance(new, type(old)):
        raise ValueError('Cambio incompatible en la estructura publicada')
    return deepcopy(new)


def compile_releases(releases, *, baseline=None, strict=False):
    """Combina releases por fecha. Por defecto protege campos históricos ambiguos.

    strict habilita comparación OCDS de nulos y listas por valor. Este compilador
    cubre la proyección ARCE ensayada, sin prometer todas las extensiones OCDS.
    """
    result = deepcopy(baseline) if baseline else {}
    ocid = result.get('ocid')
    cutoff = release_date(result['date']) if result.get('date') else None
    ordered = []
    versions = {}
    for event in releases:
        event_ocid = event.get('ocid')
        if not event_ocid or not isinstance(event.get('id'), str) or not event['id']:
            raise ValueError('OCID o ID de release ausente')
        if ocid and ocid != event_ocid:
            raise ValueError('No se pueden combinar releases de distintos OCID')
        ocid = event_ocid
        stamp = release_date(event.get('date'))
        key = (stamp, event['id'])
        payload = canonical(event)
        if key in versions:
            if versions[key] != payload:
                raise ValueError('Mismo ID y fecha con contenido diferente')
            continue
        versions[key] = payload
        if cutoff is None or stamp >= cutoff:
            ordered.append((stamp, event['id'], event))
    for _, _, event in sorted(ordered):
        result = merge(result, {k: v for k, v in event.items() if k not in META}, strict)
        result.update({k: deepcopy(v) for k, v in event.items() if k in META})
    return result


def classify_changes(before, after, *, tags=()):
    """Devuelve cambios en campos de negocio, sin ruido por metadatos u orden."""
    changes = []
    correction = any(isinstance(tag, str) and tag.lower().endswith(('update', 'amendment')) for tag in tags)

    def cancellation(old, new, path):
        if old != new and isinstance(new, str) and new.lower() in CANCELLATIONS:
            changes.append({'kind': 'cancellation', 'path': path, 'before': old, 'after': new})
            return True
        return False

    if before is None or before == {}:
        if after:
            changes.append({'kind': 'new', 'path': '/', 'before': None, 'after': after})
            cancellation(None, (after.get('tender') or {}).get('status'), '/tender/status')
            for key, award in (keyed(after.get('awards') or []) or {}).items():
                part = str(key).replace('~', '~0').replace('/', '~1')
                cancellation(None, award.get('status'), f'/awards/{part}/status')
        return changes

    def compare(old, new, path):
        if old == new:
            return
        if isinstance(new, dict) and (isinstance(old, dict) or old is None):
            for key in sorted(set(old or {}) | set(new)):
                if not path and key in META:
                    continue
                part = key.replace('~', '~0').replace('/', '~1')
                compare((old or {}).get(key), new.get(key), path + '/' + part)
            return
        if (old is None or isinstance(old, list)) and isinstance(new, list):
            old_ids, new_ids = keyed(old or []), keyed(new)
            if (old_ids is not None or not old) and (new_ids is not None or not new) and (old_ids or new_ids):
                for key in sorted(set(old_ids or {}) | set(new_ids or {}), key=canonical):
                    part = str(key).replace('~', '~0').replace('/', '~1')
                    previous = (old_ids or {}).get(key)
                    current = (new_ids or {}).get(key)
                    if previous is None:
                        changes.append({'kind': 'new', 'path': path + '/' + part, 'before': None, 'after': current})
                        if path == '/awards':
                            cancellation(None, current.get('status'), path + '/' + part + '/status')
                    else:
                        compare(previous, current, path + '/' + part)
                return
        kind = 'rectification' if correction or '/amendments' in path else 'modified'
        if not (path.endswith('/status') and cancellation(old, new, path)):
            changes.append({'kind': kind, 'path': path, 'before': old, 'after': new})

    compare(before, after, '')
    return changes
