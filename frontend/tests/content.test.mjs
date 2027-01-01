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

test('lists keep their order without position numbers', () => {
 for (const name of ['organizations.tsx', 'providers.tsx', 'awarded-products.tsx']) {
  const source = read(name);
  assert.doesNotMatch(source, /Pos\.|[Rr]anking (de|por|y)|article-rank|\{i\+1\}|\.sort\(/, name);
  assert.match(source, /De mayor a menor cantidad de/, name);
 }
});

test('supplier counts are described as distinct identifiers', () => {
 assert.match(read('comparison.tsx'), /'Proveedores registrados','Identificadores distintos/);
 for (const name of ['about.tsx', 'organizations.tsx', 'providers.tsx']) assert.match(read(name), /identificadores distintos[\s\S]{0,80}una misma empresa puede tener más de uno/, name);
});

test('the organization profile explains supplier counts next to the figures, outside any disclosure', () => {
 const source = read('organizations.tsx');
 const note = source.indexOf('Proveedores registrados: identificadores distintos');
 assert.ok(note > source.indexOf('supplier-kpis') && note < source.indexOf('<details', source.indexOf('supplier-kpis')));
});

test('the catalogue card states its denominator and is not presented as coverage of state purchases', () => {
 const source = read('awarded-products.tsx');
 assert.match(source, /coverage=ready&&result\.adjudicaciones>0\?result\.con_catalogo\/result\.adjudicaciones\*100:null/);
 assert.match(source, / % de '\+fmt\(result\.adjudicaciones\)\+' adjudicaciones activas registradas para el año y los filtros elegidos\./);
 assert.match(source, /No mide qué parte de las compras del Estado está incluida\./);
 assert.doesNotMatch(source, /Cobertura del catálogo/);
});

test('the monthly chart uses bars and monthly titles do not suggest a trend', () => {
 assert.equal(read('main.tsx').match(/type:'bar'/g)?.length, 2);
 assert.doesNotMatch(read('charts.ts') + read('main.tsx'), /LineChart|type:'line'/);
 for (const name of views) assert.doesNotMatch(read(name), /Evolución mensual/, name);
});

test('about.tsx states the informative purpose of the observatory', () => {
 assert.match(read('about.tsx'), /Observatorio informativo que recopila, procesa, organiza y presenta los datos disponibles/);
});
