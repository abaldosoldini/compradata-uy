"""Contrasta una captura con el ZIP anual ARCE, sin actualizar la proyección."""

import argparse
from collections import Counter, defaultdict
import hashlib
from pathlib import Path, PurePosixPath
from zipfile import ZipFile

from pilot_apply import decode, read_capture
from pilot_compile import canonical, release_date


def index_release(index, release):
    key = (release['ocid'], release['id'])
    index[key].add((release_date(release['date']), hashlib.sha256(canonical(release).encode()).hexdigest()))


def compare_archive(manifest_path, archive_path):
    manifest, events, errors, _ = read_capture(manifest_path, feed_only=True)
    year, month = manifest['year'], manifest['month']
    expected = {f'{prefix}-{month:02d}-{year}.json' for prefix in ('a', 'l')}
    annual = defaultdict(set)
    with archive_path.open('rb') as source:
        digest = hashlib.file_digest(source, 'sha256').hexdigest()
    with ZipFile(archive_path) as archive:
        names = [member for member in archive.infolist() if PurePosixPath(member.filename).name in expected]
        if len(names) != len(expected) or {PurePosixPath(member.filename).name for member in names} != expected:
            raise ValueError('El ZIP no contiene exactamente un paquete de llamados y otro de adjudicaciones del mes')
        for member in names:
            with archive.open(member) as stream:
                raw = stream.read(128 * 1024 * 1024 + 1)
            if len(raw) > 128 * 1024 * 1024:
                raise ValueError('Paquete anual excede el límite de lectura del piloto')
            releases = decode(raw)['releases']
            if not isinstance(releases, list):
                raise ValueError('Paquete anual sin lista de releases')
            for release in releases:
                index_release(annual, release)
    live = defaultdict(set)
    for entries in events.values():
        for release, _ in entries:
            index_release(live, release)
    counts = Counter()
    differences = []
    for key in sorted(annual.keys() | live.keys()):
        if key not in annual:
            kind = 'capture_only'
        elif key not in live:
            kind = 'archive_only'
        elif annual[key] == live[key]:
            kind = 'equal'
        else:
            kind = 'different_versions'
        counts[kind] += 1
        if kind != 'equal':
            differences.append({'ocid': key[0], 'release_id': key[1], 'kind': kind})
    return {'year': year, 'month': month, 'archive_sha256': digest, 'capture_run': manifest['run_id'],
            'capture_feed_entries': manifest.get('feed_items'), 'capture_selected_purchases': len(events),
            'counts': counts, 'differences': differences, 'capture_errors': errors}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--manifest', type=Path, required=True)
    parser.add_argument('--archive', type=Path, required=True)
    args = parser.parse_args()
    print(canonical(compare_archive(args.manifest, args.archive)))


if __name__ == '__main__':
    main()
