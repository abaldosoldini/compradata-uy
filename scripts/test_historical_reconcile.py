"""Local contract tests for historical SQL generation and orchestration."""

import gzip
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, skipUnless
from unittest.mock import patch

import historical_reconcile as historical
import update


class CaptureSQL:
    def run(self, stream):
        stream.seek(0)
        self.sql = stream.read()
        return [{}]


class HistoricalReconcileTest(TestCase):
    def fixture(self, folder):
        path = Path(folder) / 'uruguay_historical_2023.jsonl.gz'
        with gzip.open(path, 'wt', encoding='utf-8') as target:
            target.write(json.dumps({
                'ocid': 'ocds-yfs5dr-i123', 'tag': ['compiled'],
                'id': 'release-123', 'date': '2023-08-01T12:00:00Z',
                'awards': [{'id': 'adjudicacion', 'date': '2024-01-01T00:00:00Z', 'status': 'active'}],
            }) + '\n')
        return path

    def test_simulation_uses_existing_and_incoming_events_to_guard_publication(self):
        with TemporaryDirectory() as directory, patch.dict(os.environ, {'PGSERVICE': 'local-fixture'}):
            path = self.fixture(directory)
            db = CaptureSQL()
            update.process(db, path, update.file_sha(path), historical=True)
        self.assertIn('publicacion.periodos_activos', db.sql)
        for table in ('llamados', 'adjudicaciones'):
            self.assertIn(f'public.{table} JOIN snapshot_scope', db.sql)
            self.assertIn(f'incoming_{table}, years', db.sql)
        self.assertNotIn('INSERT INTO etl.etl_runs', db.sql)
        self.assertTrue(db.sql.endswith('ROLLBACK;\n'))

    def test_historical_apply_has_bound_approval_and_one_transaction(self):
        with TemporaryDirectory() as directory, patch.dict(os.environ, {'PGSERVICE': 'local-fixture'}):
            path = self.fixture(directory)
            db = CaptureSQL()
            update.process(db, path, update.file_sha(path), 'approval', historical=True)
        self.assertIn('REPEATABLE READ', db.sql)
        self.assertIn('pg_try_advisory_xact_lock', db.sql)
        self.assertIn("report->>'plan_sha256'", db.sql)
        self.assertIn('INSERT INTO etl.historical_sources', db.sql)
        self.assertIn('INSERT INTO etl.historical_decisions', db.sql)
        self.assertNotIn('DELETE FROM public.', db.sql)
        self.assertNotIn('CALL publicacion.configurar_periodo', db.sql)
        self.assertNotIn('UPDATE publicacion.', db.sql)
        self.assertTrue(db.sql.endswith('COMMIT;\n'))

    def test_plan_preserves_conflicting_values_and_blocks_ambiguous_child_identities(self):
        sql = historical.entity_plan_sql('adjudicaciones_proveedores', update.digest_sql)
        self.assertIn('i.ocid=x.ocid AND i.adjudicacion_id=x.adjudicacion_id) ELSE', sql)
        self.assertIn("WHEN new_key_ambiguous THEN 'identidad_nueva_en_coleccion'", sql)
        item = historical.entity_plan_sql('adjudicaciones_items', update.digest_sql)
        self.assertIn('source_count<>1 OR target_count>1', item)
        self.assertIn("WHEN conflicts<>'[]' THEN 'valores_distintos'", item)
        self.assertIn("WHEN decision='completar' THEN saved||patch END", item)
        self.assertIn("WHEN parent_blocked THEN 'padre_pendiente'", item)

    def test_old_snapshot_requires_historical_mode(self):
        with TemporaryDirectory() as directory:
            path = self.fixture(directory)
            with self.assertRaisesRegex(ValueError, 'requieren --historical'):
                update.process(CaptureSQL(), path, update.file_sha(path))

    def test_existing_sha_skips_processing_and_preserves_original_mode(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'incoming').mkdir()
            source = self.fixture(root / 'incoming')
            args = ['update.py', '--historical', '--dry-run', '--file', source.name, '--data-dir', directory]
            run = {'result': {'modo': 'historico'}}
            with patch('sys.argv', args), patch.object(update, 'Postgres') as pg, patch.object(update, 'process') as process:
                pg.return_value.ledger.return_value = [run]
                self.assertEqual(update.main(), 0)
                process.assert_not_called()
            report = json.loads(next((root / 'reports').glob('*.json')).read_text(encoding='utf-8'))
        self.assertEqual(report['estado'], 'ya_procesado')
        self.assertEqual(report['modo_original'], 'historico')
        self.assertEqual(report['modificaciones'], 0)


@skipUnless(os.getenv('COMPRADATA_TEST_HISTORICAL_CLUSTER'), 'Requiere un clúster descartable con migraciones 001 y 003')
class PostgreSQLHistoricalReconcileTest(TestCase):
    def test_completes_older_rows_defers_conflicts_and_preserves_published_year(self):
        self.assertEqual(os.environ.get('PGHOST'), '127.0.0.1')
        self.assertRegex(os.environ.get('PGDATABASE', ''), r'^compradata_historico_test(?:_[a-z0-9]+)?$')
        self.assertFalse(os.environ.get('PGSERVICE'))
        db = update.Postgres()
        cluster, = db.query("SELECT to_json(current_setting('data_directory'));\n")
        self.assertEqual(Path(cluster).resolve(), Path(os.environ['COMPRADATA_TEST_HISTORICAL_CLUSTER']).resolve())
        self.assertEqual(db.query('SELECT to_json(indicadores.periodo_publicado(2025));\n'), [True])

        ocid = 'ocds-yfs5dr-i987654321987'
        blocked = 'ocds-yfs5dr-a987654321987'

        def source(year, release, *, title, start=None):
            return {'ocid': ocid, 'id': release, 'tag': ['compiled'],
                    'date': f'{year}-10-01T00:00:00Z',
                    'tender': {'id': 'misma-identidad', 'title': title,
                               'tenderPeriod': {'startDate': start}},
                    'awards': [{'id': 'award', 'status': 'active'}]}

        def stored():
            return db.query(f"""
SELECT jsonb_build_array(p.release_id, l.titulo, (l.fecha_inicio AT TIME ZONE 'America/Montevideo')::date,
   (SELECT count(*) FROM public.adjudicaciones a WHERE a.ocid=p.ocid),
   (SELECT count(*) FROM public.adjudicaciones_proveedores v WHERE v.ocid=p.ocid))
FROM public.procedimientos p JOIN public.llamados l USING (ocid) WHERE p.ocid='{ocid}';
""")

        with TemporaryDirectory() as folder:
            def ingest(name, docs):
                path = Path(folder) / (name + '.jsonl')
                path.write_text(''.join(json.dumps(doc) + '\n' for doc in docs), encoding='utf-8')
                sha = update.file_sha(path)
                plan = update.process(db, path, sha, historical=True)
                update.process(db, path, sha, plan['plan_sha256'], historical=True)
                self.assertEqual(len(db.ledger(sha)), 1)
                return plan['conteos']

            base = source(2023, 'version-2023', title='Título preservado')
            self.assertEqual(ingest('base', [base])['llamados'], {'insertar': 1})
            older = source(2015, 'version-2015', title='Título preservado', start='2015-08-01T12:00:00Z')
            publication = dict(source(2015, 'version-otro', title='Otro'), ocid=blocked,
                               awards=[{'id': 'award', 'status': 'active', 'date': '2025-01-02'}])
            counts = ingest('complemento', [older, publication])
            self.assertEqual(counts['llamados'], {'completar': 1})
            self.assertEqual(counts['procedimientos']['periodo_publicado_o_corte_fuente'], 1)
            self.assertEqual(stored(), [['version-2023', 'Título preservado', '2015-08-01', 1, 0]])
            self.assertEqual(ingest('reempacado', [publication, older])['llamados'], {'conservar': 1})

            conflict = source(2016, 'version-conflicto', title='Título distinto', start='2015-08-01T12:00:00Z')
            self.assertEqual(ingest('conflicto', [conflict])['llamados'], {'valores_distintos': 1})
            self.assertEqual(stored(), [['version-2023', 'Título preservado', '2015-08-01', 1, 0]])
            self.assertEqual(db.query(f"SELECT to_json(count(*)) FROM public.procedimientos WHERE ocid='{blocked}';\n"),
                             [0])
