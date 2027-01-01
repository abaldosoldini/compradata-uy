// Requiere las dependencias instaladas (npm ci en frontend): usa Vite, React y TypeScript del proyecto.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test, { after, before } from 'node:test';
import { fileURLToPath } from 'node:url';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { createServer } from 'vite';

let vite;
before(async () => {
 vite = await createServer({ root: fileURLToPath(new URL('..', import.meta.url)), configFile: false, logLevel: 'error', appType: 'custom',
  optimizeDeps: { noDiscovery: true }, server: { middlewareMode: true, hmr: false, ws: false, watch: null } });
});
after(() => vite?.close());

// La API entrega las filas de mayor a menor. Los nombres no siguen el alfabeto y las cantidades se ordenarían distinto como texto.
const COUNTS = [1000, 300, 29, 4];
const NAMES = ['Mástil', 'Abeto', 'Zorzal', 'Farol'];
const data = {
 summary: { organismos: 4, proveedores: 4, llamados: 1333, adjudicaciones: 1333, ultimo_llamado: '2026-12-15', ultima_adjudicacion_proveedor: '2026-12-15' },
 monthly: [], categories: [], modalities: [],
 buyers: COUNTS.map((llamados, i) => ({ organismo_id: `o${i}`, organismo: NAMES[i], llamados })),
 suppliers: COUNTS.map((adjudicaciones, i) => ({ proveedor_id: `p${i}`, proveedor: NAMES[i], adjudicaciones }))
};
const filters = { family: '', buyer: '', modality: '' };
const renderList = async (file, component) => {
 const module = await vite.ssrLoadModule(`/src/${file}`);
 return renderToStaticMarkup(createElement(module[component], { year: 2026, filters, data, onEntity() {} }));
};
const rowsOf = html => [...html.match(/<tbody>([\s\S]*?)<\/tbody>/)[1].matchAll(/<tr>([\s\S]*?)<\/tr>/g)].map(([, row]) => {
 const cells = [...row.matchAll(/<td[^>]*>([\s\S]*?)<\/td>/g)].map(([, cell]) => cell);
 return [cells[0].match(/<button[^>]*>([^<]*)</)[1], cells.at(-1)];
});
const expected = NAMES.map((name, i) => [name, COUNTS[i].toLocaleString('es-UY')]);

for (const [file, component] of [['organizations.tsx', 'Organizations'], ['providers.tsx', 'Providers']]) {
 test(`${component} renders the rows from highest to lowest, as the API returns them`, async () => {
  const html = await renderList(file, component);
  assert.deepEqual(rowsOf(html), expected);
  assert.match(html, /De mayor a menor cantidad de/);
 });
}

test('Providers renders the identifier note outside any disclosure', async () => {
 const html = await renderList('providers.tsx', 'Providers');
 const before = html.slice(0, html.indexOf('Se cuentan identificadores distintos'));
 assert.ok(before.length < html.length - 1);
 assert.equal(before.match(/<details/g)?.length ?? 0, before.match(/<\/details>/g)?.length ?? 0);
});

// Estas dos vistas cargan sus datos en un efecto, que no corre al renderizar en el servidor: se analiza su JSX.
const parse = name => ts.createSourceFile(name, readFileSync(new URL(`../src/${name}`, import.meta.url), 'utf8'), ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
const find = (node, accept, found = []) => { if (accept(node)) found.push(node); ts.forEachChild(node, child => { find(child, accept, found); }); return found; };
const isTag = name => node => (ts.isJsxSelfClosingElement(node) || ts.isJsxOpeningElement(node)) && node.tagName.getText() === name;
const ancestors = node => {
 const list = [];
 for (let parent = node.parent; parent; parent = parent.parent) if (ts.isJsxElement(parent)) list.push(parent.openingElement);
 return list;
};
const assertVisible = (node, label) => {
 for (const tag of ancestors(node)) {
  assert.ok(!['details', 'summary', 'dialog'].includes(tag.tagName.getText()), `${label}: dentro de <${tag.tagName.getText()}>`);
  assert.ok(!tag.attributes.properties.some(p => ts.isJsxAttribute(p) && ['hidden', 'aria-hidden'].includes(p.name.getText())), `${label}: dentro de un elemento oculto`);
 }
};

test('the organization profile keeps the supplier note visible, with no disclosure among its ancestors', () => {
 const source = parse('organizations.tsx');
 const notes = find(source, node => ts.isJsxText(node) && node.text.includes('Proveedores registrados: identificadores distintos'));
 assert.equal(notes.length, 1);
 assertVisible(notes[0], 'nota');
 for (const [file, tag] of [['organizations.tsx', 'OrganizationProfile'], ['main.tsx', 'Organizations']]) {
  const uses = find(parse(file), isTag(tag));
  assert.ok(uses.length > 0, tag);
  for (const use of uses) assertVisible(use, tag);
 }
});

test('AwardedProducts maps the rows of the API without reordering them', () => {
 const source = parse('awarded-products.tsx');
 const rows = find(source, isTag('tr')).filter(row => row.attributes.getText().includes('r.codigo'));
 assert.equal(rows.length, 1);
 let call = rows[0].parent;
 while (call && !ts.isCallExpression(call)) call = call.parent;
 assert.equal(call?.expression.getText(), 'result.articulos.map');
 assert.match(source.text, /then\(data=>\{if\(!ignore\)\{setResult\(data\);/);
});
