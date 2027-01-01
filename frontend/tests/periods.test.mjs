import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { classifyCutoff, cutoffNotice, readPeriods, selectPeriod } from '../src/periods.ts';

test('selects the newest year from an unordered response, including a future period', () => {
 const periods = readPeriods([2024, 2031, 2025].map(anio => ({anio, actualizacion_fuente:null})));
 assert.deepEqual(periods.map(period => period.anio), [2031, 2025, 2024]);
 assert.equal(selectPeriod(periods, null)?.anio, 2031);
 assert.equal(selectPeriod(periods, 2025)?.anio, 2025);
 assert.equal(selectPeriod(periods, 2026)?.anio, 2031);
});

test('distinguishes an empty catalogue from malformed responses', () => {
 assert.equal(selectPeriod(readPeriods([]), 2025), undefined);
 assert.throws(() => readPeriods(null));
 assert.throws(() => readPeriods([{anio:'2025', actualizacion_fuente:null}]));
 const period = {anio: 2025, actualizacion_fuente: null};
 assert.throws(() => readPeriods([period, period]));
});

test('keeps the same cut-off status when the system year changes', t => {
 const period = {anio: 2026, actualizacion_fuente: '2026-12-15'};
 t.mock.timers.enable({apis: ['Date'], now: Date.parse('2026-12-31T12:00:00Z')});
 // 02:59Z y 03:00Z son los dos lados de la medianoche de Montevideo.
 for (const now of ['2026-12-31T12:00:00Z', '2027-01-01T02:59:00Z', '2027-01-01T03:00:00Z', '2030-06-15T12:00:00Z']) {
  t.mock.timers.setTime(Date.parse(now));
  assert.equal(new Date().toISOString(), now.replace('Z', '.000Z'));
  assert.equal(classifyCutoff(period), 'no_posterior_al_cierre', now);
  assert.equal(cutoffNotice(period), 'Datos 2026 · Última actualización informada de la fuente: 15/12/2026 (no posterior al cierre anual).', now);
 }
});

test('classifies the cut-off date around the end of the year', () => {
 for (const [anio, actualizacion_fuente, expected] of [
  [2026, '2026-12-30', 'no_posterior_al_cierre'],
  [2026, '2026-12-31', 'no_posterior_al_cierre'],
  [2026, '2027-01-01', 'posterior_al_cierre'],
  [2026, '2025-11-20', 'no_posterior_al_cierre'],
  [2028, '2028-02-29', 'no_posterior_al_cierre'],
  [2028, '2028-12-31', 'no_posterior_al_cierre'],
  [2028, '2029-01-01', 'posterior_al_cierre'],
 ]) assert.equal(classifyCutoff({anio, actualizacion_fuente}), expected, `${anio} / ${actualizacion_fuente}`);
});

test('writes the full notice around the end of the year', () => {
 for (const [actualizacion_fuente, expected] of [
  ['2026-12-31', 'Datos 2026 · Última actualización informada de la fuente: 31/12/2026 (no posterior al cierre anual).'],
  ['2027-01-01', 'Datos 2026 · Última actualización informada de la fuente: 01/01/2027 (posterior al cierre anual; no garantiza datos completos).'],
  ['2025-11-20', 'Datos 2026 · Última actualización informada de la fuente: 20/11/2025 (no posterior al cierre anual).'],
 ]) assert.equal(cutoffNotice({anio: 2026, actualizacion_fuente}), expected);
});

test('never describes the coverage as partial in any state', () => {
 for (const [actualizacion_fuente, status] of [
  ['2026-12-15', 'no_posterior_al_cierre'],
  ['2027-01-01', 'posterior_al_cierre'],
  [null, 'sin_corte'],
 ]) {
  const period = {anio: 2026, actualizacion_fuente};
  assert.equal(classifyCutoff(period), status);
  assert.doesNotMatch(cutoffNotice(period), /parcial/i);
 }
});

test('reports the source update as not informed without a valid cut-off date', () => {
 for (const actualizacion_fuente of [null, '', '2026-02-30', '2027-02-29', '2026-13-01', '2026-00-10', '2026-1-5',
  '15/12/2026', '2026-12-15T00:00:00Z', ' 2026-12-15', 'sin dato']) {
  const period = {anio: 2026, actualizacion_fuente};
  assert.equal(classifyCutoff(period), 'sin_corte', String(actualizacion_fuente));
  assert.equal(cutoffNotice(period), 'Datos 2026 · Última actualización de la fuente no informada.');
 }
});

test('uses only the cut-off date of each period', () => {
 const periods = readPeriods([
  {anio: 2024, actualizacion_fuente: null},
  {anio: 2025, actualizacion_fuente: '2026-12-15'},
  {anio: 2026, actualizacion_fuente: '2026-12-15'},
 ]);
 assert.deepEqual(periods.map(cutoffNotice), [
  'Datos 2026 · Última actualización informada de la fuente: 15/12/2026 (no posterior al cierre anual).',
  'Datos 2025 · Última actualización informada de la fuente: 15/12/2026 (posterior al cierre anual; no garantiza datos completos).',
  'Datos 2024 · Última actualización de la fuente no informada.',
 ]);
});

test('supports a future year without code changes', () => {
 assert.equal(cutoffNotice({anio: 2031, actualizacion_fuente: '2031-04-10'}),
  'Datos 2031 · Última actualización informada de la fuente: 10/04/2031 (no posterior al cierre anual).');
 assert.equal(cutoffNotice({anio: 2031, actualizacion_fuente: '2032-01-05'}),
  'Datos 2031 · Última actualización informada de la fuente: 05/01/2032 (posterior al cierre anual; no garantiza datos completos).');
});

test('main.tsx takes the notice from metadata and not from the system clock', () => {
 const source = readFileSync(new URL('../src/main.tsx', import.meta.url), 'utf8');
 assert.doesNotMatch(source, /currentYear|\bDate\b|\bDateTimeFormat\b/);
 assert.match(source, /scope-notice"><span>\{cutoffNotice\(period\)\}<\/span>/);
});
