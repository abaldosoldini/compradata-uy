import type {Row} from './comparison';
import type {Period} from './periods';
export type EventMetric='llamados'|'adjudicaciones';
export type MonthlyDataset={summary:Row|null;monthly:Row[]};
export type Cell={count:number|null;share:number|null;state:'observed'|'partial'|'outside'|'unknown'|'missing'};
export function count(value:unknown):number|null {
 if((typeof value!=='number'&&typeof value!=='string')||String(value).trim()==='')return null;
 const n=Number(value);return Number.isSafeInteger(n)&&n>=0?n:null;
}
export function seasonalYear(period:Period,dataset:MonthlyDataset,metric:EventMetric){
 const cutoff=/^\d{4}-\d{2}-\d{2}$/.test(period.actualizacion_fuente??'')?period.actualizacion_fuente!:null;
 const total=count(dataset.summary?.[metric]);
 const byMonth=new Map<number,number|null>();
 for(const row of dataset.monthly){
  const m=/^(\d{4})-(0[1-9]|1[0-2])(?:-|$)/.exec(String(row.mes));
  if(!m||Number(m[1])!==period.anio)continue;
  const month=Number(m[2]);byMonth.set(month,byMonth.has(month)?null:count(row[metric]));
 }
 const monthCounts=Array.from({length:12},(_,i)=>byMonth.get(i+1)??null);
 const reconciled=total!==null&&monthCounts.every(n=>n!==null)&&monthCounts.reduce<number>((a,b)=>a+(b??0),0)===total;
 const cells:Cell[]=monthCounts.map((n,i)=>{
  const month=String(period.anio)+'-'+String(i+1).padStart(2,'0');
  // A source update is an upper bound on observation, not evidence of completeness.
  const lastDay=new Date(Date.UTC(period.anio,i+1,0)).getUTCDate();
  const state:Cell['state']=!cutoff?'unknown':month>cutoff.slice(0,7)?'outside':month===cutoff.slice(0,7)&&Number(cutoff.slice(8,10))<lastDay?'partial':'observed';
  if(n===null)return {count:null,share:null,state:'missing'};
  if(state==='outside'&&n===0)return {count:null,share:null,state};
  // A positive event after the reported update is retained, but coverage is uncertain.
  return {count:n,share:reconciled&&total!>0?n/total!*100:null,state:state==='outside'?'unknown':state};
 });
 return {cells,total,reconciled,cutoff};
}
