"""Calendarios y límites de la fuente OCDS de ARCE."""

from datetime import datetime, timezone


# ARCE documenta la transformación de datos históricos desde 2002.
FIRST_EVENT_YEAR = 2002
FIRST_SNAPSHOT_YEAR = 2015
LEGACY_EVENT_CEILING = 2027


def iso_stamp(value):
    if not isinstance(value, str):
        return None
    try:
        return datetime.fromisoformat(value.replace('Z', '+00:00'))
    except ValueError:
        return None


def snapshot_year(value):
    stamp = iso_stamp(value)
    if stamp is None or 'T' not in value or stamp.tzinfo is None:
        raise ValueError('Fecha de release inválida o sin zona')
    year = stamp.astimezone(timezone.utc).year
    if year < FIRST_SNAPSHOT_YEAR:
        raise ValueError('Fecha de release anterior al alcance de snapshots admitido')
    return year


def event_ceiling(year):
    return max(LEGACY_EVENT_CEILING, year + 1)


def event_date(value, only_date=False, *, max_year=LEGACY_EVENT_CEILING, require_zone=False):
    """Devuelve el valor normalizado y el motivo si el valor informado se excluye."""
    if value is None or value == '':
        return None, None
    stamp = iso_stamp(value)
    if stamp is None:
        return None, 'fecha_invalida'
    if stamp.year < FIRST_EVENT_YEAR or (max_year is not None and stamp.year > max_year):
        return None, 'fecha_fuera_de_cobertura'
    if require_zone and stamp.tzinfo is None:
        return None, 'fecha_sin_zona'
    return (stamp.date().isoformat() if only_date else stamp.isoformat()), None
