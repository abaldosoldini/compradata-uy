import React,{useEffect,useRef,useState} from 'react';
import {createRoot} from 'react-dom/client';
import {About} from './about';
import {rpc} from './services/api';
import './styles.css';
import {AwardedProducts} from './awarded-products';
import {Modalities} from './category-modalities';
import {fmt,fmtDate,metrics,type Row,type AnnualData} from './comparison';
import {FilterBar,readFilters,active,args,EMPTY_FILTERS,type Filters} from './filters';
import {Providers} from './providers';
import {Organizations} from './organizations';
import {Explorer,type Entity,type EntityNavigation} from './explorer';
import {EmptyState} from './empty-state';
type Year=2025|2026;
async function annual(year:Year,filters:Filters,signal:AbortSignal):Promise<AnnualData>{
 if(active(filters))return rpc<AnnualData>('obtener_indicadores_filtrados',{p_anio:year,...args(filters)},signal);
 const a={p_anio:year};
 const [summary,monthly,categories,modalities,buyers,suppliers]=await Promise.all([rpc<Row|null>('obtener_resumen',a,signal),rpc<Row[]>('obtener_evolucion_mensual',a,signal),Promise.resolve([] as Row[]),Promise.resolve([] as Row[]),rpc<Row[]>('obtener_ranking_organismos',a,signal),rpc<Row[]>('obtener_ranking_proveedores',a,signal)]);
 if(!summary)throw new Error('No hay datos disponibles para '+year);
 return {summary,monthly,categories,modalities,buyers,suppliers};
}
function Trend({rows,summary}:{rows:Row[],summary:Row}){const ref=useRef<HTMLDivElement>(null);useEffect(()=>{let cleanup=()=>{};let disposed=false;void import('./charts').then(echarts=>{if(disposed||!ref.current)return;const c=echarts.init(ref.current);c.setOption({tooltip:{trigger:'axis'},legend:{bottom:0},grid:{left:45,right:20,top:20,bottom:55},xAxis:{type:'category',axisLabel:{color:'#61717D',hideOverlap:true},data:['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic']},yAxis:{type:'value',minInterval:1,axisLabel:{color:'#61717D'},splitLine:{lineStyle:{color:'#E3E8EA'}}},series:[{name:'Llamados',type:'bar',data:Array.from({length:12},(_,i)=>rows.find(r=>Number(String(r.mes).slice(5,7))===i+1)?.llamados??null),itemStyle:{color:'#39789C'}},{name:'Adjudicaciones activas',type:'line',data:Array.from({length:12},(_,i)=>rows.find(r=>Number(String(r.mes).slice(5,7))===i+1)?.adjudicaciones??null),itemStyle:{color:'#B2985C'}}]});const o=new ResizeObserver(()=>c.resize());o.observe(ref.current);cleanup=()=>{o.disconnect();c.dispose()}});return()=>{disposed=true;cleanup()}},[rows]);return <section className='panel'><h2>El ritmo de las compras públicas</h2><p className='muted'>Último llamado: {fmtDate(summary.ultimo_llamado)} · Última adjudicación activa: {fmtDate(summary.ultima_adjudicacion)}<br/>Eventos por mes de inicio o adjudicación. No representan una tasa de éxito.</p><div ref={ref} role="img" aria-label="Evolución mensual de llamados y adjudicaciones activas" style={{height:280}}/><details className="compare-details"><summary>Ver cifras mensuales</summary><table className="compare-table"><thead><tr><th>Mes</th><th>Llamados</th><th>Adjudicaciones</th></tr></thead><tbody>{rows.map((r,i)=><tr key={i}><td>{String(r.mes).slice(0,7)}</td><td>{fmt(r.llamados)}</td><td>{fmt(r.adjudicaciones)}</td></tr>)}</tbody></table></details></section>}
function SectionIntro({title,year,description,filters}:{title:string,year:Year,description:string,filters:Filters}){return <div className="hero overview-hero analytical-hero"><h1>{title} en {year}</h1><p>{description}{active(filters)?' Datos de la selección activa.':''}</p></div>}
function Market({year,filters,onReset}:{year:Year,filters:Filters,onReset?:()=>void}){
 return <div className="market product-market">
  <SectionIntro title="Productos y servicios" year={year} filters={filters} description="Identificá los bienes y servicios con más adjudicaciones registradas en el catálogo de ARCE."/>
  <AwardedProducts key={year} year={year} filters={filters} onReset={onReset}/>
 </div>
}
function App(){
 const validTabs=['inicio','mercado','modalidades','organismos','proveedores','explorador','metodologia'];
 const pathFor=(t:string)=>t==='mercado'?'productos-servicios':t;
 const readTab=()=>{const hash=window.location.hash.slice(1);const id=['articulos','productos-servicios'].includes(hash)?'mercado':hash==='contrataciones'?'explorador':hash;return (id==='fuentes'||id==='contacto')?'metodologia':validTabs.includes(id)?id:'inicio'};
 const [tab,setTab]=useState(readTab);
 const [menuOpen,setMenuOpen]=useState(false);
 const menuButton=useRef<HTMLButtonElement>(null);
 useEffect(()=>{setMenuOpen(false)},[tab]);
 const [target,setTarget]=useState<{kind:'organismos'|'proveedores',entity:Entity}|null>(null);
 const [explorerVisited,setExplorerVisited]=useState(tab==='explorador');
 useEffect(()=>{if(tab==='explorador')setExplorerVisited(true);setTarget(t=>t&&t.kind!==tab?null:t)},[tab]);
 useEffect(()=>{if(['#fuentes','#contacto'].includes(window.location.hash))requestAnimationFrame(()=>document.getElementById(window.location.hash.slice(1))?.scrollIntoView({block:'start'}));},[tab]);
 useEffect(()=>{const sync=()=>{setTab(readTab());if(['#fuentes','#contacto'].includes(window.location.hash)){requestAnimationFrame(()=>document.getElementById(window.location.hash.slice(1))?.scrollIntoView({block:'start'}));}else window.scrollTo({top:0,behavior:'instant'});};window.addEventListener('hashchange',sync);return()=>window.removeEventListener('hashchange',sync)},[]);
 const [year,setYear]=useState<Year>(()=>{try{return localStorage.getItem('compradata-year')==='2025'?2025:2026}catch{return 2026}});
 const [filters,setFilters]=useState<Filters>(readFilters);
 useEffect(()=>{try{localStorage.setItem('compradata-filters',JSON.stringify(filters));localStorage.setItem('compradata-year',String(year))}catch{}},[filters,year]);
 const scope=JSON.stringify(filters);
 const [cache,setCache]=useState<Record<string,AnnualData>>({});
 const [failure,setFailure]=useState<{key:string,message:string}|null>(null);
 const [retry,setRetry]=useState(0);
 const cacheKey=year+scope;
 const data=cache[cacheKey];
 const error=failure?.key===cacheKey?failure.message:'';
 const needsAnnual=tab!=='metodologia'&&tab!=='explorador';
 const clearFilters=active(filters)?()=>setFilters(EMPTY_FILTERS):undefined;
 useEffect(()=>{
   if(!needsAnnual||data)return;
   const controller=new AbortController();
   setFailure(null);
   const timer=window.setTimeout(()=>{
    annual(year,filters,controller.signal).then(value=>{
     if(!controller.signal.aborted)setCache(prev=>({...prev,[cacheKey]:value}));
    }).catch(e=>{
     if(!controller.signal.aborted)setFailure({key:cacheKey,message:e instanceof Error?e.message:'No se pudo completar la consulta.'});
    });
   },180);
   return()=>{window.clearTimeout(timer);controller.abort()};
 },[cacheKey,needsAnnual,data,retry]);
 const emptyGeneral=data&&Number(data.summary.llamados)===0&&Number(data.summary.adjudicaciones)===0;
 const tabs=[['inicio','General'],['mercado','Productos y servicios'],['modalidades','Modalidades'],['organismos','Organismos'],['proveedores','Proveedores'],['explorador','Explorador'],['metodologia','Sobre el proyecto']];
 function go(t:string){const path=pathFor(t);if(window.location.hash!==('#'+path))window.location.hash=path;setTab(t);window.scrollTo({top:0,behavior:'instant'})}
 const openEntity:EntityNavigation=(kind,entity)=>{setTarget({kind,entity});go(kind)};
 function chooseYear(y:Year){setYear(y)}
 return <><a className="skip-link" href="#contenido" onClick={e=>{e.preventDefault();document.getElementById('contenido')?.focus()}}>Saltar al contenido</a><header className={menuOpen?'navigation-open':''} onKeyDown={e=>{if(e.key==='Escape'&&menuOpen){setMenuOpen(false);menuButton.current?.focus()}}}><button className="brand" onClick={()=>{setMenuOpen(false);go('inicio')}}>Compras Públicas <span>UY</span></button><button ref={menuButton} className="mobile-menu-button" type="button" aria-expanded={menuOpen} aria-controls="main-navigation" onClick={()=>setMenuOpen(v=>!v)}><span className="menu-glyph" aria-hidden="true"><i/><i/><i/></span>Menú</button><nav id="main-navigation" aria-label="Navegación principal">{tabs.map(([id,name])=><a key={id} href={'#'+pathFor(id)} aria-current={tab===id?'page':undefined} className={tab===id?'selected':''} onClick={()=>setMenuOpen(false)}>{name}</a>)}<a className="nav-contact" href="#contacto" onClick={()=>setMenuOpen(false)}><svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><circle cx="12" cy="7" r="4"/><path d="M4 21v-2a8 8 0 0 1 16 0v2"/></svg>Contacto</a></nav></header><main id="contenido" tabIndex={-1}>{tab!=='metodologia'&&<><div className="global-scope"><div className="period-bar"><div className="period-control"><span className="period-label">Período</span><div className="segmented" role="group" aria-label="Seleccionar período"><button aria-pressed={year===2026} onClick={()=>chooseYear(2026)}>2026</button><button aria-pressed={year===2025} onClick={()=>chooseYear(2025)}>2025</button></div></div><FilterBar value={filters} onChange={setFilters}/></div></div><div className="notice scope-notice"><span>{`Datos ${year}${year===2026?' · Año en curso':''}${data?.summary.actualizacion_fuente?' · Última actualización de la fuente: '+fmtDate(data.summary.actualizacion_fuente)+'.':''}`}</span><button className="text-button period-source" onClick={()=>{window.location.hash='fuentes'}}>Cobertura y fuentes</button></div></>}
 {tab==='inicio'&&<><div className="hero overview-hero"><h1>Compras públicas en {year}</h1><p>Actividad de contratación del Estado uruguayo, a partir de datos oficiales.</p></div>
 {data&&<div className="cards">{metrics.map(([k,t,d])=><section className="panel" key={k}><small>{t}</small><strong className="metric">{fmt(data.summary[k])}</strong><p className="muted">{d}</p></section>)}</div>}
 {data&&(emptyGeneral?<section className="panel"><EmptyState message="No hay llamados ni adjudicaciones activas para el período y los filtros seleccionados." onReset={clearFilters}/></section>:<Trend rows={data.monthly} summary={data.summary}/>)}
 <section className="year-explore" aria-label={'Explorar compras de '+year}>
 <h2>Explorá las compras públicas de {year}</h2>
 <div className="guide year-guide">{[
 ['mercado','Productos y servicios','Ranking de bienes y servicios adjudicados según el catálogo de ARCE.','Ver productos y servicios'],
 ['modalidades','Modalidades de contratación','Distribución de llamados por procedimiento y rubro.','Ver modalidades'],
 ['organismos','Organismos compradores','Ranking y perfiles de organismos compradores.','Ver organismos'],
 ['proveedores','Proveedores adjudicatarios','Ranking y perfiles comerciales de adjudicatarios.','Ver proveedores'],
 ['explorador','Explorador de contrataciones','Consultá llamados registrados, sus productos, proveedores y la fuente oficial.','Explorar llamados']
 ].map(([id,title,description,action])=><button className="guide-card" key={id} onClick={()=>go(id)}><strong>{title}</strong><span>{description}</span><b>{action} →</b></button>)}</div>
 <div className="overview-resources" aria-label="Metodología">
  <button type="button" onClick={()=>go('metodologia')}><span><strong>Metodología y fuentes</strong><small>Conocé los criterios y el origen de los datos.</small></span><span aria-hidden="true">→</span></button>
 </div>
 </section></>}
 {error&&tab!=='explorador'&&tab!=='metodologia'&&tab!=='mercado'&&<section className="panel query-failure" role="alert"><strong>No pudimos cargar los indicadores.</strong><p>{error} Esto no significa que no haya datos.</p><button onClick={()=>{setFailure(null);setRetry(r=>r+1)}}>Reintentar</button>{clearFilters&&<button className="text-button" onClick={clearFilters}>Restablecer filtros</button>}</section>}
 {!data&&!error&&tab!=='explorador'&&tab!=='metodologia'&&tab!=='mercado'&&<p role="status">Cargando indicadores…</p>}
 {tab==='mercado'&&<Market key={cacheKey} year={year} filters={filters} onReset={clearFilters}/>}
 {tab==='modalidades'&&<><SectionIntro title="Modalidades de contratación" year={year} filters={filters} description="Conocé cómo se distribuyen los llamados por procedimiento de contratación y rubro."/>
 {data&&(Number(data.summary.llamados)===0?<section className="panel"><EmptyState message="No hay llamados registrados con este período y combinación de filtros." onReset={clearFilters}/></section>:<Modalities key={cacheKey} year={year} filters={filters} data={data}/>)}</>}
 {tab==='organismos'&&<Organizations key={target?.kind==='organismos'?target.entity.id:'list'} year={year} filters={filters} data={data} onReset={clearFilters} failed={!!error} initial={target?.kind==='organismos'?target.entity:undefined} onEntity={openEntity} onReturn={explorerVisited?()=>go('explorador'):undefined}/>}
 {tab==='proveedores'&&<Providers key={target?.kind==='proveedores'?target.entity.id:'list'} year={year} filters={filters} data={data} onReset={clearFilters} failed={!!error} initial={target?.kind==='proveedores'?target.entity:undefined} onEntity={openEntity} onReturn={explorerVisited?()=>go('explorador'):undefined}/>}
 {(tab==='explorador'||explorerVisited)&&<div className="explorer-root" hidden={tab!=='explorador'}><Explorer key={cacheKey} year={year} filters={filters} onEntity={openEntity} onReset={clearFilters}/></div>}
 {tab==='metodologia'&&<About/>}
 <footer><div><p>Compras Públicas · Iniciativa independiente · Datos abiertos ARCE / OCDS</p><p className="footer-credit">Desarrollado por <button className="text-button" onClick={()=>{window.location.hash='contacto'}}>Alessandro Baldo</button></p></div><button className="text-button" onClick={()=>go('metodologia')}>Metodología y fuentes →</button></footer></main></>
}
createRoot(document.getElementById('root')!).render(<App/>);

