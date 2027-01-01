import {useEffect,useMemo,useRef,useState} from 'react';
import {rpc} from './services/api';
import {FilterBar,active,args,EMPTY_FILTERS,type Filters} from './filters';
import {fmt,fmtDate,type AnnualData,type Row} from './comparison';
import {seasonalYear,type EventMetric,type MonthlyDataset,type Cell} from './seasonality-model';
import type {Period} from './periods';
const months=['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic'];
const stateText:Record<Cell['state'],string>={observed:'Registros disponibles; completitud no certificada',partial:'Mes de actualización, posiblemente parcial',outside:'Posterior a la actualización informada',unknown:'Cobertura no acreditada',missing:'Dato mensual no disponible'};
async function loadYear(year:number,filters:Filters,signal:AbortSignal):Promise<MonthlyDataset>{
 if(active(filters))return rpc<AnnualData>('obtener_indicadores_filtrados',{p_anio:year,...args(filters)},signal);
 const [summary,monthly]=await Promise.all([rpc<Row|null>('obtener_resumen',{p_anio:year},signal),rpc<Row[]>('obtener_evolucion_mensual',{p_anio:year},signal)]);
 return {summary,monthly};
}
export function Seasonality({periods}:{periods:Period[]}){
 const [selected,setSelected]=useState(()=>periods.slice(0,3).map(p=>p.anio));
 const [filters,setFilters]=useState<Filters>(EMPTY_FILTERS);
 const [metric,setMetric]=useState<EventMetric>('llamados');
 const [mode,setMode]=useState<'count'|'share'>('count');
 const [cache,setCache]=useState<Record<string,MonthlyDataset>>({});
 const [errors,setErrors]=useState<string[]>([]);
 const [retry,setRetry]=useState(0);
 const scope=JSON.stringify(filters);
 const years=useMemo(()=>periods.filter(p=>selected.includes(p.anio)).sort((a,b)=>a.anio-b.anio),[periods,selected]);
 const keyFor=(y:number)=>scope+':'+y;
 const selectionKey=years.map(p=>p.anio).join(',');
 useEffect(()=>{
  const ctrl=new AbortController();
  setErrors([]);
  const timer=window.setTimeout(async()=>{
   // Sequential years avoid concurrent heavy filtered RPCs. Cache successful results by exact scope.
   for(const p of years){
    const key=keyFor(p.anio);
    if(ctrl.signal.aborted)break;
    if(cache[key])continue;
    try{
     const result=await loadYear(p.anio,filters,ctrl.signal);
     if(!ctrl.signal.aborted)setCache(old=>({...old,[key]:result}));
    }catch{
     if(!ctrl.signal.aborted)setErrors(old=>[...old,key]);
    }
   }
  },200);
  return()=>{clearTimeout(timer);ctrl.abort()};
 },[scope,selectionKey,retry]);
 const rows=useMemo(()=>years.map(period=>({period,model:cache[keyFor(period.anio)]?seasonalYear(period,cache[keyFor(period.anio)],metric):null,error:errors.includes(keyFor(period.anio))})),[years,cache,scope,metric,errors]);
 const ready=rows.filter(r=>r.model!==null);
 const pending=rows.some(r=>!r.model&&!r.error);
 const bad=rows.some(r=>r.error);
 const ref=useRef<HTMLDivElement>(null);
 const format=(v:number|null)=>v===null?'—':mode==='share'?v.toLocaleString('es-UY',{maximumFractionDigits:2})+' %':fmt(v);
 const chartHeight=Math.max(230,rows.length*42+100);
 useEffect(()=>{
  let disposed=false,cleanup=()=>{};
  if(!ref.current||!ready.length)return;
  void import('./charts').then(echarts=>{
   if(disposed||!ref.current)return;
   const el=ref.current,c=echarts.init(el);
   const values=rows.flatMap((r,y)=>r.model?r.model.cells.map((cell,x)=>({x,y,cell,value:mode==='share'?cell.share:cell.count})):[]);
   const max=Math.max(1,...values.map(v=>v.value??0));
   const notAvailable=values.filter(v=>v.value===null).map(v=>({value:[v.x,v.y,0],itemStyle:{color:'#e1e5e7'},label:{show:true,formatter:'—',color:'#61717d'}}));
   c.setOption({animation:false,grid:{left:55,right:12,top:24,bottom:65},xAxis:{type:'category',data:months,axisLabel:{interval:0,fontSize:10}},yAxis:{type:'category',data:rows.map(r=>String(r.period.anio)),axisLabel:{fontSize:12}},visualMap:{min:0,max,dimension:2,seriesIndex:0,orient:'horizontal',left:'center',bottom:0,calculable:false,inRange:{color:['#eff7fa','#76bdd8','#16496a']},formatter:(v:number)=>mode==='share'?v.toFixed(1)+' %':fmt(v)},tooltip:{trigger:'item',formatter:(params:any)=>{const [x,y]=params.value;const row=rows[y];const cell=row.model?.cells[x];return months[x]+' '+row.period.anio+'<br/>'+format(cell?(mode==='share'?cell.share:cell.count):null)+'<br/>'+(cell?stateText[cell.state]:'Sin datos disponibles')+(cell&&mode==='share'?' · '+fmt(cell.count)+' registros':'')}},series:[{type:'heatmap',data:values.filter(v=>v.value!==null).map(v=>({value:[v.x,v.y,v.value],itemStyle:{borderColor:'#fff',borderWidth:2,...(v.cell.state==='partial'||v.cell.state==='unknown'?{borderColor:'#94753f',borderWidth:2}:{} )}})),emphasis:{itemStyle:{borderWidth:2,borderColor:'#173b3d'}}},{type:'heatmap',data:notAvailable,itemStyle:{borderColor:'#fff',borderWidth:2}}]});
   const resize=new ResizeObserver(()=>c.resize());resize.observe(el);cleanup=()=>{resize.disconnect();c.dispose()};
  });
  return()=>{disposed=true;cleanup()};
 },[rows,mode]);
 return <section className="tools-page">
  <div className="hero overview-hero"><h1>Herramientas</h1><p>Análisis estadístico de las compras públicas.</p></div>
  <section className="panel seasonality-panel"><h2>Estacionalidad</h2><p className="muted">Compará la distribución mensual de los llamados y las adjudicaciones entre años.</p>
   <div className="tool-controls">
    <fieldset><legend>Períodos</legend><div className="tool-years">{periods.map(p=><label key={p.anio}><input type="checkbox" checked={selected.includes(p.anio)} onChange={e=>setSelected(old=>e.target.checked?[...old,p.anio]:old.filter(y=>y!==p.anio))}/>{p.anio}</label>)}</div></fieldset>
    <label>Indicador<select value={metric} onChange={e=>setMetric(e.target.value as EventMetric)}><option value="llamados">Llamados</option><option value="adjudicaciones">Adjudicaciones</option></select></label>
    <label>Visualización<select value={mode} onChange={e=>setMode(e.target.value as 'count'|'share')}><option value="count">Cantidad de registros</option><option value="share">Participación del total anual observado (%)</option></select></label>
   </div>
   <div className="tool-scope global-scope"><div className="period-bar"><span>Filtros de estacionalidad</span><FilterBar value={filters} onChange={setFilters}/></div></div>
   <p className="muted">La participación divide los registros de cada mes por el total anual registrado con los mismos filtros. No representa una estimación del año completo: la fecha de actualización no certifica cobertura mensual ni completitud histórica.</p>
   {rows.length===0&&<p role="status">Seleccioná al menos un período.</p>}
   {pending&&<p role="status">Cargando datos mensuales…</p>}
   {bad&&<p role="alert">No se pudieron cargar todos los períodos. <button type="button" onClick={()=>setRetry(n=>n+1)}>Reintentar</button></p>}
   {ready.length>0&&<>
    {ready.every(r=>r.model?.total===0)&&!pending&&!bad&&<p role="status">No se registraron eventos con esta selección. La cobertura puede estar incompleta.</p>}
    {mode==='share'&&ready.some(r=>!r.model?.reconciled||!r.model.total)&&<p role="status">No se calcula participación si el total es cero, desconocido o no coincide con la suma mensual.</p>}
    <div className="heatmap-scroll"><div ref={ref} style={{height:chartHeight,minWidth:580}} role="img" aria-label="Mapa de calor de estacionalidad por mes y año"/></div>
    <p className="muted">Gris (—): dato no disponible o mes posterior a la actualización sin registros. Borde ocre: mes posiblemente parcial o cobertura no acreditada. Cero: no hay registros para el filtro; no demuestra ausencia de actividad.</p>
    <details className="compare-details"><summary>Ver cifras mensuales y cobertura</summary><div className="table"><table className="seasonality-table"><thead><tr><th scope="col">Año</th><th scope="col">Total observado</th>{months.map(m=><th scope="col" key={m}>{m}</th>)}</tr></thead><tbody>{rows.map(r=><tr key={r.period.anio}><th scope="row">{r.period.anio}</th><td>{fmt(r.model?.total)}</td>{months.map((m,i)=>{const cell=r.model?.cells[i];return <td key={m} title={cell?stateText[cell.state]:undefined}>{format(cell?(mode==='share'?cell.share:cell.count):null)}</td>})}</tr>)}</tbody></table></div></details>
    <ul className="coverage-list">{rows.map(r=><li key={r.period.anio}>{r.period.anio}: {r.period.actualizacion_fuente?'actualización informada '+fmtDate(r.period.actualizacion_fuente):'fecha de actualización no informada'}{r.model&&!r.model.reconciled?' · serie mensual no reconciliada':''}{r.error?' · error de consulta':''}</li>)}</ul>
   </>}
   <p className="muted">Eventos por sus propias fechas. Adjudicaciones con estado activo en la fuente; no implica contratos vigentes.</p>
  </section>
 </section>;
}
