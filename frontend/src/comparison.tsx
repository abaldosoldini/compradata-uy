import {useEffect,useRef,useState} from 'react';
import * as echarts from 'echarts';

export type Row=Record<string,string|number|null>;
export type AnnualData={summary:Row,monthly:Row[],categories:Row[],modalities:Row[],buyers:Row[],suppliers:Row[]};
export const fmt=(n:unknown)=>n==null?'—':Number(n).toLocaleString('es-UY');
export const metrics=[
  ['llamados','Llamados','Procesos con llamado iniciado en el año.'],
  ['adjudicaciones','Adjudicaciones activas','Decisiones de adjudicación registradas en el año.'],
  ['organismos','Organismos compradores','Organismos distintos con llamados.'],
  ['proveedores','Proveedores adjudicatarios','Proveedores distintos con adjudicaciones activas.']
] as const;
const MONTHS=['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic'];
const YEAR_COLORS=['#8b9bac','#356b91'];

function CompareTrend({earlier,later}:{earlier:AnnualData,later:AnnualData}){
  const [metric,setMetric]=useState<'llamados'|'adjudicaciones'>('llamados');
  const ref=useRef<HTMLDivElement>(null);
  useEffect(()=>{
    if(!ref.current)return;
    const chart=echarts.init(ref.current);
    const values=(rows:Row[])=>MONTHS.map((_,i)=>{
      const month=rows.find(r=>String(r.mes).slice(5,7)===String(i+1).padStart(2,'0'));
      return month?.[metric]??null;
    });
    chart.setOption({
      color:YEAR_COLORS,
      tooltip:{trigger:'axis',axisPointer:{type:'shadow'}},
      legend:{bottom:0,selectedMode:false},
      grid:{left:16,right:16,top:18,bottom:52,containLabel:true},
      xAxis:{type:'category',data:MONTHS,axisLabel:{interval:'auto',hideOverlap:true}},
      yAxis:{type:'value',min:0,minInterval:1,axisLabel:{formatter:(v:number)=>fmt(v)}},
      series:[{name:'2025',type:'bar',data:values(earlier.monthly),itemStyle:{borderRadius:[3,3,0,0]},barMaxWidth:24},
        {name:'2026',type:'bar',data:values(later.monthly),itemStyle:{borderRadius:[3,3,0,0]},barMaxWidth:24}]
    });
    const observer=new ResizeObserver(()=>chart.resize());observer.observe(ref.current);
    return()=>{observer.disconnect();chart.dispose()};
  },[earlier,later,metric]);
  return <section className="panel compare-panel">
    <div className="compare-heading"><h2>Evolución mensual</h2>
    <div className="segmented" role="group" aria-label="Indicador del gráfico">
      <button aria-pressed={metric==='llamados'} onClick={()=>setMetric('llamados')}>Llamados</button>
      <button aria-pressed={metric==='adjudicaciones'} onClick={()=>setMetric('adjudicaciones')}>Adjudicaciones</button>
    </div></div>
    <p className="muted">Comparación de eventos registrados por mes. Diciembre de 2026 es parcial.</p>
    <div ref={ref} role="img" aria-label={'Comparación mensual de '+metric+' en 2025 y 2026'} style={{width:'100%',height:320}}/>
    <details className="compare-details"><summary>Ver cifras del gráfico</summary>
      <table className="compare-table"><thead><tr><th>Mes</th><th>2025</th><th>2026</th></tr></thead><tbody>
      {MONTHS.map((m,i)=><tr key={m}><td>{m}{i===11?' *':''}</td><td>{fmt(earlier.monthly[i]?.[metric])}</td><td>{fmt(later.monthly[i]?.[metric])}</td></tr>)}
      </tbody></table><p className="muted">* Diciembre de 2026: período incompleto.</p>
    </details>
  </section>
}
function Distribution({earlier,later}:{earlier:AnnualData,later:AnnualData}){
  const [dimension,setDimension]=useState<'categories'|'modalities'>('categories');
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
    <p className="muted">{dimension==='categories'?'Un llamado puede pertenecer a más de un rubro.':'Los conteos se agrupan según la modalidad registrada.'}</p>
    <div className="table"><table className="compare-table"><thead><tr><th>{dimension==='categories'?'Rubro':'Modalidad'}</th><th>2025</th><th>2026</th></tr></thead><tbody>
      {sorted.map((r,i)=><tr key={i}><td>{r.name}</td><td>{fmt(r.a)}</td><td>{fmt(r.b)}</td></tr>)}
    </tbody></table></div>
  </section>
}
export function Comparison({earlier,later}:{earlier:AnnualData,later:AnnualData}){
  return <div className="comparison">
    <div className="compare-intro"><h1>2025 frente a 2026</h1><p>Compará los registros disponibles, con la misma definición de cada indicador.</p></div>
    <section className="panel compare-panel"><h2>Panorama de ambos años</h2>
      <table className="compare-table summary-table"><thead><tr><th>Indicador</th><th><i className="year-dot year-2025"/>2025</th><th><i className="year-dot year-2026"/>2026</th></tr></thead><tbody>
        {metrics.map(([k,t])=><tr key={k}><th scope="row">{t}</th><td>{fmt(earlier.summary[k])}</td><td>{fmt(later.summary[k])}</td></tr>)}
      </tbody></table>
      <p className="muted">La cobertura de los archivos difiere entre años. Los conteos no representan variaciones del mercado nacional.</p>
    </section>
    <CompareTrend earlier={earlier} later={later}/>
    <Distribution earlier={earlier} later={later}/>
  </div>
}
