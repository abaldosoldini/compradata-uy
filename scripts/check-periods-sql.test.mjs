import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const files = [
  'sql/migrations/001_periodos_historicos.guard.sql',
  'sql/migrations/001_periodos_historicos.up.sql',
  'sql/migrations/001_periodos_historicos.down.sql',
  'sql/migrations/003_reconciliacion_historica.up.sql',
  'sql/migrations/003_reconciliacion_historica.down.sql',
  'sql/migrations/004_publicacion_desde_2015.up.sql',
  'sql/migrations/004_publicacion_desde_2015.down.sql',
  'sql/tests/periodos_linea_base.sql',
  'sql/tests/periodos_autorizacion.sql',
];

function findArtifacts(sql) {
  const findings = [];
  for (const [index, line] of sql.split(/\r?\n/).entries()) {
    const number = index + 1;
    if (/\\r[\t ]*$/.test(line)) {
      findings.push(`line ${number}: literal carriage-return suffix`);
    }
    if (/[\r\0\uFEFF\uFFFD│↵─┼]/u.test(line) ||
        /^\s*(?:objeto|definicion|lineas_temporales)\s*\|/u.test(line) ||
        /\[Omitted long matching line\]/u.test(line)) {
      findings.push(`line ${number}: unexpected report or encoding artifact`);
    }
  }
  return findings;
}

test('detects escaped carriage returns copied from psql expanded output', () => {
  const sql = String.raw`AS $function$\r` + '\n' + String.raw`SELECT 1;\r`;
  assert.deepEqual(findArtifacts(sql), [
    'line 1: literal carriage-return suffix',
    'line 2: literal carriage-return suffix',
  ]);
});

test('accepts CRLF, psql commands and escapes inside SQL literals', () => {
  const sql = [String.raw`\ir guard.sql`, String.raw`SELECT E'\r\n' ~ '\r$', '\d';`].join('\r\n');
  assert.deepEqual(findArtifacts(sql), []);
});

test('detects expanded report markers and malformed text', () => {
  assert.equal(findArtifacts('objeto │ f\n[Omitted long matching line]\nSELECT \uFFFD;').length, 3);
});

for (const file of files) {
  test(`${file} has no extraction artifacts`, () => {
    const data = readFileSync(new URL(`../${file}`, import.meta.url));
    const sql = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(data);
    assert.deepEqual(findArtifacts(sql), []);
  });
}

test('extending publication adjusts only the year bound of the private procedure', () => {
  const migration = (name) =>
    readFileSync(new URL(`../sql/migrations/${name}.sql`, import.meta.url), 'utf-8');
  const procedure = (sql) => sql.replaceAll('\r\n', '\n')
    .match(/PROCEDURE publicacion\.configurar_periodo\([\s\S]*?\n\$\$;/u)?.[0];
  const baseline = procedure(migration('001_periodos_historicos.up'));
  const up = migration('004_publicacion_desde_2015.up');
  const down = migration('004_publicacion_desde_2015.down');
  assert.ok(baseline);
  assert.equal(procedure(up), baseline.replace('BETWEEN 2017', 'BETWEEN 2015'));
  assert.equal(procedure(down), baseline);
  assert.match(up, /CHECK \(anio BETWEEN 2015 AND 9998\)/u);
  assert.match(down, /CHECK \(anio BETWEEN 2017 AND 9998\)/u);
  for (const sql of [up, down]) {
    assert.doesNotMatch(sql, /\bcompradata_api\./u);
    assert.match(sql, /REVOKE ALL ON PROCEDURE publicacion\.configurar_periodo[^;]+ FROM PUBLIC;/u);
  }
});
