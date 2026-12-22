import assert from 'node:assert/strict';
import test from 'node:test';
import { readPeriods, selectPeriod } from '../src/periods.ts';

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
