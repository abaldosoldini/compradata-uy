import React,{useEffect,useRef,useState} from 'react';
import {createRoot} from 'react-dom/client';
import {About} from './about';
import {rpc} from './services/api';
import './styles.css';
import {AwardedProducts} from './awarded-products';
import {CategoryModalities} from './category-modalities';
import {Comparison,fmt,fmtDate,metrics,type Row,type AnnualData} from './comparison';
import {FilterBar,readFilters,active,args,type Filters} from './filters';
type Year=2025|2026;
async function annual(year:Year,filters:Filters):Promise<AnnualData>{
 if(active(filters))return rpc<AnnualData>('obtener_indicadores_filtrados',{p_anio:year,...args(filters)});
 const a={p_anio:year};
 const [summary,monthly,categories,modalities,buyers,suppliers]=await Promise.all([rpc<Row|null>('obtener_resumen',a),rpc<Row[]>('obtener_evolucion_mensual',a),Promise.resolve([] as Row[]),Promise.resolve([] as Row[]),rpc<Row[]>('obtener_ranking_organismos',a),rpc<Row[]>('obtener_ranking_proveedores',a)]);
 if(!summary)throw new Error('No hay datos disponibles para '+year);
 return {summary,monthly,categories,modalities,buyers,suppliers};
}
function Trend({rows,summary}:{rows:Row[],summary:Row}){const ref=useRef<HTMLDivElement>(null);useEffect(()=>{let cleanup=()=>{};let disposed=false;void import('./charts').then(echarts=>{if(disposed||!ref.current)return;const c=echarts.init(ref.current);c.setOption({tooltip:{trigger:'axis'},legend:{bottom:0},grid:{left:45,right:20,top:20,bottom:55},xAxis:{type:'category',data:['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic']},yAxis:{type:'value',minInterval:1},series:[{name:'Llamados',type:'bar',data:Array.from({length:12},(_,i)=>rows.find(r=>Number(String(r.mes).slice(5,7))===i+1)?.llamados??null),itemStyle:{color:'#4b91c1'}},{name:'Adjudicaciones activas',type:'line',data:Array.from({length:12},(_,i)=>rows.find(r=>Number(String(r.mes).slice(5,7))===i+1)?.adjudicaciones??null),itemStyle:{color:'#a07b36'}}]});const o=new ResizeObserver(()=>c.resize());o.observe(ref.current);cleanup=()=>{o.disconnect();c.dispose()}});return()=>{disposed=true;cleanup()}},[rows]);return <section className='panel'><h2>El ritmo de las compras públicas</h2><p className='muted'>Último llamado: {fmtDate(summary.ultimo_llamado)} · Última adjudicación activa: {fmtDate(summary.ultima_adjudicacion)}<br/>Eventos por mes de inicio o adjudicación. No representan una tasa de éxito.</p><div ref={ref} role="img" aria-label="Evolución mensual de llamados y adjudicaciones activas" style={{height:280}}/><details className="compare-details"><summary>Ver cifras mensuales</summary><table className="compare-table"><thead><tr><th>Mes</th><th>Llamados</th><th>Adjudicaciones</th></tr></thead><tbody>{rows.map((r,i)=><tr key={i}><td>{String(r.mes).slice(0,7)}</td><td>{fmt(r.llamados)}</td><td>{fmt(r.adjudicaciones)}</td></tr>)}</tbody></table></details></section>}
function Ranking({rows,label,value,title,recordNote}:{rows:Row[],label:string,value:string,title:string,recordNote:string}){return <section className='panel'><h2>{title}</h2><p className='muted'>{recordNote}</p><div className="table" tabIndex={0} role="region" aria-label={title}><table className='ranking'><thead><tr><th>Pos.</th><th>Nombre</th><th>Cantidad</th></tr></thead><tbody>{!rows.length&&<tr><td colSpan={3}>No hay resultados para esta selección.</td></tr>}{rows.map((r,i)=><tr key={i}><td>{i+1}</td><td>{r[label]}</td><td>{fmt(r[value])}</td></tr>)}</tbody></table></div></section>}
type MarketMode='adjudicados'|'llamados';
function Market({year,data,mode,setMode,filters}:{year:Year,data:AnnualData,mode:MarketMode,setMode:(mode:MarketMode)=>void,filters:Filters}){
 return <div className="market">
  <div className="market-intro"><p className="eyebrow">MERCADO</p><h1>¿Qué compra el Estado?</h1><p>Consultá los artículos adjudicados o explorá las solicitudes del Estado.</p></div>
  <div className="segmented market-switch" role="group" aria-label="Análisis de mercado">
   <button aria-pressed={mode==='adjudicados'} onClick={()=>setMode('adjudicados')}>Artículos adjudicados</button>
   <button aria-pressed={mode==='llamados'} onClick={()=>setMode('llamados')}>Llamados y modalidades</button>
  </div>
  {mode==='adjudicados'?<AwardedProducts key={year} year={year} filters={filters}/>:<>
   <Trend rows={data.monthly} summary={data.summary}/>
   <CategoryModalities key={year} year={year} filters={filters}/>
  </>}
 </div>
}
function Explorer({year,filters}:{year:Year,filters:Filters}){
 const [searchError,setSearchError]=useState('');const [query,setQuery]=useState('');const [submitted,setSubmitted]=useState('');const [searched,setSearched]=useState(false);const [results,setResults]=useState<Row[]>([]);const [busy,setBusy]=useState(false);const [page,setPage]=useState(0);
 useEffect(()=>{void search(0,'')},[]);
 async function search(p=0,text=query){if(busy)return;setBusy(true);setSearchError('');setResults([]);try{setResults(await rpc<Row[]>('buscar_contrataciones',{p_anio:year,...args(filters),p_texto:text,p_limite:25,p_offset:p*25}));setSubmitted(text);setPage(p);setSearched(true)}catch(e){setSearchError(String(e))}finally{setBusy(false)}}
 return <section className="panel"><p className="eyebrow">EXPLORADOR</p><h1>Explorador de contrataciones</h1><p>Buscá por producto, servicio o título. Dejá el campo vacío para explorar los llamados de {year} que coinciden con los filtros.</p><form onSubmit={e=>{e.preventDefault();void search()}}><input aria-label="Buscar productos o servicios" placeholder="Producto o servicio" maxLength={200} value={query} onChange={e=>setQuery(e.target.value)}/><button disabled={busy}>{busy?'Buscando…':'Buscar'}</button></form>{searchError&&<p role="alert">{searchError}</p>}{searched&&!busy&&!results.length&&!searchError&&<p role="status">No se encontraron llamados.</p>}<div className="table explorer-table" tabIndex={0} role="region" aria-label="Resultados de búsqueda"><table><thead><tr><th>Llamado</th><th>Organismo</th><th>Fecha</th><th>Modalidad</th></tr></thead><tbody>{results.map(r=><tr key={String(r.ocid)}><td>{r.titulo}</td><td>{r.organismo}</td><td>{fmtDate(r.fecha)}</td><td>{r.modalidad_detalle}</td></tr>)}</tbody></table></div><button disabled={busy||page===0} onClick={()=>void search(page-1,submitted)}>Anterior</button> <button disabled={busy||results.length<25} onClick={()=>void search(page+1,submitted)}>Siguiente</button></section>
}
function App(){
 const validTabs=['inicio','mercado','organismos','proveedores','explorador','comparacion','metodologia'];
 const readTab=()=>{const hash=window.location.hash.slice(1);return (hash==='fuentes'||hash==='contacto')?'metodologia':validTabs.includes(hash)?hash:'inicio'};
 const [tab,setTab]=useState(readTab);
 useEffect(()=>{if(['#fuentes','#contacto'].includes(window.location.hash))requestAnimationFrame(()=>document.getElementById(window.location.hash.slice(1))?.scrollIntoView({block:'start'}));},[tab]);
 useEffect(()=>{const sync=()=>{setTab(readTab());if(['#fuentes','#contacto'].includes(window.location.hash)){requestAnimationFrame(()=>document.getElementById(window.location.hash.slice(1))?.scrollIntoView({block:'start'}));}else window.scrollTo({top:0,behavior:'instant'});};window.addEventListener('hashchange',sync);return()=>window.removeEventListener('hashchange',sync)},[]);
 const [marketMode,setMarketMode]=useState<MarketMode>('adjudicados');
 const [year,setYear]=useState<Year>(()=>{try{return localStorage.getItem('compradata-year')==='2025'?2025:2026}catch{return 2026}});
 const [filters,setFilters]=useState<Filters>(readFilters);
 useEffect(()=>{try{localStorage.setItem('compradata-filters',JSON.stringify(filters));localStorage.setItem('compradata-year',String(year))}catch{}},[filters,year]);
 const scope=JSON.stringify(filters);
 const [cache,setCache]=useState<Record<string,AnnualData>>({});
 const [error,setError]=useState('');
 const [retry,setRetry]=useState(0);
 const compare=tab==='comparacion';
 const cacheKey=year+scope;
 const data=cache[cacheKey];
 useEffect(()=>{
   let ignore=false;
   if(compare||tab==='metodologia'||tab==='explorador'){setError('');return;}
   const missing=data?[]:[year];
   setError('');
   if(!missing.length)return;
   Promise.all(missing.map(async y=>[y+scope,await annual(y,filters)] as const)).then(entries=>{
     if(!ignore)setCache(prev=>({...prev,...Object.fromEntries(entries)}));
   }).catch(e=>{if(!ignore)setError(e instanceof Error?e.message:String(e))});
   return()=>{ignore=true};
 },[year,tab,compare,retry,cache,scope]);
 const tabs=[['inicio','Panorama'],['mercado','Mercado'],['organismos','Organismos'],['proveedores','Proveedores'],['explorador','Explorador'],['metodologia','Sobre el proyecto']];
 function go(t:string){if(window.location.hash!==('#'+t))window.location.hash=t;setTab(t);window.scrollTo({top:0,behavior:'instant'})}
 function chooseYear(y:Year){setYear(y);if(compare)go('inicio')}
 return <><a className="skip-link" href="#contenido" onClick={e=>{e.preventDefault();document.getElementById('contenido')?.focus()}}>Saltar al contenido</a><header><button className="brand" onClick={()=>go('inicio')}>Compras Públicas <span>UY</span></button><nav aria-label="Navegación principal">{tabs.map(([id,name])=><a key={id} href={'#'+id} aria-current={tab===id?'page':undefined} className={tab===id?'selected':''}>{name}</a>)}<a className="nav-contact" href="#contacto"><svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><circle cx="12" cy="7" r="4"/><path d="M4 21v-2a8 8 0 0 1 16 0v2"/></svg>Contacto</a></nav></header><main id="contenido" tabIndex={-1}>{tab!=='metodologia'&&<><div className="global-scope"><div className="period-bar"><div className="period-control"><span className="period-label">Período</span><div className="segmented" role="group" aria-label="Seleccionar período"><button aria-pressed={!compare&&year===2026} onClick={()=>chooseYear(2026)}>2026</button><button aria-pressed={!compare&&year===2025} onClick={()=>chooseYear(2025)}>2025</button><button aria-pressed={compare} onClick={()=>go('comparacion')}>Comparar</button></div></div><button className="text-button period-source" onClick={()=>{window.location.hash='fuentes'}}>Cobertura y fuentes</button></div>
 <FilterBar value={filters} onChange={setFilters}/></div><div className="notice">{compare?'Comparación de 2025 y 2026 · Períodos equivalentes.':`Datos ${year}${year===2026?' · Año en curso':''}${data?.summary.actualizacion_fuente?' · Última actualización de la fuente: '+fmtDate(data.summary.actualizacion_fuente)+'.':''}`}</div></>}
 {compare&&<Comparison key={scope} filters={filters}/>}
 {tab==='inicio'&&<><div className="hero"><p className="eyebrow">DATOS ABIERTOS · URUGUAY</p><h1>Las compras públicas de Uruguay, en datos.</h1><p>Explorá qué compra el Estado, quiénes compran y quiénes lo abastecen, a partir de datos abiertos oficiales.</p></div>
 <div className="section-heading"><h2>El Estado como comprador</h2></div>
 {data&&<div className="cards">{metrics.map(([k,t,d])=><section className="panel" key={k}><small>{t}</small><strong className="metric">{fmt(data.summary[k])}</strong><p className="muted">{d}</p></section>)}</div>}
 {data&&<Trend rows={data.monthly} summary={data.summary}/>}
 <h2>Explorá el mercado de las compras públicas</h2><div className="guide">{[['mercado','02','¿Qué compra el Estado?','Consultá los productos y servicios adjudicados, rubros y modalidades.'],['organismos','03','¿Quiénes compran?','Identificá los organismos con más llamados.'],['proveedores','04','¿Quiénes le venden?','Conocé los proveedores con más adjudicaciones.'],['explorador','05','Buscá contrataciones','Buscá llamados por producto, servicio o título.'],['comparacion','06','¿Cómo evolucionan las compras públicas?','Compará la actividad de 2025 y 2026 durante períodos equivalentes.'],['metodologia','07','Detrás de los datos','Conocé las fuentes, los criterios y la arquitectura del observatorio.']].map(([id,n,t,d])=><button className="guide-card" key={id} onClick={()=>go(id)}><span className="eyebrow">{({mercado:'MERCADO',organismos:'ORGANISMOS',proveedores:'PROVEEDORES',explorador:'BUSCADOR',metodologia:'METODOLOGÍA',comparacion:'COMPARACIÓN'} as Record<string,string>)[id]}</span><strong>{t}</strong><span>{d}</span><b>{id==='comparacion'?'Comparar períodos →':id==='explorador'?'Buscar llamados →':id==='metodologia'?'Conocer el proyecto →':'Ver análisis →'}</b></button>)}</div></>}
 {error&&tab!=='explorador'&&tab!=='metodologia'&&<p role="alert">{error} <button onClick={()=>{setError('');setRetry(r=>r+1)}}>Reintentar</button></p>}
 {!compare&&!data&&!error&&tab!=='explorador'&&tab!=='metodologia'&&<p role="status">Cargando indicadores…</p>}
 {tab==='mercado'&&data&&<Market key={cacheKey} year={year} filters={filters} data={data} mode={marketMode} setMode={setMarketMode}/>}
 {tab==='organismos'&&data&&<><p className="eyebrow">ORGANISMOS</p><h1>¿Quiénes compran?</h1><p>Ranking por cantidad de llamados iniciados en {year}, no por gasto.</p><Ranking rows={data.buyers} label="organismo" value="llamados" title="Principales organismos compradores" recordNote={'Último llamado del año: '+fmtDate(data.summary.ultimo_llamado)}/></>}
 {tab==='proveedores'&&data&&<><p className="eyebrow">PROVEEDORES</p><h1>¿Quiénes le venden al Estado?</h1><p>Ranking por número de adjudicaciones activas, no por facturación.</p><Ranking rows={data.suppliers} label="proveedor" value="adjudicaciones" title="Principales adjudicatarios" recordNote={'Última adjudicación activa con proveedor: '+fmtDate(data.summary.ultima_adjudicacion_proveedor)}/></>}
 {tab==='explorador'&&<Explorer key={cacheKey} year={year} filters={filters}/>}
 {tab==='metodologia'&&<About/>}
 <footer><div><p>Compras Públicas · Iniciativa independiente · Datos abiertos ARCE / OCDS</p><p className="footer-credit">Desarrollado por <button className="text-button" onClick={()=>{window.location.hash='contacto'}}>Alessandro Baldo</button></p></div><button className="text-button" onClick={()=>go('metodologia')}>Metodología y fuentes →</button></footer></main></>
}
createRoot(document.getElementById('root')!).render(<App/>);

