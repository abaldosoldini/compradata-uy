import gzip
from io import StringIO
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from unittest import TestCase, skipUnless

from update import SNAPSHOT_FILE, Postgres, archive, file_sha, json_value, normalized, process, read_snapshot, sql_text


def compiled(year, ocid=42):
    return {'id': f'compiled-{ocid}', 'ocid': f'ocds-yfs5dr-{ocid}', 'tag': ['compiled'],
            'date': f'{year}-01-01T10:00:00Z', 'buyer': {'id': 'org', 'name': 'Organismo'},
            'tender': {'id': str(ocid), 'tenderPeriod': {'startDate': f'{year}-01-01T00:00:00-03:00'}},
            'awards': [{'id': 'a', 'suppliers': [{'id': 'p'}, {'id': 'p'}],
                        'items': [{'id': 'i', 'quantity': 0}]}]}


class SnapshotTest(TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)

    def file(self, contents, name='compras.jsonl.gz'):
        path = self.directory / name
        with gzip.open(path, 'wt', encoding='utf-8') as target:
            target.writelines(json_value(doc) + '\n' for doc in contents)
        return path

    def test_uses_future_year_and_keeps_zero_and_unique_supplier_link(self):
        rows = normalized(compiled(2028))
        self.assertEqual(rows['llamados'][0]['fecha_inicio'], '2028-01-01T00:00:00-03:00')
        self.assertEqual(rows['adjudicaciones_items'][0]['cantidad'], 0)
        self.assertEqual(len(rows['adjudicaciones_proveedores']), 1)

    def test_duplicate_ocid_goes_into_rejection_staging(self):
        path = self.file([compiled(2027), compiled(2027)])
        spool = StringIO()
        self.assertEqual(read_snapshot(path, spool), (2027, []))
        self.assertIn('OCID duplicado', spool.getvalue())

    def test_rejects_mixed_years(self):
        path = self.file([compiled(2026), compiled(2027, 43)])
        with self.assertRaisesRegex(ValueError, 'único año'):
            read_snapshot(path, StringIO())

    def test_rejects_name_year_mismatch(self):
        path = self.file([compiled(2028)], 'compras-2027.jsonl.gz')
        with self.assertRaisesRegex(ValueError, 'nombre'):
            read_snapshot(path, StringIO())

    def test_detects_browser_duplicate_names(self):
        self.assertIsNotNone(SNAPSHOT_FILE.search('uruguay_releases_2026.jsonl (1).gz'))
        self.assertIsNotNone(SNAPSHOT_FILE.search('uruguay_releases_2025.jsonl(2).gz'))
        self.assertIsNotNone(SNAPSHOT_FILE.search('uruguay_releases_2026 (1).jsonl.gz'))
        self.assertIsNone(SNAPSHOT_FILE.search('uruguay_releases_2026.jsonl.gz.part'))

    def test_archive_preserves_original_bytes_and_checks_hash(self):
        path = self.file([compiled(2027)])
        digest = file_sha(path)
        folder = self.directory / 'archive'
        with self.assertRaisesRegex(ValueError, 'cambió'):
            archive(path, folder, 'different', 2027, '2028-01-01')
        target = archive(path, folder, digest, 2027, '2028-01-01')
        self.assertFalse(path.exists())
        self.assertEqual(file_sha(target), digest)


@skipUnless(os.getenv('COMPRADATA_TEST_CLUSTER'), 'Requiere clúster PostgreSQL local descartable')
class PostgreSQLUpdateTest(TestCase):
    def test_guarded_updates_preserve_absences_and_rollback_on_refresh_failure(self):
        self.assertEqual(os.environ.get('PGHOST'), '127.0.0.1')
        self.assertRegex(os.environ.get('PGDATABASE', ''), r'^compradata_manual_test(?:_[a-z0-9]+)?$')
        self.assertFalse(os.environ.get('PGSERVICE'))
        db = Postgres()
        cluster, = db.query("SELECT to_json(current_setting('data_directory'));\n")
        self.assertEqual(Path(cluster).resolve(), Path(os.environ['COMPRADATA_TEST_CLUSTER']).resolve())
        db.query("INSERT INTO public.catalogo_articulos VALUES ('COD','Artículo',1,'Familia',"
                 "1,'Subfamilia',1,'Clase',1,'Subclase');\n")
        with TemporaryDirectory() as temp:
            folder = Path(temp)

            def prepare(name, docs):
                source = folder / (name + '.jsonl')
                source.write_text(''.join(json_value(doc) + '\n' for doc in docs), encoding='utf-8')
                digest = file_sha(source)
                return source, digest, process(db, source, digest)

            def apply(plan):
                source, digest, report = plan
                return process(db, source, digest, report['plan_sha256'])

            current = compiled(2027, 771001)
            missing = compiled(2027, 771002)
            initial = prepare('initial', [current, missing])
            self.assertEqual(initial[2]['conteos'], {'nuevo': 2})
            self.assertEqual(apply(initial)['validacion_ocid'], 2)

            repacked = folder / 'repacked.jsonl'
            repacked.write_text(''.join(json.dumps(doc, sort_keys=True) + '\n' for doc in (missing, current)),
                                encoding='utf-8')
            digest = file_sha(repacked)
            identical = process(db, repacked, digest)
            self.assertEqual(identical['conteos'], {'sin_cambios': 2})
            self.assertEqual(apply((repacked, digest, identical))['validacion_ocid'], 0)

            current['date'] = '2027-02-01T10:00:00Z'
            current['tender']['title'] = 'Rectificación posterior'
            current['awards'][0]['suppliers'].append({'id': 'p2', 'name': 'Segundo proveedor'})
            current['awards'][0]['items'].append({'id': 'i2', 'quantity': 2, 'classification': {'id': 'COD'}})
            changed = prepare('update', [current])
            self.assertEqual(changed[2]['conteos'], {'modificado': 1, 'ausente': 1})
            with subprocess.Popen(db.command, env=db.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  text=True, encoding='utf-8') as competing:
                try:
                    competing.stdin.write("BEGIN;\nSELECT pg_advisory_xact_lock(496843206), 'locked';\n")
                    competing.stdin.flush()
                    self.assertEqual(competing.stdout.readline().strip(), '|locked')
                    with self.assertRaisesRegex(ValueError, 'Otra actualización'):
                        apply(changed)
                finally:
                    competing.stdin.close()
            self.assertEqual(apply(changed)['validacion_ocid'], 1)
            check = db.query("SELECT jsonb_build_array((SELECT count(*) FROM public.procedimientos),"
                             "(SELECT count(*) FROM public.adjudicaciones_proveedores WHERE ocid='ocds-yfs5dr-771001'),"
                             "(SELECT count(*) FROM public.adjudicaciones_items WHERE ocid='ocds-yfs5dr-771001'),"
                             "(SELECT catalogo_codigo FROM public.adjudicaciones_items WHERE ocid='ocds-yfs5dr-771001' AND id_fuente='i2'));\n")
            self.assertEqual(check, [[2, 2, 2, 'COD']])

            current['date'] = '2027-03-01T10:00:00Z'
            current['awards'][0]['suppliers'] = [{'id': 'p2'}]
            incomplete = prepare('incomplete', [current])
            self.assertEqual(incomplete[2]['conteos'], {'rechazado': 1, 'ausente': 1})

            another = compiled(2027, 771003)
            stale = prepare('stale', [another])
            statement = f'UPDATE public.llamados SET titulo={sql_text("Cambio externo")} WHERE ocid={sql_text(missing["ocid"])};\n'
            db.query(statement)
            with self.assertRaisesRegex(ValueError, 'estado de la base cambiaron'):
                apply(stale)

            rollback = prepare('rollback', [another])
            view = 'indicadores.cache_resumen_anual'
            db.query(f'ALTER MATERIALIZED VIEW {view} RENAME TO cache_temporal_prueba;\n')
            try:
                with self.assertRaisesRegex(ValueError, 'cache_resumen_anual'):
                    apply(rollback)
            finally:
                db.query(f'ALTER MATERIALIZED VIEW indicadores.cache_temporal_prueba RENAME TO cache_resumen_anual;\n')
            self.assertFalse(db.ledger(rollback[1]))
            self.assertEqual(db.query("SELECT to_json(count(*)) FROM public.procedimientos;\n"), [2])
