import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { HEADLINES, LIMITATIONS, REVISADO, detailsFor, headlineFor, noteFor, organizationNote, projectLimitations } from '../src/limitations.ts';

const read = name => readFileSync(new URL(`../src/${name}`, import.meta.url), 'utf8');
const years = Array.from({length: 12}, (_, i) => 2015 + i);

test('each reviewed year has exactly one headline and explicit comparability limits', () => {
 for (const year of years) {
  assert.equal(HEADLINES.filter(h => year >= h.desde && year <= h.hasta).length, 1, String(year));
  assert.match(headlineFor(year), /evitá comparar los totales con otros años/);
  const details = detailsFor(year, 'sin_corte');
  assert.equal(details.filter(text => text.startsWith(`No compares los totales de ${year} con los de otros años`)).length, 1, String(year));
  assert.ok(details.some(text => /no todas las compras del Estado/.test(text)));
  assert.equal(new Set(details).size, details.length);
 }
});

test('an unreviewed year gets a neutral notice and inherits nothing', () => {
 for (const year of [2014, 2027, 2030]) {
  assert.equal(headlineFor(year), 'Cobertura sin revisar: evitá comparar los totales con otros años.');
  assert.deepEqual(detailsFor(year, 'sin_corte'), [
   `No compares los totales de ${year} con los de otros años: todavía no revisamos su cobertura.`,
   'Las cifras muestran lo que informan los archivos, no todas las compras del Estado.',
  ]);
  assert.equal(noteFor(year, 'mensual'), undefined);
  assert.equal(noteFor(year, 'proveedores'), undefined);
  assert.equal(organizationNote(year, '98-1'), undefined);
 }
});

test('the possible incompleteness of a year depends on its metadata', () => {
 for (const year of [2026, 2027]) {
  assert.ok(detailsFor(year, 'no_posterior_al_cierre').some(text => text.includes(`no es posterior al cierre de ${year}`)));
  for (const status of ['posterior_al_cierre', 'sin_corte']) assert.ok(!detailsFor(year, status).some(text => /no es posterior al cierre/.test(text)));
 }
});

test('contextual notes appear only in their periods', () => {
 assert.deepEqual(years.filter(year => noteFor(year, 'mensual')), [2023, 2026]);
 assert.match(noteFor(2023, 'mensual'), /está incompleto/);
 assert.match(noteFor(2026, 'mensual'), /puede estar incompleto.*no prueba que haya habido menos compras/);
 assert.ok(detailsFor(2026, 'sin_corte').some(text => /octubre de 2026.*no significa que no haya habido compras/.test(text)));
 assert.deepEqual(years.filter(year => noteFor(year, 'proveedores')), [2022, 2023]);
 for (const year of years) {
  for (const id of ['98-1', '81-1', '64-1', '51-1', '53-1', '66-1', '61-1', '60-1', '65-1']) {
   assert.match(organizationNote(year, id), year < 2024 ? /^Parte de estos registros/ : /no prueba que haya comprado menos/, `${id} ${year}`);
  }
  assert.equal(organizationNote(year, '50-1'), undefined);
 }
});

test('the registry is plain data with evidence, removal condition and no placeholders left', () => {
 assert.deepEqual(JSON.parse(JSON.stringify(LIMITATIONS)), LIMITATIONS);
 assert.match(REVISADO, /^\d{4}-\d{2}-\d{2}$/);
 assert.equal(new Set(LIMITATIONS.map(item => item.id)).size, LIMITATIONS.length);
 for (const item of LIMITATIONS) {
  assert.ok(item.retiro && Object.keys(item.ubicaciones).length, item.id);
  assert.ok(!item.ubicaciones.organismo === !item.organismos, item.id);
  for (const [place, text] of Object.entries(item.ubicaciones)) if (place !== 'detalle') assert.doesNotMatch(text, /\{/, item.id);
 }
 for (const year of years) assert.doesNotMatch(detailsFor(year, 'sin_corte').join(), /[{}]/);
});

test('the project page separates evidence levels', () => {
 const groups = ['produccion', 'archivos', 'pendiente'].map(projectLimitations);
 for (const group of groups) assert.ok(group.length);
 // Solo los totales anuales se contrastaron en la base publicada.
 assert.deepEqual(LIMITATIONS.filter(item => item.evidencia === 'produccion').map(item => item.id), ['totales-conciliados']);
 assert.equal(new Set(groups.flat()).size, groups.flat().length);
 assert.ok(groups[2].some(text => /ARCE/.test(text)));
});

test('views take the warnings from the registry and use the verified award definition', () => {
 assert.match(read('main.tsx'), /<PeriodLimits period=\{period\}\/>/);
 assert.match(read('main.tsx'), /note=\{noteFor\(year,'mensual'\)\}/);
 for (const name of ['main.tsx', 'providers.tsx']) assert.match(read(name), /<p className="data-note">\{noteFor\(year,'proveedores'\)\}<\/p>/, name);
 assert.match(read('organizations.tsx'), /organizationNote\(year,organization\.id\)[\s\S]*<p className="data-note">\{note\}<\/p>/);
 for (const name of ['about.tsx', 'organizations.tsx', 'providers.tsx']) {
  const source = read(name);
  assert.ok(source.includes('En los archivos analizados, cada adjudicación corresponde a un solo proveedor'), name);
  assert.doesNotMatch(source, /Cada adjudicación corresponde/, name);
 }
 for (const name of ['main.tsx', 'about.tsx', 'explorer.tsx', 'organizations.tsx', 'providers.tsx', 'awarded-products.tsx']) {
  assert.doesNotMatch(read(name), /decisi[oó]n|adjudicaciones compartidas|adjudicación puede incluir varios proveedores/i, name);
 }
});
