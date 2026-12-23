"""Regresión de la normalización con las fuentes locales de 2024–2026.

Las métricas reproducen el universo de los archivos, antes de filtros de
catálogo y de la materialización. Las respuestas de la API se verifican en
una copia aislada con sql/tests/periodos_linea_base.sql.
"""
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone
from decimal import Decimal
import gzip
import json
from unittest import TestCase

from update import ROOT, file_sha, normalized


ARCHIVES = {
    2024: ('data/incoming/uruguay_releases_2024.jsonl.gz',
           'a9e7f8ad1339886264b90bf359a75474ba490606402616035a0a135fc818295f'),
    2025: ('data/processed/uruguay-2025.jsonl.gz',
           'e861c27472315a5758e99bbdca8b88c25f741bd66beec2b1aed1155f0e3174d1'),
    2026: ('data/processed/uruguay-2026.jsonl.gz',
           '7d290e6098a1f8140d1b1c4192a13377635092d7f7ba54732c7822e576785b43'),
}
# Montevideo mantuvo UTC−03 en estos tres años. Esta prueba observa únicamente
# esos años y evita depender de tzdata local (la base usa America/Montevideo).
MONTEVIDEO_2024_2026 = timezone(timedelta(hours=-3))


class HistoricalIndicatorTest(TestCase):
    def test_normalized_source_preserves_2024_to_2026(self):
        missing = [name for name, _ in ARCHIVES.values() if not (ROOT / name).is_file()]
        if missing:
            self.skipTest(f'Faltan instantáneas OCDS locales: {", ".join(missing)}')

        calls = Counter()
        awards = Counter()
        active = Counter()
        no_call_date = Counter()
        buyers = defaultdict(set)
        suppliers = defaultdict(set)
        for name, sha in ARCHIVES.values():
            path = ROOT / name
            with self.subTest(path=name):
                self.assertEqual(file_sha(path), sha)
                with gzip.open(path, 'rt', encoding='utf-8') as source:
                    for line in source:
                        rows = normalized(json.loads(line, parse_float=Decimal))
                        buyer = rows['procedimientos'][0]['organismo_id']
                        start = None
                        for call in rows['llamados']:
                            start = call['fecha_inicio']
                            if start:
                                stamp = datetime.fromisoformat(start)
                                year = (stamp.astimezone(MONTEVIDEO_2024_2026).year
                                        if stamp.tzinfo else stamp.year)
                                if year in ARCHIVES:
                                    calls[year] += 1
                                    if buyer is not None:
                                        buyers[year].add(buyer)

                        active_years = {}
                        for award in rows['adjudicaciones']:
                            date = award['fecha_adjudicacion']
                            if date is None or int(date[:4]) not in ARCHIVES:
                                continue
                            year = int(date[:4])
                            awards[year] += 1
                            if award['estado'] == 'active':
                                active[year] += 1
                                active_years[award['id_fuente']] = year
                                if start is None:
                                    no_call_date[year] += 1
                        for link in rows['adjudicaciones_proveedores']:
                            year = active_years.get(link['adjudicacion_id'])
                            if year is not None:
                                suppliers[year].add(link['proveedor_id'])

        # Reconciliación 2025/26 y auditoría externa al repositorio de 2024.
        self.assertEqual(dict(calls), {2024: 30718, 2025: 28738, 2026: 23195})
        self.assertEqual(dict(awards), {2024: 117308, 2025: 105933, 2026: 91671})
        self.assertEqual(dict(active), {2024: 117207, 2025: 105810, 2026: 91578})
        self.assertEqual(dict(no_call_date), {2024: 68535, 2025: 60024, 2026: 55636})
        self.assertEqual({year: len(ids) for year, ids in buyers.items()},
                         {2024: 268, 2025: 268, 2026: 274})
        self.assertEqual({year: len(ids) for year, ids in suppliers.items()},
                         {2024: 8644, 2025: 8462, 2026: 8055})
