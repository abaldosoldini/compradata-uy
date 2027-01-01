import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import test from 'node:test';

const src = new URL('../src/', import.meta.url);
const read = name => readFileSync(new URL(name, src), 'utf8');
const views = readdirSync(src).filter(name => name.endsWith('.tsx'));

test('views use the verified award definition', () => {
 for (const name of ['about.tsx', 'organizations.tsx', 'providers.tsx']) {
  const source = read(name);
  assert.ok(source.includes('En los archivos analizados, cada adjudicación corresponde a un solo proveedor'), name);
  assert.doesNotMatch(source, /Cada adjudicación corresponde/, name);
 }
 for (const name of views) assert.doesNotMatch(read(name), /decisi[oó]n|adjudicaciones compartidas|adjudicación puede incluir varios proveedores/i, name);
});

test('coverage is explained once in general terms, without notices for specific years', () => {
 assert.match(read('about.tsx'), /id="cobertura"[\s\S]*pueden no incluir todas las compras del Estado/);
 for (const name of views) assert.doesNotMatch(read(name), /limitations|scope-limits|data-note|[Oo]ctubre de 20\d\d/, name);
});

test('about.tsx states the informative purpose of the observatory', () => {
 assert.match(read('about.tsx'), /Observatorio informativo que recopila, procesa, organiza y presenta los datos disponibles/);
});
