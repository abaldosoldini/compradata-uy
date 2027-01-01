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
import {EmptyState,hasMonthlyActivity,isZeroCount} from './empty-state';
import {classifyCutoff,cutoffNotice,readPeriods,selectPeriod,type Period} from './periods';
import {detailsFor,headlineFor,noteFor} from './limitations';
async function annual(year:number,filters:Filters,signal:AbortSignal):Promise<AnnualData>{
 if(active(filters))return rpc<AnnualData>('obtener_indicadores_filtrados',{p_anio:year,...args(filters)},signal);
 const a={p_anio:year};
 const [summary,monthly,categories,modalities,buyers,suppliers]=await Promise.all([rpc<Row|null>('obtener_resumen',a,signal),rpc<Row[]>('obtener_evolucion_mensual',a,signal),Promise.resolve([] as Row[]),Promise.resolve([] as Row[]),rpc<Row[]>('obtener_ranking_organismos',a,signal),rpc<Row[]>('obtener_ranking_proveedores',a,signal)]);
 if(!summary)throw new Error('No hay datos disponibles para '+year);
 return {summary,monthly,categories,modalities,buyers,suppliers};
}
function Trend({rows,summary,note}:{rows:Row[],summary:Row,note?:string}){const ref=useRef<HTMLDivElement>(null);useEffect(()=>{let cleanup=()=>{};let disposed=false;void import('./charts').then(echarts=>{if(disposed||!ref.current)return;const c=echarts.init(ref.current);c.setOption({tooltip:{trigger:'axis',valueFormatter:(value:unknown)=>fmt(value)},legend:{bottom:0},grid:{left:45,right:20,top:20,bottom:55},xAxis:{type:'category',axisLabel:{color:'#61717D',hideOverlap:true},data:['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic']},yAxis:{type:'value',minInterval:1,axisLabel:{color:'#61717D',formatter:(value:number)=>fmt(value)},splitLine:{lineStyle:{color:'#E3E8EA'}}},series:[{name:'Llamados',type:'bar',data:Array.from({length:12},(_,i)=>rows.find(r=>Number(String(r.mes).slice(5,7))===i+1)?.llamados??null),itemStyle:{color:'#39789C'}},{name:'Adjudicaciones',type:'line',data:Array.from({length:12},(_,i)=>rows.find(r=>Number(String(r.mes).slice(5,7))===i+1)?.adjudicaciones??null),itemStyle:{color:'#B2985C'}}]});const o=new ResizeObserver(()=>c.resize());o.observe(ref.current);cleanup=()=>{o.disconnect();c.dispose()}});return()=>{disposed=true;cleanup()}},[rows]);return <section className='panel'><h2>Evolución mensual</h2><p className='muted'>Último llamado: {fmtDate(summary.ultimo_llamado)} · Última adjudicación incluida: {fmtDate(summary.ultima_adjudicacion)}<br/>Eventos por fecha de inicio o adjudicación. Se incluyen adjudicaciones con estado activo en la fuente; no implica vigencia contractual.</p>{note&&<p className="data-note">{note}</p>}<div ref={ref} role="img" aria-label="Evolución mensual de llamados y adjudicaciones incluidas" style={{height:280}}/><details className="compare-details"><summary>Ver cifras mensuales</summary><table className="compare-table"><thead><tr><th>Mes</th><th>Llamados</th><th>Adjudicaciones</th></tr></thead><tbody>{rows.map((r,i)=><tr key={i}><td>{String(r.mes).slice(0,7)}</td><td>{fmt(r.llamados)}</td><td>{fmt(r.adjudicaciones)}</td></tr>)}</tbody></table></details></section>}
function PeriodLimits({period}:{period:Period}){return <details className="scope-limits"><summary><span>{headlineFor(period.anio)}</span> <span className="scope-limits-more">Qué tener en cuenta</span></summary><ul>{detailsFor(period.anio,classifyCutoff(period)).map(text=><li key={text}>{text}</li>)}</ul></details>}
function SectionIntro({title,year,description}:{title:string,year:number,description:string}){return <div className="hero overview-hero analytical-hero"><h1>{title} en {year}</h1><p>{description}</p></div>}
function Market({year,filters,onReset}:{year:number,filters:Filters,onReset?:()=>void}){
 return <div className="market product-market">
  <SectionIntro title="Productos y servicios" year={year} description="Bienes y servicios del catálogo ARCE."/>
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
 const [preferredYear,setPreferredYear]=useState<number|null>(()=>{
  try{const stored=localStorage.getItem('compradata-year');return stored&&/^\d+$/.test(stored)?Number(stored):null}catch{return null}
 });
 const [periods,setPeriods]=useState<Period[]|null>(null);
 const [periodError,setPeriodError]=useState(false);
 const [periodRetry,setPeriodRetry]=useState(0);
 useEffect(()=>{
  const controller=new AbortController();
  rpc<unknown>('obtener_periodos_habilitados',{},controller.signal).then(readPeriods).then(items=>{
   if(!controller.signal.aborted)setPeriods(items);
  }).catch(()=>{if(!controller.signal.aborted)setPeriodError(true)});
  return()=>controller.abort();
 },[periodRetry]);
 const period=selectPeriod(periods??[],preferredYear);
 const year=period?.anio;
 const [filters,setFilters]=useState<Filters>(readFilters);
 useEffect(()=>{try{localStorage.setItem('compradata-filters',JSON.stringify(filters))}catch{}},[filters]);
 const scope=JSON.stringify(filters);
 const [cache,setCache]=useState<Record<string,AnnualData>>({});
 const [failure,setFailure]=useState<{key:string,message:string}|null>(null);
 const [retry,setRetry]=useState(0);
 const cacheKey=year+':'+scope;
 const data=cache[cacheKey];
 const error=failure?.key===cacheKey?failure.message:'';
 const needsAnnual=tab!=='metodologia'&&tab!=='explorador';
 const clearFilters=active(filters)?()=>setFilters(EMPTY_FILTERS):undefined;
 useEffect(()=>{
   if(year===undefined||!needsAnnual||data)return;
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
 const emptyGeneral=data&&isZeroCount(data.summary.llamados)&&isZeroCount(data.summary.adjudicaciones);
 const tabs=[['inicio','General'],['modalidades','Modalidades'],['organismos','Organismos'],['proveedores','Proveedores'],['mercado','Productos y servicios'],['explorador','Explorador'],['metodologia','Sobre el proyecto']];
 function go(t:string){const path=pathFor(t);if(window.location.hash!==('#'+path))window.location.hash=path;setTab(t);window.scrollTo({top:0,behavior:'instant'})}
 const openEntity:EntityNavigation=(kind,entity)=>{setTarget({kind,entity});go(kind)};
 function chooseYear(y:number){
  setPreferredYear(y);
  try{localStorage.setItem('compradata-year',String(y))}catch{}
 }
 return <><a className="skip-link" href="#contenido" onClick={e=>{e.preventDefault();document.getElementById('contenido')?.focus()}}>Saltar al contenido</a><header className={menuOpen?'navigation-open':''} onKeyDown={e=>{if(e.key==='Escape'&&menuOpen){setMenuOpen(false);menuButton.current?.focus()}}}><button className="brand" onClick={()=>{setMenuOpen(false);go('inicio')}}>Compras Públicas <span>UY</span></button><button ref={menuButton} className="mobile-menu-button" type="button" aria-expanded={menuOpen} aria-controls="main-navigation" onClick={()=>setMenuOpen(v=>!v)}><span className="menu-glyph" aria-hidden="true"><i/><i/><i/></span>Menú</button><nav id="main-navigation" aria-label="Navegación principal">{tabs.map(([id,name])=><a key={id} href={'#'+pathFor(id)} aria-current={tab===id?'page':undefined} className={tab===id?'selected':''} onClick={()=>setMenuOpen(false)}>{name}</a>)}<a className="nav-contact" href="#contacto" onClick={()=>setMenuOpen(false)}><svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><circle cx="12" cy="7" r="4"/><path d="M4 21v-2a8 8 0 0 1 16 0v2"/></svg>Contacto</a></nav></header><main id="contenido" tabIndex={-1}>
 {tab!=='metodologia'&&year===undefined&&(periodError
  ?<section className="panel query-failure" role="alert"><strong>No pudimos cargar los períodos.</strong><button type="button" onClick={()=>{setPeriodError(false);setPeriodRetry(n=>n+1)}}>Reintentar</button></section>
  :periods?<section className="panel"><EmptyState message="No hay períodos habilitados."/></section>:<p role="status">Cargando períodos…</p>)}
 {tab!=='metodologia'&&period&&periods&&year!==undefined&&<>
 <div className="global-scope"><div className="period-bar"><div className="period-control"><span className="period-label">Período</span>
  {periods.length<=3
   ?<div className="segmented" role="group" aria-label="Seleccionar período">{periods.map(item=><button type="button" key={item.anio} aria-pressed={year===item.anio} onClick={()=>chooseYear(item.anio)}>{item.anio}</button>)}</div>
   :<select className="period-select" aria-label="Seleccionar período" value={year} onChange={event=>chooseYear(Number(event.target.value))}>{periods.map(item=><option key={item.anio} value={item.anio}>{item.anio}</option>)}</select>}
 </div><FilterBar value={filters} onChange={setFilters}/></div></div>
 <div className="notice scope-notice"><span>{cutoffNotice(period)}</span><button className="text-button period-source" onClick={()=>{window.location.hash='fuentes'}}>Cobertura y fuentes</button></div>
 <PeriodLimits period={period}/>
 {tab==='inicio'&&<><div className="hero overview-hero"><h1>Compras públicas en {year}</h1><p>Observatorio de contrataciones del Estado</p></div>
 {data&&!emptyGeneral&&<div className="cards">{metrics.map(([k,t,d])=><section className="panel" key={k}><small>{t}</small><strong className="metric">{fmt(data.summary[k])}</strong><p className="muted">{d}</p>{k==='proveedores'&&noteFor(year,'proveedores')&&<p className="data-note">{noteFor(year,'proveedores')}</p>}</section>)}</div>}
 {emptyGeneral&&<section className="panel"><EmptyState message="No hay llamados ni adjudicaciones que cumplan los criterios para el período y los filtros seleccionados." onReset={clearFilters}/></section>}
 {data&&!emptyGeneral&&hasMonthlyActivity(data.monthly)&&<Trend rows={data.monthly} summary={data.summary} note={noteFor(year,'mensual')}/>}
 <section className="year-explore" aria-label={'Explorar compras de '+year}>
 <h2>Explorá los datos</h2>
 <div className="guide year-guide">{[
 ['modalidades','Modalidades','Cómo se contrata'],
 ['organismos','Organismos','Quiénes compran'],
 ['proveedores','Proveedores','Quiénes reciben adjudicaciones'],
 ['mercado','Productos y servicios','Qué se adjudica'],
 ['explorador','Explorador','Buscá llamados y sus fichas']
 ].map(([id,title,description])=><button className="guide-card" key={id} onClick={()=>go(id)}><strong>{title}</strong><span>{description}</span><b aria-hidden="true">→</b></button>)}</div>
 </section>
 <div className="overview-resources" aria-label="Metodología">
  <button type="button" onClick={()=>go('metodologia')}><span><strong>Metodología y fuentes</strong></span><span aria-hidden="true">→</span></button>
 </div>
 </>}
 {error&&tab!=='explorador'&&tab!=='metodologia'&&tab!=='mercado'&&<section className="panel query-failure" role="alert"><strong>No pudimos cargar los indicadores.</strong><p>{error} Esto no significa que no haya datos.</p><button onClick={()=>{setFailure(null);setRetry(r=>r+1)}}>Reintentar</button>{clearFilters&&<button className="text-button" onClick={clearFilters}>Restablecer filtros</button>}</section>}
 {!data&&!error&&tab!=='explorador'&&tab!=='metodologia'&&tab!=='mercado'&&<p role="status">Cargando indicadores…</p>}
 {tab==='mercado'&&<Market key={cacheKey} year={year} filters={filters} onReset={clearFilters}/>}
 {tab==='modalidades'&&<><SectionIntro title="Modalidades de contratación" year={year} description="Distribución de llamados por modalidad y rubro."/>
 {data&&(data.summary.llamados==null&&!data.modalities.length&&!data.categoryModalities?.length?<p role="status">Distribución de llamados no disponible para esta selección.</p>:isZeroCount(data.summary.llamados)?<section className="panel"><EmptyState message="No hay llamados registrados con este período y combinación de filtros." onReset={clearFilters}/></section>:<Modalities key={cacheKey} year={year} filters={filters} data={data}/>)}</>}
 {tab==='organismos'&&<Organizations key={target?.kind==='organismos'?target.entity.id:'list'} year={year} filters={filters} data={data} onReset={clearFilters} failed={!!error} initial={target?.kind==='organismos'?target.entity:undefined} onEntity={openEntity} onReturn={explorerVisited?()=>go('explorador'):undefined}/>}
 {tab==='proveedores'&&<Providers key={target?.kind==='proveedores'?target.entity.id:'list'} year={year} filters={filters} data={data} onReset={clearFilters} failed={!!error} initial={target?.kind==='proveedores'?target.entity:undefined} onEntity={openEntity} onReturn={explorerVisited?()=>go('explorador'):undefined}/>}
 {(tab==='explorador'||explorerVisited)&&<div className="explorer-root" hidden={tab!=='explorador'}><Explorer key={cacheKey} year={year} periods={periods} filters={filters} onEntity={openEntity} onReset={clearFilters}/></div>}
 </>}
 {tab==='metodologia'&&<About periods={periods}/>}
 <footer><div><p>Compras Públicas · Iniciativa independiente · Datos abiertos ARCE / OCDS</p><p className="footer-credit">Desarrollado por <button className="text-button" onClick={()=>{window.location.hash='contacto'}}>Alessandro Baldo</button></p></div><button className="text-button" onClick={()=>go('metodologia')}>Metodología y fuentes →</button></footer></main></>
}
createRoot(document.getElementById('root')!).render(<App/>);

