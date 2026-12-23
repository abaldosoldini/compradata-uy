import test from 'node:test';
import assert from 'node:assert/strict';
import {seasonalYear,count} from '../src/seasonality-model.ts';
const period={anio:2026,actualizacion_fuente:'2026-03-15'};
const monthly=Array.from({length:12},(_,i)=>({mes:'2026-'+String(i+1).padStart(2,'0')+'-01',llamados:[2,3,5][i]??0,adjudicaciones:i===0?4:0}));
test('shares reconcile exactly with the annual event total and exclude future zero cells',()=>{
 const s=seasonalYear(period,{summary:{llamados:10},monthly},'llamados');
 assert.equal(s.reconciled,true);
 assert.equal(s.cells[2].state,'partial');
 assert.equal(s.cells[3].state,'outside');
 assert.equal(s.cells[3].count,null);
 assert.equal(s.cells.reduce((a,c)=>a+(c.share??0),0),100);
});
test('zero annual totals and mismatched monthly counts do not produce percentages',()=>{
 assert.equal(seasonalYear(period,{summary:{llamados:11},monthly},'llamados').cells[0].share,null);
 const zero=seasonalYear(period,{summary:{llamados:0},monthly:monthly.map(r=>({...r,llamados:0}))},'llamados');
 assert.equal(zero.cells[0].count,0);assert.equal(zero.cells[0].share,null);
});
test('unknown source dates and missing records remain explicit; wrong-year rows ignored',()=>{
 const r=seasonalYear({...period,actualizacion_fuente:null},{summary:{adjudicaciones:4},monthly:monthly.slice(0,1).concat([{mes:'2025-02-01',adjudicaciones:1}])},'adjudicaciones');
 assert.equal(r.cells[0].state,'unknown');assert.equal(r.cells[1].state,'missing');assert.equal(r.reconciled,false);
});
test('duplicate months, null, negative and fractional counts are rejected',()=>{
 assert.equal(seasonalYear(period,{summary:{llamados:10},monthly:[...monthly,monthly[0]]},'llamados').reconciled,false);
 for(const v of [null,'',-1,0.5,undefined])assert.equal(count(v),null);
});
