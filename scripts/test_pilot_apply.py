import gzip
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

from complete_archives import records
from functools import partial
from pilot_apply import read_capture, sha
from pilot_compile import canonical, classify_changes
from pilot_reconcile import compare_archive
from prepare_2026 import date


class PilotApplyTest(unittest.TestCase):
    def setUp(self):
        self.directory = TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.folder = Path(self.directory.name)
        (self.folder / 'raw').mkdir()
        self.event = {'ocid': 'ocds-yfs5dr-42', 'id': 'llamado-42', 'date': '2026-12-20T10:00:00Z',
                      'tag': ['tender'], 'tender': {'id': '42', 'title': 'Publicación'}}
        self.body = canonical({'releases': [self.event]}).encode()
        self.artifact = self.folder / 'raw/00001-release.gz'
        self.artifact.write_bytes(gzip.compress(self.body))
        self.manifest = self.folder / 'manifest.json'
        self.manifest.write_text(canonical({'schema_version': 1, 'run_id': 'test', 'status': 'completed',
                                            'year': 2026, 'month': 12, 'feed_items': 1,
                                            'artifacts': [{'kind': 'release', 'valid': True, 'origin': 'feed',
                                                           'path': 'raw/00001-release.gz', 'procedure_id': '42',
                                                           'release_id': 'llamado-42', 'size_bytes': len(self.body),
                                                           'sha256': sha(self.body)}]}))

    def test_validates_capture_hash_and_quarantines_wrong_bytes(self):
        _, events, errors, blocked = read_capture(self.manifest, feed_only=True)
        self.assertEqual(events[self.event['ocid']][0][0], self.event)
        self.assertFalse(errors or blocked)
        self.artifact.write_bytes(gzip.compress(self.body + b' '))
        _, events, errors, blocked = read_capture(self.manifest, feed_only=True)
        self.assertFalse(events)
        self.assertEqual(len(errors), 1)
        self.assertEqual(blocked, {self.event['ocid']})

    def test_period_can_extend_beyond_2027_without_changing_historical_default(self):
        newer = dict(self.event, date='2028-01-01T12:00:00Z')
        newer['tender'] = dict(self.event['tender'], tenderPeriod={'startDate': newer['date']})
        rows = records(newer, None, False, parse_date=partial(date, max_year=None))
        self.assertEqual(rows['llamados'][0][7], '2028-01-01T12:00:00+00:00')
        self.assertIsNone(date(newer['date']))

    def test_detects_explicit_cancellation_even_on_first_observation(self):
        cancelled = dict(self.event, tender={'id': '42', 'status': 'cancelled'})
        changes = classify_changes(None, cancelled)
        self.assertEqual([change['kind'] for change in changes], ['new', 'cancellation'])
        self.assertEqual(changes[1]['path'], '/tender/status')

    def test_annual_comparison_preserves_scope_and_detects_differences(self):
        archive = self.folder / 'ocds-2026.zip'
        changed = dict(self.event, tender={'id': '42', 'title': 'Rectificación'})
        annual_only = dict(changed, id='llamado-43', ocid='ocds-yfs5dr-43')
        with ZipFile(archive, 'w') as target:
            target.writestr('l-12-2026.json', canonical({'releases': [changed, annual_only]}))
            target.writestr('a-12-2026.json', canonical({'releases': []}))
        summary = compare_archive(self.manifest, archive)
        self.assertEqual(summary['capture_selected_purchases'], 1)
        self.assertEqual(summary['counts'], {'archive_only': 1, 'different_versions': 1})
        self.assertEqual(len(summary['archive_sha256']), 64)


if __name__ == '__main__':
    unittest.main()
