"""Proyecta una captura OCDS en PostgreSQL local y conserva su evidencia."""

import argparse
from collections import Counter, defaultdict
from decimal import Decimal
from functools import partial
import gzip
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time
import tracemalloc

from complete_archives import records
from pilot_compile import canonical, classify_changes, compile_releases, release_date
from prepare_2026 import date


def sha(data):
    return hashlib.sha256(data).hexdigest()


def sql_text(value):
    return "convert_from(decode('" + value.encode().hex() + "','hex'),'UTF8')"


def sql_json(value):
    return sql_text(canonical(value)) + '::jsonb'


def decode(value):
    return json.loads(value, parse_float=Decimal)


class LocalPostgres:
    def __init__(self, args):
        self.command = [args.psql, '-XqAt', '-v', 'ON_ERROR_STOP=1', '-w',
                        '-h', '127.0.0.1', '-p', str(args.port), '-U', 'pilot_owner', '-d', 'compradata_pilot']
        self.env = {k: v for k, v in os.environ.items() if not k.upper().startswith('PG')}
        self.env.update(PGCLIENTENCODING='UTF8', PGPASSWORD=args.password_file.read_text().strip())
        cluster = os.path.normcase(str(args.cluster.resolve())).replace('\\', '/')
        folder = "replace(current_setting('data_directory'),chr(92),'/')"
        if os.name == 'nt':
            folder = 'lower(' + folder + ')'
        self.guard = ("DO $pilot$ BEGIN IF " + folder + " <> " + sql_text(cluster) +
                      " THEN RAISE EXCEPTION 'Cluster distinto al autorizado'; END IF; END $pilot$;\n")

    def run(self, script):
        result = subprocess.run(self.command, input=self.guard + script, capture_output=True,
                                text=True, encoding='utf-8', env=self.env, timeout=90)
        if result.returncode:
            # El error puede incluir contenido original de una compra.
            raise RuntimeError(result.stderr.strip())
        return result.stdout.strip()


def read_capture(path, feed_only):
    manifest = decode(path.read_bytes())
    if manifest.get('schema_version') != 1 or manifest.get('status') not in {'completed', 'partial'}:
        raise ValueError('El manifiesto no corresponde a una captura finalizada')
    events = defaultdict(list)
    errors = list(manifest.get('errors', []))
    for entry in manifest['artifacts']:
        if entry['kind'] != 'release' or not entry['valid'] or (feed_only and entry.get('origin') != 'feed'):
            continue
        try:
            artifact = (path.parent / entry['path']).resolve()
            if not artifact.is_relative_to(path.parent.resolve() / 'raw'):
                raise ValueError('Ruta de artefacto fuera de raw')
            size = entry['size_bytes']
            if not isinstance(size, int) or not 0 <= size <= 32 * 1024 * 1024:
                raise ValueError('Tamaño de artefacto fuera del límite del piloto')
            with gzip.open(artifact, 'rb') as compressed:
                raw = compressed.read(size + 1)
            if len(raw) != size or sha(raw) != entry['sha256']:
                raise ValueError('Tamaño o huella de origen no coincide')
            release, = decode(raw)['releases']
            expected = 'ocds-yfs5dr-' + str(entry['procedure_id'])
            if release['ocid'] != expected or release['id'] != entry['release_id']:
                raise ValueError('El paquete no identifica la compra y release solicitados')
            if not isinstance(release.get('tag'), list) or not all(isinstance(tag, str) for tag in release['tag']):
                raise ValueError('Etiquetas de release inválidas')
            release_date(release['date'])
            events[expected].append((release, entry['path']))
        except (OSError, ValueError, KeyError, TypeError) as error:
            errors.append({'artifact': entry['path'], 'procedure_id': entry['procedure_id'], 'message': str(error)})
    blocked = {'ocds-yfs5dr-' + str(e['procedure_id']) for e in errors if e.get('procedure_id')}
    return manifest, events, errors, blocked


def read_baseline(paths, ocids):
    found = {}
    for path in paths:
        with path.open('rb') as original:
            digest = hashlib.file_digest(original, 'sha256').hexdigest()
        with gzip.open(path, 'rb') as original:
            for line in original:
                candidate = decode(line)
                ocid = candidate['ocid']
                if ocid not in ocids:
                    continue
                if ocid in found:
                    raise ValueError(f'OCID repetido en la línea base: {ocid}')
                found[ocid] = [digest, candidate]
    return found


def snapshot(db, ocids):
    wanted = sql_json(sorted(ocids))
    return decode(db.run(f"""
WITH ids AS (SELECT jsonb_array_elements_text({wanted}) AS ocid)
SELECT jsonb_build_object(
    'revision', coalesce((SELECT max(id) FROM pilot_ocds.execution), 0),
    'baseline', coalesce((SELECT jsonb_object_agg(b.ocid,jsonb_build_array(b.source_sha256,b.document))
                          FROM pilot_ocds.baseline b JOIN ids USING(ocid)), '{{}}'),
    'projection', coalesce((SELECT jsonb_object_agg(p.ocid,p.document)
                            FROM pilot_ocds.projection p JOIN ids USING(ocid)), '{{}}'),
    'releases', coalesce((SELECT jsonb_agg(jsonb_build_array(r.payload_sha256,r.document))
                          FROM pilot_ocds.release r JOIN ids USING(ocid)), '[]'));
"""))


def apply(db, manifest_path, feed_only, baseline_paths):
    start = time.perf_counter()
    cpu = time.process_time()
    tracemalloc.start()
    manifest, events, errors, blocked = read_capture(manifest_path, feed_only)
    state = snapshot(db, events)
    baseline = read_baseline(baseline_paths, events)
    versions = defaultdict(dict)
    for digest, event in state['releases']:
        versions[event['ocid']][digest] = event
    changes = Counter()
    stats = Counter()
    queries = []
    differences = []
    run_id = sql_text(manifest['run_id'])
    for ocid, entries in sorted(events.items()):
        identity = sql_text(ocid)
        previous_baseline = state['baseline'].get(ocid)
        seed = baseline.get(ocid)
        if seed and previous_baseline and seed != previous_baseline:
            errors.append({'ocid': ocid, 'message': 'Cambio de línea base previamente registrada'})
            blocked.add(ocid)
        protected = previous_baseline or seed
        base = protected[1] if protected else None
        if seed and not previous_baseline:
            queries.append(f'INSERT INTO pilot_ocds.baseline VALUES ({identity},{sql_text(seed[0])},{sql_json(base)});')
        fresh_tags = set()
        for event, artifact in entries:
            digest = sha(canonical(event).encode())
            if digest in versions[ocid]:
                stats['repeated_releases'] += 1
                continue
            versions[ocid][digest] = event
            stats['new_releases'] += 1
            fresh_tags.update(event.get('tag') or [])
            stamp = release_date(event['date']).isoformat()
            queries.append(f'INSERT INTO pilot_ocds.release VALUES ({identity},{sql_text(event["id"])},'
                           f'{sql_text(stamp)}::timestamptz,{sql_text(digest)},{run_id},'
                           f'{sql_text(artifact)},{sql_json(event)});')
            if base and base.get('date') and release_date(event['date']) < release_date(base['date']):
                stats['releases_before_baseline'] += 1
        if ocid in blocked:
            continue
        try:
            releases = list(versions[ocid].values())
            compiled = compile_releases(releases, baseline=base)
            standard = compile_releases(releases, baseline=base, strict=True)
            normalized = records(compiled, None, False, parse_date=partial(date, max_year=None))
            before = state['projection'].get(ocid, base)
            delta = classify_changes(before, compiled, tags=fresh_tags)
        except (ValueError, KeyError, TypeError, AttributeError) as error:
            errors.append({'ocid': ocid, 'message': str(error)})
            blocked.add(ocid)
            continue
        if standard != compiled:
            stats['conservative_differences'] += 1
        if compiled != state['projection'].get(ocid):
            stats['updated_projections'] += 1
            queries.append(f'INSERT INTO pilot_ocds.projection VALUES ({identity},{sql_json(compiled)},{sql_json(normalized)})'
                           ' ON CONFLICT (ocid) DO UPDATE SET document=excluded.document, normalized=excluded.normalized;')
        for diff in delta:
            changes[diff['kind']] += 1
            differences.append(f'INSERT INTO pilot_ocds.difference VALUES (currval(\'pilot_ocds.execution_id_seq\'),'
                               f'{identity},{sql_json(diff)});')
    _, memory = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    summary = {'phase': 'feed' if feed_only else 'history', 'capture_status': manifest['status'],
               'year': manifest['year'], 'month': manifest['month'], 'selected_ocids': len(events),
               'stats': stats, 'changes': changes, 'errors': errors, 'blocked_ocids': sorted(blocked),
               'python_peak_traced_bytes': memory, 'prepare_seconds': round(time.perf_counter() - start, 4),
               'python_cpu_seconds': round(time.process_time() - cpu, 4)}
    revision = state['revision']
    db.run(f"""BEGIN;
LOCK TABLE pilot_ocds.execution IN EXCLUSIVE MODE;
DO $pilot$ BEGIN IF (SELECT coalesce(max(id),0) FROM pilot_ocds.execution) <> {revision:d}
THEN RAISE EXCEPTION 'Estado modificado durante el cálculo. Reintentar'; END IF; END $pilot$;
INSERT INTO pilot_ocds.execution(captured_run,summary) VALUES ({run_id},{sql_json(summary)});
""" + '\n'.join(queries + differences) + '\nCOMMIT;')
    summary['total_seconds'] = round(time.perf_counter() - start, 4)
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--psql', default='psql')
    parser.add_argument('--port', default=55498, type=int)
    parser.add_argument('--cluster', required=True, type=Path)
    parser.add_argument('--password-file', required=True, type=Path)
    parser.add_argument('--manifest', required=True, type=Path)
    parser.add_argument('--feed-only', action='store_true')
    parser.add_argument('--baseline', action='append', type=Path, default=[])
    args = parser.parse_args()
    db = LocalPostgres(args)
    db.run((Path(__file__).resolve().parents[1] / 'sql/pilot_ocds.sql').read_text(encoding='utf-8'))
    summary = apply(db, args.manifest, args.feed_only, args.baseline)
    print(canonical(summary))
    return bool(summary['errors'] or summary['capture_status'] == 'partial')


if __name__ == '__main__':
    raise SystemExit(main())
