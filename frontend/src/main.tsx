import React,{useEffect,useRef,useState} from 'react';
import {createRoot} from 'react-dom/client';
import * as echarts from 'echarts';
import {rpc} from './services/api';
import './styles.css';
import {AwardedProducts} from './awarded-products';
import {CategoryModalities} from './category-modalities';
import {Comparison,fmt,fmtDate,metrics,type Row,type AnnualData} from './comparison';
type Year=2025|2026;
async function annual(year:Year):Promise<AnnualData>{
 const a={p_anio:year};
 const [summary,monthly,categories,modalities,buyers,suppliers]=await Promise.all([rpc<Row|null>('obtener_resumen',a),rpc<Row[]>('obtener_evolucion_mensual',a),rpc<Row[]>('obtener_categorias',a),rpc<Row[]>('obtener_modalidades',a),rpc<Row[]>('obtener_ranking_organismos',a),rpc<Row[]>('obtener_ranking_proveedores',a)]);
 if(!summary)throw new Error('No hay datos disponibles para '+year);
 return {summary,monthly,categories,modalities,buyers,suppliers};
}
function Trend({rows,summary}:{rows:Row[],summary:Row}){const ref=useRef<HTMLDivElement>(null);useEffect(()=>{if(!ref.current)return;const c=echarts.init(ref.current);c.setOption({tooltip:{trigger:'axis'},legend:{bottom:0},grid:{left:45,right:20,top:20,bottom:55},xAxis:{type:'category',data:['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic']},yAxis:{type:'value',minInterval:1},series:[{name:'Llamados',type:'bar',data:rows.map(r=>r.llamados),itemStyle:{color:'#4b91c1'}},{name:'Adjudicaciones activas',type:'line',data:rows.map(r=>r.adjudicaciones),itemStyle:{color:'#a07b36'}}]});const o=new ResizeObserver(()=>c.resize());o.observe(ref.current);return()=>{o.disconnect();c.dispose()}},[rows]);return <section className='panel'><h2>El ritmo de las compras públicas</h2><p className='muted'>Último llamado: {fmtDate(summary.ultimo_llamado)} · Última adjudicación activa: {fmtDate(summary.ultima_adjudicacion)}<br/>Eventos por mes de inicio o adjudicación. No representan una tasa de éxito.</p><div ref={ref} style={{height:280}}/></section>}
function Ranking({rows,label,value,title,recordNote}:{rows:Row[],label:string,value:string,title:string,recordNote:string}){return <section className='panel'><h2>{title}</h2><p className='muted'>{recordNote}</p><table className='ranking'><thead><tr><th>Pos.</th><th>Nombre</th><th>Cantidad</th></tr></thead><tbody>{rows.map((r,i)=><tr key={i}><td>{i+1}</td><td>{r[label]}</td><td>{fmt(r[value])}</td></tr>)}</tbody></table></section>}
function Chart({rows,label,value,title,recordNote}:{rows:Row[],label:string,value:string,title:string,recordNote:string}){
 const ref=useRef<HTMLDivElement>(null);
 useEffect(()=>{if(!ref.current)return;const c=echarts.init(ref.current);c.setOption({tooltip:{trigger:'axis'},grid:{left:12,right:25,top:15,bottom:15,containLabel:true},xAxis:{type:'value'},yAxis:{type:'category',inverse:true,data:rows.map(r=>String(r[label])),axisLabel:{width:180,overflow:'break'}},series:[{type:'bar',data:rows.map(r=>r[value]),itemStyle:{color:'#4b91c1',borderRadius:4}}]});const observer=new ResizeObserver(()=>c.resize());observer.observe(ref.current);return()=>{observer.disconnect();c.dispose()}},[rows,label,value]);
 return <section className="panel"><h2>{title}</h2><p className="muted">{recordNote}</p><div ref={ref} style={{height:Math.max(240,rows.length*48)}}/></section>
}
type MarketMode='adjudicados'|'llamados';
function Market({year,data,mode,setMode}:{year:Year,data:AnnualData,mode:MarketMode,setMode:(mode:MarketMode)=>void}){
 return <div className="market">
  <div className="market-intro"><p className="eyebrow">02 / MERCADO</p><h1>¿Qué compra el Estado?</h1><p>Consultá los artículos adjudicados o explorá las solicitudes del Estado.</p></div>
  <div className="segmented market-switch" role="group" aria-label="Análisis de mercado">
   <button aria-pressed={mode==='adjudicados'} onClick={()=>setMode('adjudicados')}>Artículos adjudicados</button>
   <button aria-pressed={mode==='llamados'} onClick={()=>setMode('llamados')}>Llamados y modalidades</button>
  </div>
  {mode==='adjudicados'?<AwardedProducts key={year} year={year}/>:<>
   <Trend rows={data.monthly} summary={data.summary}/>
   <CategoryModalities key={year} year={year}/>
   <Chart rows={data.modalities} label="modalidad_detalle" value="llamados" title="Llamados por modalidad" recordNote={'Último llamado registrado: '+fmtDate(data.summary.ultimo_llamado)}/>
  </>}
 </div>
}
function Explorer({year}:{year:Year}){
 const [searchError,setSearchError]=useState('');const [query,setQuery]=useState('');const [submitted,setSubmitted]=useState('');const [searched,setSearched]=useState(false);const [results,setResults]=useState<Row[]>([]);const [busy,setBusy]=useState(false);const [page,setPage]=useState(0);
 async function search(p=0,text=query){if(busy)return;setBusy(true);setSearchError('');setResults([]);try{setResults(await rpc<Row[]>('buscar_contrataciones',{p_anio:year,p_texto:text,p_limite:25,p_offset:p*25}));setSubmitted(text);setPage(p);setSearched(true)}catch(e){setSearchError(String(e))}finally{setBusy(false)}}
 return <section className="panel"><p className="eyebrow">05 / EXPLORADOR</p><h1>Explorador de contrataciones</h1><p>Buscá por producto, servicio o título. Dejá el campo vacío para explorar todos los llamados de {year}.</p><form onSubmit={e=>{e.preventDefault();void search()}}><input aria-label="Buscar productos o servicios" placeholder="Producto o servicio" value={query} onChange={e=>setQuery(e.target.value)}/><button disabled={busy}>{busy?'Buscando…':'Buscar'}</button></form>{searchError&&<p role="alert">{searchError}</p>}{searched&&!busy&&!results.length&&!searchError&&<p role="status">No se encontraron llamados.</p>}<div className="table"><table><thead><tr><th>Llamado</th><th>Organismo</th><th>Fecha</th><th>Modalidad</th></tr></thead><tbody>{results.map(r=><tr key={String(r.ocid)}><td>{r.titulo}</td><td>{r.organismo}</td><td>{r.fecha}</td><td>{r.modalidad_detalle}</td></tr>)}</tbody></table></div><button disabled={busy||page===0} onClick={()=>void search(page-1,submitted)}>Anterior</button> <button disabled={busy||results.length<25} onClick={()=>void search(page+1,submitted)}>Siguiente</button></section>
}
function App(){
 const [tab,setTab]=useState('inicio');
 const [marketMode,setMarketMode]=useState<MarketMode>('adjudicados');
 const [year,setYear]=useState<Year>(2026);
 const [cache,setCache]=useState<Partial<Record<Year,AnnualData>>>({});
 const [error,setError]=useState('');
 const [retry,setRetry]=useState(0);
 const compare=tab==='comparacion';
 const data=cache[year];
 useEffect(()=>{
   let ignore=false;
   if(compare){setError('');return;}
   const needed=[year];
   const missing=needed.filter(y=>!cache[y]);
   setError('');
   if(!missing.length)return;
   Promise.all(missing.map(async y=>[y,await annual(y)] as const)).then(entries=>{
     if(!ignore)setCache(prev=>({...prev,...Object.fromEntries(entries)}));
   }).catch(e=>{if(!ignore)setError(e instanceof Error?e.message:String(e))});
   return()=>{ignore=true};
 },[year,compare,retry,cache]);
 const tabs=[['inicio','Panorama'],['mercado','Mercado'],['organismos','Organismos'],['proveedores','Proveedores'],['explorador','Explorador'],['metodologia','Sobre el proyecto']];
 function go(t:string){setTab(t);window.scrollTo({top:0,behavior:'auto'})}
 function chooseYear(y:Year){setYear(y);if(compare)setTab('inicio')}
 return <><header><button className="brand" onClick={()=>go('inicio')}>Compras Públicas <span>UY</span></button><nav>{tabs.map(([id,name])=><button key={id} className={(tab===id)?'selected':''} onClick={()=>go(id)}>{name}</button>)}</nav></header><main><div className="period-bar"><div className="period-control"><span className="period-label">Período</span><div className="segmented" role="group" aria-label="Seleccionar período"><button aria-pressed={!compare&&year===2026} onClick={()=>chooseYear(2026)}>2026</button><button aria-pressed={!compare&&year===2025} onClick={()=>chooseYear(2025)}>2025</button><button aria-pressed={compare} onClick={()=>go('comparacion')}>Comparar</button></div></div><button className="text-button period-source" onClick={()=>go('metodologia')}>Cobertura y fuentes</button></div>
 <div className="notice">{compare?'Comparación de los registros disponibles en períodos equivalentes · Cobertura nacional no verificada.':`Datos ${year} · Archivos de origen incorporados íntegramente. Cobertura nacional no verificada.${year===2026?' Año en curso.':''}${data?.summary.actualizacion_fuente?' Última actualización de la fuente: '+fmtDate(data.summary.actualizacion_fuente)+'.':''}`}</div>
 {compare&&<Comparison/>}
 {tab==='inicio'&&<><div className="hero"><p className="eyebrow">DATOS ABIERTOS · URUGUAY</p><h1>Las compras públicas de Uruguay, en datos.</h1><p>Una guía visual e interactiva para entender qué compra el Estado, quiénes compran y quiénes lo abastecen. Basada en datos abiertos oficiales.</p><button className="text-button" onClick={()=>go('explorador')}>Buscar contrataciones →</button></div>
 <div className="section-heading"><h2>01 / El Estado como comprador</h2></div>
 {data&&<div className="cards">{metrics.map(([k,t,d])=><section className="panel" key={k}><small>{t}</small><strong className="metric">{fmt(data.summary[k])}</strong><p className="muted">{d}</p></section>)}</div>}
 {data&&<Trend rows={data.monthly} summary={data.summary}/>}
 <h2>Una guía para entender las compras públicas</h2><div className="guide">{[['mercado','02','¿Qué compra el Estado?','Consultá los productos y servicios adjudicados, rubros y modalidades.'],['organismos','03','¿Quiénes compran?','Identificá los organismos con más llamados.'],['proveedores','04','¿Quiénes le venden?','Conocé los proveedores con más adjudicaciones.'],['explorador','05','Buscá contrataciones','Buscá llamados por producto, servicio o título.'],['metodologia','06','Detrás de los datos','Conocé las fuentes, los criterios y la arquitectura del observatorio.'],['comparacion','07','¿Cómo evolucionan las compras públicas?','Compará la actividad de 2025 y 2026 durante períodos equivalentes.']].map(([id,n,t,d])=><button className="guide-card" key={id} onClick={()=>go(id)}><span className="eyebrow">{n} / {({mercado:'MERCADO',organismos:'ORGANISMOS',proveedores:'PROVEEDORES',explorador:'BUSCADOR',metodologia:'METODOLOGÍA',comparacion:'COMPARACIÓN'} as Record<string,string>)[id]}</span><strong>{t}</strong><span>{d}</span><b>{id==='comparacion'?'Comparar períodos →':id==='explorador'?'Buscar llamados →':id==='metodologia'?'Ver metodología →':'Ver análisis →'}</b></button>)}</div></>}
 {error&&tab!=='explorador'&&tab!=='metodologia'&&<p role="alert">{error} <button onClick={()=>{setError('');setRetry(r=>r+1)}}>Reintentar</button></p>}
 {!compare&&!data&&!error&&tab!=='explorador'&&tab!=='metodologia'&&<p role="status">Cargando indicadores…</p>}
 {tab==='mercado'&&data&&<Market key={year} year={year} data={data} mode={marketMode} setMode={setMarketMode}/>}
 {tab==='organismos'&&data&&<><p className="eyebrow">03 / ORGANISMOS</p><h1>¿Quiénes compran?</h1><p>Ranking por cantidad de llamados iniciados en {year}, no por gasto.</p><Ranking rows={data.buyers} label="organismo" value="llamados" title="Principales organismos compradores" recordNote={'Último llamado del año: '+fmtDate(data.summary.ultimo_llamado)}/></>}
 {tab==='proveedores'&&data&&<><p className="eyebrow">04 / PROVEEDORES</p><h1>¿Quiénes le venden al Estado?</h1><p>Ranking por número de adjudicaciones activas, no por facturación.</p><Ranking rows={data.suppliers} label="proveedor" value="adjudicaciones" title="Principales adjudicatarios" recordNote={'Última adjudicación activa con proveedor: '+fmtDate(data.summary.ultima_adjudicacion_proveedor)}/></>}
 {tab==='explorador'&&<Explorer key={year} year={year}/>}
 {tab==='metodologia'&&<section className="panel"><p className="eyebrow">06 / METODOLOGÍA</p><h1>Detrás de los datos</h1><p>Compras Públicas es una iniciativa independiente de Alessandro Baldo para facilitar el acceso a información sobre compras públicas.</p><h2>De los datos a la información</h2><div className="pipeline">{['ARCE / OCDS · Datos oficiales','Python · Procesamiento y validación','PostgreSQL · Modelo e indicadores','Supabase · API de lectura','React / ECharts · Visualización','Cloudflare Pages · Publicación'].map(t=><div key={t}>{t}</div>)}</div><h2>Metodología</h2><p>Los llamados se cuentan por fecha de inicio y las adjudicaciones activas por fecha de adjudicación. Son eventos distintos. Las categorías pueden superponerse. La base incluye distintas modalidades, no solo licitaciones. No se presentan montos monetarios ni estimaciones nacionales.</p><h2>Cobertura y comparación</h2><p>Los años se definen por la fecha del evento (inicio del llamado en hora de Uruguay o fecha de adjudicación), no por la fecha de actualización del archivo. Los registros de procedimientos, llamados, adjudicaciones, artículos y relaciones con proveedores de los archivos compilados de 2025 y 2026 se incorporaron íntegramente y se reconciliaron por identificador. Esto no garantiza que los archivos contengan todas las compras públicas del país. Las fechas faltantes o inválidas quedan sin fecha normalizada y no entran en los indicadores anuales; los datos sin catálogo o modalidad permanecen identificados como tales. La fecha de actualización de la fuente se indica en el encabezado; las fechas de los últimos eventos se calculan dentro de cada período. Diciembre de 2026 está en curso. El comparador permite seleccionar los mismos meses calendario en ambos años y excluye el mes de la última actualización. Esto evita comparar un mes incompleto con uno completo, pero no garantiza una cobertura equivalente. Se comparan únicamente los conteos observados y no se presentan porcentajes de crecimiento. Los rubros se vinculan al catálogo ARCE disponible. Los artículos adjudicados se identifican por código del catálogo oficial y se cuentan una vez por adjudicación activa. Cuando no existe modalidad vinculada al llamado, no se infiere. Las adjudicaciones no confirman la entrega ni el pago.</p><p>Fuente: Agencia Reguladora de Compras Estatales (ARCE), datos OCDS recopilados por el <a href="https://data.open-contracting.org/es/publication/43">Registro de Datos de Open Contracting Partnership</a>. Licencia de Datos Abiertos – Uruguay. Datos transformados, normalizados y agregados para este observatorio.</p><a href="https://github.com/abaldosoldini/compradata-uy">Consultar código y documentación</a> · <a href="https://github.com/abaldosoldini/compradata-uy/blob/main/docs/completitud_archivos.md">Auditoría de completitud</a></section>}
 <footer><p>Compras Públicas · Iniciativa independiente · Datos abiertos ARCE / OCDS</p><button className="text-button" onClick={()=>go('metodologia')}>Metodología y fuentes →</button></footer></main></>
}
createRoot(document.getElementById('root')!).render(<App/>);
