import {useEffect,useRef,useState} from 'react';
import {active,args,type Filters} from './filters';
import {rpc} from './services/api';

export type Row=Record<string,string|number|null>;
export type AnnualData={summary:Row,monthly:Row[],categories:Row[],modalities:Row[],buyers:Row[],suppliers:Row[]};
export const fmt=(n:unknown)=>n==null?'—':Number(n).toLocaleString('es-UY');
export const fmtDate=(value:unknown)=>typeof value==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(value)?value.split('-').reverse().join('/'):'Sin registros';
export const metrics=[
  ['llamados','Llamados','Procesos con llamado iniciado en el año.'],
  ['adjudicaciones','Adjudicaciones activas','Decisiones de adjudicación registradas en el año.'],
  ['organismos','Organismos compradores','Organismos distintos con llamados.'],
  ['proveedores','Proveedores adjudicatarios','Proveedores distintos con adjudicaciones activas.']
] as const;
const MONTHS=['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic'];
const MONTH_NAMES=['Enero','Febrero','Marzo','Abril','Mayo','Junio','Julio','Agosto','Setiembre','Octubre','Noviembre','Diciembre'];
type PeriodData=Pick<AnnualData,'summary'|'monthly'|'categories'|'modalities'>;
type PeriodComparison={corte:string,maxMes:number,desde:number,hasta:number,earlier:PeriodData|null,later:PeriodData|null};
const YEAR_COLORS=['#8b9bac','#356b91'];

type Metric='llamados'|'adjudicaciones';
type Dimension='categories'|'modalities';
function CompareTrend({earlier,later,metric,setMetric}:{earlier:PeriodData,later:PeriodData,metric:Metric,setMetric:(value:Metric)=>void}){
  const months=earlier.monthly.map(row=>Number(String(row.mes).slice(5,7))-1);
  const ref=useRef<HTMLDivElement>(null);
  useEffect(()=>{
    let cleanup=()=>{};let disposed=false;
    void import('./charts').then(echarts=>{if(disposed||!ref.current)return;
    const chart=echarts.init(ref.current);
    const values=(rows:Row[])=>months.map(i=>{
      const month=rows.find(r=>String(r.mes).slice(5,7)===String(i+1).padStart(2,'0'));
      return month?.[metric]??null;
    });
    chart.setOption({
      color:YEAR_COLORS,
      tooltip:{trigger:'axis',axisPointer:{type:'shadow'}},
      legend:{bottom:0,selectedMode:false},
      grid:{left:16,right:16,top:18,bottom:52,containLabel:true},
      xAxis:{type:'category',data:months.map(i=>MONTHS[i]),axisLabel:{interval:'auto',hideOverlap:true}},
      yAxis:{type:'value',min:0,minInterval:1,axisLabel:{formatter:(v:number)=>fmt(v)}},
      series:[{name:'2025',type:'bar',data:values(earlier.monthly),itemStyle:{borderRadius:[3,3,0,0]},barMaxWidth:24},
        {name:'2026',type:'bar',data:values(later.monthly),itemStyle:{borderRadius:[3,3,0,0]},barMaxWidth:24}]
    });
    const observer=new ResizeObserver(()=>chart.resize());observer.observe(ref.current);
    cleanup=()=>{observer.disconnect();chart.dispose()};});
    return()=>{disposed=true;cleanup()};
  },[earlier,later,metric]);
  return <section className="panel compare-panel">
    <div className="compare-heading"><h2>Evolución mensual</h2>
    <div className="segmented" role="group" aria-label="Indicador del gráfico">
      <button aria-pressed={metric==='llamados'} onClick={()=>setMetric('llamados')}>Llamados</button>
      <button aria-pressed={metric==='adjudicaciones'} onClick={()=>setMetric('adjudicaciones')}>Adjudicaciones</button>
    </div></div>
    <p className="muted">{metric==='llamados'?'Último llamado':'Última adjudicación activa'} del período · 2025: {fmtDate(earlier.summary[metric==='llamados'?'ultimo_llamado':'ultima_adjudicacion'])} · 2026: {fmtDate(later.summary[metric==='llamados'?'ultimo_llamado':'ultima_adjudicacion'])}</p>
    <div ref={ref} role="img" aria-label={'Comparación mensual de '+metric+' en 2025 y 2026'} style={{width:'100%',height:320}}/>
    <details className="compare-details"><summary>Ver cifras del gráfico</summary>
      <table className="compare-table"><thead><tr><th>Mes</th><th>2025</th><th>2026</th></tr></thead><tbody>
      {months.map((m,i)=><tr key={m}><td>{MONTHS[m]}</td><td>{fmt(earlier.monthly.find(r=>Number(String(r.mes).slice(5,7))===m+1)?.[metric])}</td><td>{fmt(later.monthly.find(r=>Number(String(r.mes).slice(5,7))===m+1)?.[metric])}</td></tr>)}
      </tbody></table>
    </details>
  </section>
}
function Distribution({earlier,later,dimension,setDimension}:{earlier:PeriodData,later:PeriodData,dimension:Dimension,setDimension:(value:Dimension)=>void}){
  const rows=new Map<string,{name:string,a:number,b:number}>();
  const add=(data:Row[],year:'a'|'b')=>{
    for(const row of data){
      const raw=dimension==='categories'?row.familia_codigo:row.modalidad_detalle;
      const key=raw==null?'__unclassified':String(raw);
      const name=String((dimension==='categories'?row.familia:row.modalidad_detalle)??'Sin clasificar');
      const entry=rows.get(key)??{name,a:0,b:0};entry[year]+=Number(row.llamados??0);rows.set(key,entry);
    }
  };
  add(earlier[dimension],'a');add(later[dimension],'b');
  const sorted=[...rows.values()].sort((a,b)=>(b.a+b.b)-(a.a+a.b)||a.name.localeCompare(b.name,'es'));
  return <section className="panel compare-panel">
    <div className="compare-heading"><h2>Distribución de los llamados</h2>
      <div className="segmented" role="group" aria-label="Dimensión de comparación">
        <button aria-pressed={dimension==='categories'} onClick={()=>setDimension('categories')}>Rubros</button>
        <button aria-pressed={dimension==='modalities'} onClick={()=>setDimension('modalities')}>Modalidades</button>
      </div>
    </div>
    <p className="muted">Último llamado del período · 2025: {fmtDate(earlier.summary[dimension==='categories'?'ultimo_rubro':'ultimo_llamado'])} · 2026: {fmtDate(later.summary[dimension==='categories'?'ultimo_rubro':'ultimo_llamado'])}{dimension==='categories'&&<><br/>Un llamado puede pertenecer a más de un rubro.</>}</p>
    <div className="table"><table className="compare-table"><thead><tr><th>{dimension==='categories'?'Rubro':'Modalidad'}</th><th>2025</th><th>2026</th></tr></thead><tbody>
      {sorted.map((r,i)=><tr key={i}><td>{r.name}</td><td>{fmt(r.a)}</td><td>{fmt(r.b)}</td></tr>)}
    </tbody></table></div>
  </section>
}
export function Comparison({filters}:{filters:Filters}){
  const [range,setRange]=useState<{desde:number,hasta:number|null}>({desde:1,hasta:null});
  const [data,setData]=useState<PeriodComparison|null>(null);
  const [loading,setLoading]=useState(true);
  const [error,setError]=useState('');
  const [retry,setRetry]=useState(0);
  const [metric,setMetric]=useState<Metric>('llamados');
  const [dimension,setDimension]=useState<Dimension>('categories');
  useEffect(()=>{
    let ignore=false;
    setLoading(true);setError('');
    rpc<PeriodComparison>('obtener_comparacion_periodo',{p_mes_desde:range.desde,p_mes_hasta:range.hasta})
      .then(async result=>{
        if(active(filters)&&result.earlier&&result.later){
          const a={...args(filters),p_mes_desde:result.desde,p_mes_hasta:result.hasta};
          const [earlier,later]=await Promise.all([rpc<PeriodData>('obtener_indicadores_filtrados',{p_anio:2025,...a}),rpc<PeriodData>('obtener_indicadores_filtrados',{p_anio:2026,...a})]);
          result={...result,earlier,later};
        }
        if(ignore)return;
        if(!result.earlier||!result.later)throw new Error('No hay un período equivalente disponible.');
        setData(result);
      }).catch(()=>{if(!ignore)setError('No pudimos cargar la comparación.')})
      .finally(()=>{if(!ignore)setLoading(false)});
    return()=>{ignore=true};
  },[range,retry,filters]);
  const end=range.hasta??data?.maxMes??1;
  const matches=!!data&&data.desde===range.desde&&data.hasta===end;
  const ready=matches&&!loading&&!error&&data?.earlier&&data?.later;
  const months=Array.from({length:data?.maxMes??0},(_,i)=>i+1);
  const date=data?.corte?.split('-').reverse().join('/');
  const period=range.desde===end?MONTH_NAMES[end-1]:MONTH_NAMES[range.desde-1]+' – '+MONTH_NAMES[end-1].toLowerCase();
  return <div className="comparison">
    <div className="compare-intro"><h1>2025 frente a 2026</h1><p>Compará el mismo período de ambos años.</p></div>
    {data&&<section className="panel compare-panel filter-panel" aria-label="Período de comparación">
      <div className="compare-filter">
        <label>Desde<select value={range.desde} onChange={e=>{const desde=Number(e.target.value);setRange({desde,hasta:Math.max(desde,end)})}}>{months.map(m=><option key={m} value={m}>{MONTH_NAMES[m-1]}</option>)}</select></label>
        <label>Hasta<select value={end} onChange={e=>setRange({...range,hasta:Number(e.target.value)})}>{months.filter(m=>m>=range.desde).map(m=><option key={m} value={m}>{MONTH_NAMES[m-1]}</option>)}</select></label>
        <button className="text-button reset-period" onClick={()=>setRange({desde:1,hasta:null})}>Restablecer período</button>
      </div>
      <p className="muted period-explanation">Se excluye el mes de la última actualización de la fuente ({date}). La cobertura de las compras públicas nacionales no está verificada.</p>
    </section>}
    {error&&<section className="panel compare-panel" role="alert">{error} <button onClick={()=>setRetry(r=>r+1)}>Reintentar</button></section>}
    {!error&&(!ready)&&<p role="status">Cargando comparación…</p>}
    {ready&&data.earlier&&data.later&&<>
    <section className="panel compare-panel"><div className="compare-heading"><h2>Panorama de ambos años</h2><span className="range-caption">{period}</span></div>
      <table className="compare-table summary-table"><thead><tr><th>Indicador</th><th><i className="year-dot year-2025"/>2025</th><th><i className="year-dot year-2026"/>2026</th></tr></thead><tbody>
        {metrics.map(([k,t])=><tr key={k}><th scope="row">{t}</th><td>{fmt(data.earlier!.summary[k])}</td><td>{fmt(data.later!.summary[k])}</td></tr>)}
      </tbody></table>
      <p className="muted">Los conteos se limitan al período seleccionado, no representan la totalidad del mercado nacional.</p>
    </section>
    <CompareTrend earlier={data.earlier} later={data.later} metric={metric} setMetric={setMetric}/>
    <Distribution earlier={data.earlier} later={data.later} dimension={dimension} setDimension={setDimension}/>
    </>}
  </div>
}
