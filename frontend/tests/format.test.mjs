import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = name => readFileSync(new URL(`../src/${name}`, import.meta.url), 'utf8');
const trend = read('main.tsx').match(/function Trend\([\s\S]*?(?=\r?\nfunction )/)?.[0] ?? '';
const rules = [...read('styles.css').matchAll(/([^{}]*\.tender-items[^{}]*)\{([^{}]*)\}/g)]
 .map(([, selector, body]) => ({selector: selector.trim(), body}));

test('main.tsx formats the axis and the tooltip of the monthly chart with fmt', () => {
 assert.match(trend, /tooltip:\{[^}]*valueFormatter:\(value:unknown\)=>fmt\(value\)/);
 assert.match(trend, /yAxis:\{[^}]*axisLabel:\{[^}]*formatter:\(value:number\)=>fmt\(value\)/);
});

test('main.tsx passes unformatted values to the series and keeps missing months as null', () => {
 const series = trend.match(/series:\[[\s\S]*?\}\]\}\)/)?.[0] ?? '';
 assert.match(series, /\?\.llamados\?\?null/);
 assert.match(series, /\?\.adjudicaciones\?\?null/);
 assert.doesNotMatch(series, /fmt\(|toLocaleString|Math\.round/);
});

test('styles.css never splits the numeric cells of a tender', () => {
 // Artículos: ítem (4.ª desde el final) y cantidad (2.ª desde el final). Proveedores: adjudicaciones (2.ª desde el final) y fecha (3.ª).
 for (const column of ['nth-last-child(4)', 'nth-last-child(2)', 'nth-child(3)']) assert.ok(
  rules.some(({selector, body}) => selector.includes(`.tender-items tbody td:${column}`) && /white-space:nowrap/.test(body)), column);
 for (const {selector, body} of rules) {
  assert.doesNotMatch(body, /white-space:normal|text-overflow|overflow(-x)?:hidden/, selector);
  // Solo la columna de texto puede cortar en cualquier punto.
  if (/overflow-wrap:anywhere|word-break/.test(body)) assert.equal(selector, '.tender-items tbody td:nth-last-child(3)');
 }
});

test('fmt follows es-UY and distinguishes missing values from zero', () => {
 // comparison.tsx no se puede importar directamente en Node por su extensión: se evalúa la expresión publicada.
 const body = read('comparison.tsx').match(/export const fmt=\(n:unknown\)=>([^;\r\n]+);/)?.[1];
 assert.ok(body);
 const fmt = new Function('n', `return ${body}`);
 for (const [value, expected] of [[null, '—'], [undefined, '—'], [0, '0'], [999, '999'], [1000, '1.000'], [36000, '36.000'],
  [1234567, '1.234.567'], [0.125, '0,125'], [1234567.891, '1.234.567,891']]) assert.equal(fmt(value), expected, String(value));
 assert.match(trend, /yAxis:\{type:'value',minInterval:1,/);
});
