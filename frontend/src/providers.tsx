import {useEffect,useRef,useState} from 'react';
import {rpc} from './services/api';
import {args,active,type Filters} from './filters';
import {fmt,fmtDate,type AnnualData,type Row} from './comparison';
import type {EntityNavigation} from './explorer';
import {EmptyState,hasMonthlyActivity,isZeroCount} from './empty-state';
import {noteFor} from './limitations';

type Scope={year:number,filters:Filters};
type Supplier={id:string,name:string};
type Breakdown={nombre:string,adjudicaciones:number,organismo_id?:string,familia_codigo?:number|null};
type ProfileData={adjudicaciones:number,organismos:number,rubros:number,ultima_fecha:string|null,compradores:Breakdown[],categorias:Breakdown[],modalidades:Breakdown[],mensual:{mes:number,adjudicaciones:number}[]};
const months=['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic'];
const readable=(s:string)=>s===s.toLocaleUpperCase('es-UY')?s.charAt(0)+s.slice(1).toLocaleLowerCase('es-UY'):s;
function BreakdownPanel({title,rows,total,footnote,normalize=false,onClick}:{title:string,rows:Breakdown[],total:number,footnote?:string,normalize?:boolean,onClick?:(r:Breakdown)=>void}){
 return <section className="panel supplier-breakdown"><h2>{title}</h2><ul>{rows.map((r,i)=><li key={r.organismo_id??r.familia_codigo??i}><div className="supplier-bar-label">{onClick&&r.organismo_id?<button className="entity-inline" onClick={()=>onClick(r)}>{r.nombre} ↗</button>:<span>{normalize?readable(r.nombre):r.nombre}</span>}<strong>{fmt(r.adjudicaciones)}</strong></div><div className="supplier-bar-track" aria-hidden="true"><span style={{width:Math.min(100,100*r.adjudicaciones/Math.max(1,total))+'%'}}/></div></li>)}</ul>{!rows.length&&<p className="muted">Sin registros identificados.</p>}{footnote&&<p className="muted supplier-note">{footnote}</p>}</section>
}
function Profile({supplier,year,filters,onBack,onEntity,onReturn,onReset}:{supplier:Supplier,onBack:()=>void,onEntity:EntityNavigation,onReturn?:()=>void,onReset?:()=>void}&Scope){
 const scope=JSON.stringify(filters);
 const [result,setResult]=useState<{key:string,data:ProfileData}|null>(null);
 const [error,setError]=useState('');
 const [retry,setRetry]=useState(0);
 const title=useRef<HTMLHeadingElement>(null);
 const key=year+scope+supplier.id;
 const data=result?.key===key?result.data:null;
 useEffect(()=>{title.current?.focus()},[supplier.id]);
 useEffect(()=>{let ignore=false;setError('');rpc<ProfileData>('obtener_perfil_proveedor',{p_anio:year,p_proveedor:supplier.id,...args(filters)}).then(d=>{if(!ignore)setResult({key,data:d})}).catch(()=>{if(!ignore)setError('No se pudo cargar el perfil comercial.')});return()=>{ignore=true}},[key,retry]);
 const max=Math.max(1,...(data?.mensual.map(m=>m.adjudicaciones)??[]));
 return <div className="supplier-profile">
  <button className="text-button supplier-back" onClick={onBack}>← Volver a proveedores</button>{onReturn&&<button className="text-button supplier-back entity-return" onClick={onReturn}>Volver al explorador</button>}
  <div className="hero overview-hero analytical-hero"><h1 ref={title} tabIndex={-1}>{supplier.name}</h1><p>Perfil comercial · {year}{active(filters)?' · Según los filtros activos':''}</p></div>
  {error?<p role="alert">{error} <button onClick={()=>setRetry(n=>n+1)}>Reintentar</button></p>:!data?<p role="status">Cargando perfil comercial…</p>:<>
  {isZeroCount(data.adjudicaciones)?<section className="panel"><EmptyState message="No encontramos adjudicaciones con este identificador para el año y los filtros elegidos. Algunas empresas tienen más de un identificador: probá buscar por nombre." onReset={onReset}/></section>:<>
  <div className="cards supplier-kpis">{[['Adjudicaciones activas',data.adjudicaciones],['Organismos compradores',data.organismos],['Rubros identificados',data.rubros]].map(([label,value])=><section className="panel" key={label}><small>{label}</small><strong className="metric">{fmt(value)}</strong></section>)}</div>
   {hasMonthlyActivity(data.mensual)&&<section className="panel supplier-trend"><h2>Evolución mensual de adjudicaciones</h2><p className="muted">Última adjudicación activa: {fmtDate(data.ultima_fecha)}</p>
    <div className="supplier-months" role="list" aria-label="Adjudicaciones activas por mes">{data.mensual.map(m=><div role="listitem" className="supplier-month" key={m.mes}><strong>{fmt(m.adjudicaciones)}</strong><div className="supplier-month-track" aria-hidden="true"><span style={{height:100*m.adjudicaciones/max+'%'}}/></div><small>{months[m.mes-1]}</small></div>)}</div>
   </section>}
   <div className="supplier-detail-grid">
    <BreakdownPanel title="Principales organismos compradores" rows={data.compradores} total={data.adjudicaciones} onClick={r=>r.organismo_id&&onEntity('organismos',{id:r.organismo_id,name:r.nombre})} footnote={data.organismos>10?'10 organismos con más adjudicaciones, de '+fmt(data.organismos)+' identificados.':undefined}/>
    <div className="supplier-detail-side"><BreakdownPanel title="Modalidades de contratación" rows={data.modalidades} total={data.adjudicaciones}/><BreakdownPanel title="Rubros de las adjudicaciones" rows={data.categorias} total={data.adjudicaciones} normalize footnote="Una adjudicación puede incluir varios rubros; los recuentos no se suman."/></div>
   </div>
  </>}
  <details className="compare-details supplier-method"><summary>Cómo interpretar los datos</summary><p className="muted">Adjudicaciones activas, no facturación ni contratos en ejecución. En los archivos analizados, cada adjudicación corresponde a un solo proveedor dentro de una compra, cuando la fuente lo informa.</p></details>
  </>}
 </div>
}

function SupplierResults({year,filters,data,onSelect,onReset,failed}:Scope&{data:AnnualData|undefined,onReset?:()=>void,failed?:boolean,onSelect:(s:Supplier)=>void}){
 const [query,setQuery]=useState('');
 const [results,setResults]=useState<Row[]|null>(null);
 const [submitted,setSubmitted]=useState('');
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const request=useRef(0);
 useEffect(()=>()=>{request.current++},[]);
 async function search(){const q=query.trim();if(q.length<2)return;const id=++request.current;setBusy(true);setError('');setResults(null);try{const rows=await rpc<Row[]>('buscar_proveedores_filtrados',{p_anio:year,p_texto:q,...args(filters)});if(id===request.current){setResults(rows);setSubmitted(q)}}catch{if(id===request.current)setError('No se pudo realizar la búsqueda.')}finally{if(id===request.current)setBusy(false)}}
 const ranked=(results??data?.suppliers??[]).filter(r=>r.proveedor_id!=null);
 return <section className="panel scoped-ranking supplier-ranking">
  {data&&<div className="analysis-summary"><div><small>Proveedores distintos</small><strong>{fmt(data.summary.proveedores)}</strong></div><div><small>Adjudicaciones activas</small><strong>{fmt(data.summary.adjudicaciones)}</strong></div><span className="muted">Última adjudicación con proveedor: {fmtDate(data.summary.ultima_adjudicacion_proveedor)}</span></div>}
  {data&&noteFor(year,'proveedores')&&<p className="data-note">{noteFor(year,'proveedores')}</p>}
  <form className="supplier-search" onSubmit={e=>{e.preventDefault();void search()}}><label htmlFor="supplier-query">Buscar proveedor</label><div><input id="supplier-query" value={query} onChange={e=>setQuery(e.target.value)} maxLength={120} placeholder="Nombre o identificador" /><button type="submit" disabled={busy||query.trim().length<2}>{busy?'Buscando…':'Buscar'}</button>{(results!==null||error||busy)&&<button type="button" className="text-button" onClick={()=>{request.current++;setBusy(false);setResults(null);setError('');setQuery('')}}>Limpiar</button>}</div></form>
  {error&&<p role="alert">{error} <button className="text-button" onClick={()=>void search()}>Reintentar</button></p>}
  <div className="ranking-heading"><h2>{results!==null?'Resultados de búsqueda':'Proveedores por adjudicaciones activas'}</h2><span className="muted">{results!==null?(ranked.length===25?'Primeros 25 resultados para «'+submitted+'»':fmt(ranked.length)+' resultados para «'+submitted+'»'):data?'Mostrando '+fmt(ranked.length)+' de '+fmt(data.summary.proveedores):''}</span></div>
  {!busy&&!error&&ranked.length===0&&(results!==null||!!data)?<EmptyState message={results!==null?"No se encontraron proveedores con la búsqueda y los filtros seleccionados.":"No hay proveedores para el período y los filtros seleccionados."} onReset={onReset} onClearSearch={results!==null?()=>{request.current++;setBusy(false);setResults(null);setError('');setQuery('')}:undefined}/>:<div className="table" tabIndex={0} role="region" aria-label="Proveedores adjudicatarios"><table className={"ranking supplier-table"+(results!==null?" ranking-single":"")}><thead><tr>{results===null&&<th scope="col">Pos.</th>}<th scope="col">Proveedor</th><th scope="col">Adjudicaciones activas</th></tr></thead><tbody>
   {!ranked.length&&<tr><td colSpan={results===null?3:2}>{busy?'Buscando proveedores…':error?'No se pudo completar la búsqueda.':!data&&results===null?(failed?'Ranking no disponible. Reintentá la consulta.':'Cargando ranking…'):'No hay proveedores para esta selección.'}</td></tr>}
   {ranked.map((r,i)=><tr key={String(r.proveedor_id)}>{results===null&&<td>{i+1}</td>}<td><button className="supplier-name" onClick={()=>onSelect({id:String(r.proveedor_id),name:String(r.proveedor??r.proveedor_id)})}>{r.proveedor??r.proveedor_id}<span aria-hidden="true">↗</span><span className="supplier-sr"> — Ver perfil comercial</span></button></td><td>{fmt(r.adjudicaciones)}</td></tr>)}
  </tbody></table></div>}
 </section>
}
export function Providers({year,filters,data,initial,onEntity,onReturn,onReset,failed}:Scope&{data:AnnualData|undefined,onReset?:()=>void,failed?:boolean,initial?:Supplier,onEntity:EntityNavigation,onReturn?:()=>void}){
 const [supplier,setSupplier]=useState<Supplier|null>(initial??null);
 const heading=useRef<HTMLHeadingElement>(null);
 function select(s:Supplier){setSupplier(s);window.scrollTo({top:0,behavior:'instant'})}
 function back(){setSupplier(null);window.scrollTo({top:0,behavior:'instant'});requestAnimationFrame(()=>heading.current?.focus())}
 return <>{supplier&&<Profile supplier={supplier} year={year} filters={filters} onBack={back} onEntity={onEntity} onReturn={onReturn} onReset={onReset}/>}<div className="supplier-list" hidden={!!supplier}><div className="hero overview-hero analytical-hero"><h1 ref={heading} tabIndex={-1}>Proveedores adjudicatarios en {year}</h1><p>Ranking y perfiles de adjudicatarios.</p></div><SupplierResults key={year+JSON.stringify(filters)} year={year} filters={filters} data={data} onSelect={select} onReset={onReset} failed={failed}/><details className="compare-details supplier-method"><summary>Cómo interpretar los datos</summary><p className="muted">Ranking por adjudicaciones activas, no por facturación. En los archivos analizados, cada adjudicación corresponde a un solo proveedor dentro de una compra, cuando la fuente lo informa. Una compra con tres proveedores puede sumar tres adjudicaciones.</p></details></div></>
}
