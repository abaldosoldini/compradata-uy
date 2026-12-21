import React,{useEffect,useRef,useState} from 'react';
import {createRoot} from 'react-dom/client';
import {About} from './about';
import {rpc} from './services/api';
import './styles.css';
import {AwardedProducts} from './awarded-products';
import {CategoryModalities} from './category-modalities';
import {fmt,fmtDate,metrics,type Row,type AnnualData} from './comparison';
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
function SectionIntro({title,year,description,filters}:{title:string,year:Year,description:string,filters:Filters}){return <div className="hero overview-hero analytical-hero"><h1>{title} en {year}</h1><p>{description}{active(filters)?' Datos de la selección activa.':''}</p></div>}
function Ranking({rows,label,value,title,recordNote,entityLabel,eventLabel,entityCount,eventCount,showRank=true,filtered}:{rows:Row[],label:string,value:string,title:string,recordNote:string,entityLabel:string,eventLabel:string,entityCount:unknown,eventCount:unknown,showRank?:boolean,filtered:boolean}){
 const ranked=rows.filter(r=>r[label==='organismo'?'organismo_id':'proveedor_id']!=null);
 return <section className="panel scoped-ranking">
  <div className="analysis-summary"><div><small>{entityLabel}</small><strong>{fmt(entityCount)}</strong></div><div><small>{eventLabel}</small><strong>{fmt(eventCount)}</strong></div><span className="muted">{recordNote}</span></div>
  <div className="ranking-heading"><h2>{title}</h2>{ranked.length>0&&showRank&&<span className="muted">Mostrando {fmt(ranked.length)} de {fmt(entityCount)}</span>}</div>
  <div className="table" tabIndex={0} role="region" aria-label={title}><table className={'ranking'+(!showRank?' ranking-single':'')}><thead><tr>{showRank&&<th scope="col">Pos.</th>}<th scope="col">{label==='organismo'?'Organismo':'Proveedor'}</th><th scope="col">{eventLabel}</th></tr></thead><tbody>{!ranked.length&&<tr><td colSpan={showRank?3:2}>{filtered?'No hay resultados para los filtros seleccionados.':'No hay resultados en este año.'}</td></tr>}{ranked.map((r,i)=><tr key={i}>{showRank&&<td>{i+1}</td>}<td>{r[label]??r[label==='organismo'?'organismo_id':'proveedor_id']}</td><td>{fmt(r[value])}</td></tr>)}</tbody></table></div>
 </section>
}
type MarketMode='adjudicados'|'llamados';
function Market({year,data,mode,setMode,filters}:{year:Year,data:AnnualData,mode:MarketMode,setMode:(mode:MarketMode)=>void,filters:Filters}){
 return <div className="market">
  <SectionIntro title="Mercado de compras públicas" year={year} filters={filters} description="Artículos adjudicados, rubros solicitados y modalidades de contratación."/>
  <div className="segmented market-switch" role="group" aria-label="Análisis de mercado">
   <button aria-pressed={mode==='adjudicados'} onClick={()=>setMode('adjudicados')}>Artículos adjudicados</button>
   <button aria-pressed={mode==='llamados'} onClick={()=>setMode('llamados')}>Llamados y modalidades</button>
  </div>
  {mode==='adjudicados'?<AwardedProducts key={year} year={year} filters={filters}/>:<>
   <Trend rows={data.monthly} summary={data.summary}/>
   <CategoryModalities key={year} year={year} filters={filters} preloaded={data.categoryModalities}/>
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
 const validTabs=['inicio','mercado','organismos','proveedores','explorador','metodologia'];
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
 const cacheKey=year+scope;
 const data=cache[cacheKey];
 useEffect(()=>{
   let ignore=false;
   if(tab==='metodologia'||tab==='explorador'){setError('');return;}
   const missing=data?[]:[year];
   setError('');
   if(!missing.length)return;
   Promise.all(missing.map(async y=>[y+scope,await annual(y,filters)] as const)).then(entries=>{
     if(!ignore)setCache(prev=>({...prev,...Object.fromEntries(entries)}));
   }).catch(e=>{if(!ignore)setError(e instanceof Error?e.message:String(e))});
   return()=>{ignore=true};
 },[year,tab,retry,cache,scope]);
 const tabs=[['inicio','General'],['mercado','Mercado'],['organismos','Organismos'],['proveedores','Proveedores'],['explorador','Explorador'],['metodologia','Sobre el proyecto']];
 function go(t:string){if(window.location.hash!==('#'+t))window.location.hash=t;setTab(t);window.scrollTo({top:0,behavior:'instant'})}
 function chooseYear(y:Year){setYear(y)}
 return <><a className="skip-link" href="#contenido" onClick={e=>{e.preventDefault();document.getElementById('contenido')?.focus()}}>Saltar al contenido</a><header><button className="brand" onClick={()=>go('inicio')}>Compras Públicas <span>UY</span></button><nav aria-label="Navegación principal">{tabs.map(([id,name])=><a key={id} href={'#'+id} aria-current={tab===id?'page':undefined} className={tab===id?'selected':''}>{name}</a>)}<a className="nav-contact" href="#contacto"><svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><circle cx="12" cy="7" r="4"/><path d="M4 21v-2a8 8 0 0 1 16 0v2"/></svg>Contacto</a></nav></header><main id="contenido" tabIndex={-1}>{tab!=='metodologia'&&<><div className="global-scope"><div className="period-bar"><div className="period-control"><span className="period-label">Período</span><div className="segmented" role="group" aria-label="Seleccionar período"><button aria-pressed={year===2026} onClick={()=>chooseYear(2026)}>2026</button><button aria-pressed={year===2025} onClick={()=>chooseYear(2025)}>2025</button></div></div><FilterBar value={filters} onChange={setFilters}/></div></div><div className="notice scope-notice"><span>{`Datos ${year}${year===2026?' · Año en curso':''}${data?.summary.actualizacion_fuente?' · Última actualización de la fuente: '+fmtDate(data.summary.actualizacion_fuente)+'.':''}`}</span><button className="text-button period-source" onClick={()=>{window.location.hash='fuentes'}}>Cobertura y fuentes</button></div></>}
 {tab==='inicio'&&<><div className="hero overview-hero"><h1>Compras públicas en {year}</h1><p>Actividad de contratación del Estado uruguayo, a partir de datos oficiales.</p></div>
 {data&&<div className="cards">{metrics.map(([k,t,d])=><section className="panel" key={k}><small>{t}</small><strong className="metric">{fmt(data.summary[k])}</strong><p className="muted">{d}</p></section>)}</div>}
 {data&&<Trend rows={data.monthly} summary={data.summary}/>}
 <section className="year-explore" aria-label={'Explorar compras de '+year}>
 <h2>Explorá las compras públicas de {year}</h2>
 <div className="guide year-guide">{[
 ['mercado','Productos y servicios','Artículos adjudicados, rubros y modalidades de contratación.','Ver mercado'],
 ['organismos','Organismos compradores','Ranking por cantidad de llamados iniciados.','Ver organismos'],
 ['proveedores','Proveedores adjudicatarios','Ranking por cantidad de adjudicaciones activas.','Ver proveedores'],
 ['explorador','Explorador de llamados','Encontrá contrataciones por producto, servicio o título.','Buscar llamados']
 ].map(([id,title,description,action])=><button className="guide-card" key={id} onClick={()=>go(id)}><strong>{title}</strong><span>{description}</span><b>{action} →</b></button>)}</div>
 <div className="overview-resources" aria-label="Metodología">
  <button type="button" onClick={()=>go('metodologia')}><span><strong>Metodología y fuentes</strong><small>Conocé los criterios y el origen de los datos.</small></span><span aria-hidden="true">→</span></button>
 </div>
 </section></>}
 {error&&tab!=='explorador'&&tab!=='metodologia'&&<p role="alert">{error} <button onClick={()=>{setError('');setRetry(r=>r+1)}}>Reintentar</button></p>}
 {!data&&!error&&tab!=='explorador'&&tab!=='metodologia'&&<p role="status">Cargando indicadores…</p>}
 {tab==='mercado'&&!data&&<SectionIntro title="Mercado de compras públicas" year={year} filters={filters} description="Artículos adjudicados, rubros solicitados y modalidades de contratación."/>}
 {tab==='mercado'&&data&&<Market key={cacheKey} year={year} filters={filters} data={data} mode={marketMode} setMode={setMarketMode}/>}
 {tab==='organismos'&&<SectionIntro title="Organismos compradores" year={year} filters={filters} description="Actividad por cantidad de llamados iniciados, no por gasto."/>}
 {tab==='organismos'&&data&&<Ranking rows={data.buyers} label="organismo" value="llamados" title={filters.buyer?'Organismo seleccionado':'Organismos por cantidad de llamados'} recordNote={'Último llamado: '+fmtDate(data.summary.ultimo_llamado)} entityLabel="Organismos con llamados" eventLabel="Llamados" entityCount={data.summary.organismos} eventCount={data.summary.llamados} showRank={!filters.buyer} filtered={active(filters)}/>} 
 {tab==='proveedores'&&<SectionIntro title="Proveedores adjudicatarios" year={year} filters={filters} description="Decisiones activas por proveedor, no facturación. Una decisión puede contar para más de un proveedor."/>}
 {tab==='proveedores'&&data&&<Ranking rows={data.suppliers} label="proveedor" value="adjudicaciones" title="Proveedores por adjudicaciones activas" recordNote={'Última adjudicación con proveedor: '+fmtDate(data.summary.ultima_adjudicacion_proveedor)} entityLabel="Proveedores distintos" eventLabel="Adjudicaciones activas" entityCount={data.summary.proveedores} eventCount={data.summary.adjudicaciones} filtered={active(filters)}/>} 
 {tab==='explorador'&&<Explorer key={cacheKey} year={year} filters={filters}/>}
 {tab==='metodologia'&&<About/>}
 <footer><div><p>Compras Públicas · Iniciativa independiente · Datos abiertos ARCE / OCDS</p><p className="footer-credit">Desarrollado por <button className="text-button" onClick={()=>{window.location.hash='contacto'}}>Alessandro Baldo</button></p></div><button className="text-button" onClick={()=>go('metodologia')}>Metodología y fuentes →</button></footer></main></>
}
createRoot(document.getElementById('root')!).render(<App/>);

