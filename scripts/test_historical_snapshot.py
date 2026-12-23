"""Pruebas locales del lector histórico, sin conexión a PostgreSQL."""

from collections import Counter
import json
import os
from pathlib import Path
from unittest import TestCase, skipUnless

from test_update import compiled
from update import OCID, normalized, read_snapshot


class HistoricalSnapshotTest(TestCase):
    def test_ocid_namespaces_remain_distinct(self):
        ids = ['ocds-yfs5dr-42', 'ocds-yfs5dr-i42', 'ocds-yfs5dr-a42']
        for ocid in ids:
            with self.subTest(ocid=ocid):
                self.assertEqual(normalized(dict(compiled(2015), ocid=ocid))
                                 ['procedimientos'][0]['ocid'], ocid)
        for ocid in ['ocds-yfs5dr-x42', 'ocds-yfs5dr-42-i', 'ocds-yfs5dr-i', 'ocds-yfs5dr-i42 ']:
            self.assertIsNone(OCID.fullmatch(ocid))

    def test_raw_dates_are_retained_and_anomalies_are_explicit(self):
        release = compiled(2016)
        release['tender']['tenderPeriod'] = {'startDate': '2015-04-01T13:00:00-03:00',
                                            'endDate': '2203-06-19T00:00:00Z'}
        release['awards'][0]['date'] = '1970-01-01T00:00:00Z'
        rows = normalized(release)
        tender, = rows['llamados']
        award, = rows['adjudicaciones']
        self.assertEqual(tender['fecha_inicio'], '2015-04-01T13:00:00-03:00')
        self.assertEqual(tender['fecha_fin_fuente'], '2203-06-19T00:00:00Z')
        self.assertIsNone(tender['fecha_fin'])
        self.assertIsNone(award['fecha_adjudicacion'])
        self.assertEqual(award['fecha_fuente'], '1970-01-01T00:00:00Z')
        self.assertEqual(rows['_source']['release_date'], release['date'])
        self.assertEqual([x['reason'] for x in rows['_source']['anomalies']],
                         ['fecha_fuera_de_cobertura', 'fecha_fuera_de_cobertura'])

    def test_awards_without_tender_supplier_classification_or_currency_are_preserved(self):
        release = compiled(2015)
        del release['tender']
        release['awards'][0].update(date='2015-01-06T01:30:00Z', suppliers=[{'name': 'Sin ID'}])
        release['awards'][0]['items'][0]['unit'] = {'value': {'amount': 25}}
        one = normalized(release)
        self.assertEqual(one, normalized(release))
        self.assertEqual(one['llamados'], [])
        self.assertEqual(one['adjudicaciones_proveedores'], [])
        self.assertEqual(one['adjudicaciones'][0]['fecha_adjudicacion'], '2015-01-06')
        item, = one['adjudicaciones_items']
        self.assertIsNone(item['codigo_articulo_fuente'])
        self.assertIsNone(item['moneda'])
        self.assertEqual(item['precio_unitario'], 25)
        self.assertEqual(one['_source']['anomalies'][0]['reason'], 'proveedor_sin_identificador')

    def test_inverted_period_is_reported_without_rewriting(self):
        release = compiled(2024)
        release['tender']['tenderPeriod']['endDate'] = '2023-12-31T23:59:59-03:00'
        rows = normalized(release)
        self.assertEqual(rows['_source']['anomalies'][0]['reason'], 'cierre_anterior_al_inicio')
        self.assertEqual(rows['llamados'][0]['fecha_fin'], '2023-12-31T23:59:59-03:00')


class CopyCounter:
    def __init__(self):
        self.count = 0
        self.rejections = Counter()

    def write(self, line):
        if '\t' in line:
            _, body, issue = line.rstrip('\n').split('\t')
            if issue == r'\N':
                self.count += 1
            else:
                self.rejections[issue] += 1


@skipUnless(os.getenv('COMPRADATA_TEST_ARCHIVES'), 'Activar con COMPRADATA_TEST_ARCHIVES=1')
class FullArchiveTest(TestCase):
    def test_twelve_audited_sources_use_the_actual_copy_reader(self):
        root = Path(__file__).resolve().parents[1] / 'data'
        expected = dict(zip(range(2015, 2027), [59999, 67284, 74448, 84752, 91605, 79496,
                                                100867, 110636, 109111, 93667, 82875, 78179]))
        for year, count in expected.items():
            with self.subTest(year=year):
                folder = root / ('processed' if year >= 2025 else 'incoming')
                name = (f'uruguay-{year}.jsonl.gz' if year >= 2025 else
                        f'uruguay_releases_{year}.jsonl.gz' if year == 2024 else
                        f'uruguay_historical_{year}.jsonl.gz')
                counter = CopyCounter()
                self.assertEqual(read_snapshot(folder / name, counter), (year, []))
                self.assertEqual(counter.rejections, {})
                self.assertEqual(counter.count, count)
                print(json.dumps({'anio': year, 'aceptados': count}), flush=True)
