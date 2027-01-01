import {useEffect,useRef,useState} from 'react';
import {rpc} from './services/api';
import {active,args,type Filters} from './filters';
import {fmt,fmtDate,type AnnualData,type Row} from './comparison';
import type {EntityNavigation} from './explorer';
import {EmptyState,hasMonthlyActivity,isZeroCount} from './empty-state';
import {organizationNote} from './limitations';

type Scope={year:number,filters:Filters};
type Organization={id:string,name:string};
type ProfileData={llamados:number,adjudicaciones:number,proveedores:number,ultimo_llamado:string|null,ultima_adjudicacion:string|null,proveedores_top:{nombre:string,proveedor_id:string,adjudicaciones:number}[],categorias:{nombre:string,familia_codigo:number|null,llamados:number}[],modalidades:{nombre:string,llamados:number}[],mensual:{mes:number,llamados:number,adjudicaciones:number}[]};
const months=['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Set','Oct','Nov','Dic'];
const readable=(s:string)=>s===s.toLocaleUpperCase('es-UY')?s.charAt(0)+s.slice(1).toLocaleLowerCase('es-UY'):s;
function Breakdown({title,rows,total,note,onClick}:{title:string,rows:{id:string,nombre:string,value:number}[],total:number,note?:string,onClick?:(r:{id:string,nombre:string,value:number})=>void}){
 return <section className="panel supplier-breakdown"><h2>{title}</h2><ul>{rows.map(r=><li key={r.id}><div className="supplier-bar-label">{onClick?<button className="entity-inline" onClick={()=>onClick(r)}>{r.nombre} ↗</button>:<span>{r.nombre}</span>}<strong>{fmt(r.value)}</strong></div><div className="supplier-bar-track" aria-hidden="true"><span style={{width:Math.min(100,100*r.value/Math.max(1,total))+'%'}}/></div></li>)}</ul>{!rows.length&&<p className="muted">Sin registros identificados.</p>}{note&&<p className="muted supplier-note">{note}</p>}</section>
}
function OrganizationProfile({organization,year,filters,onBack,onEntity,onReturn,onReset}:Scope&{organization:Organization,onBack:()=>void,onEntity:EntityNavigation,onReturn?:()=>void,onReset?:()=>void}){
 const key=year+JSON.stringify(filters)+organization.id;
 const [result,setResult]=useState<{key:string,data:ProfileData}|null>(null);
 const [error,setError]=useState('');
 const [retry,setRetry]=useState(0);
 const title=useRef<HTMLHeadingElement>(null);
 const note=organizationNote(year,organization.id);
 const conflict=!!filters.buyer&&filters.buyer!==organization.id;
 const data=result?.key===key?result.data:null;
 useEffect(()=>{title.current?.focus()},[organization.id]);
 useEffect(()=>{let ignore=false;setError('');if(!conflict)rpc<ProfileData>('obtener_perfil_organismo',{p_anio:year,p_perfil:organization.id,...args(filters)}).then(d=>{if(!ignore)setResult({key,data:d})}).catch(()=>{if(!ignore)setError('No se pudo cargar el perfil del organismo.')});return()=>{ignore=true}},[key,retry,conflict]);
 const max=Math.max(1,...(data?.mensual.flatMap(m=>[m.llamados,m.adjudicaciones])??[]));
 return <div className="supplier-profile organization-profile">
  <button className="text-button supplier-back" onClick={onBack}>← Volver a organismos</button>{onReturn&&<button className="text-button supplier-back entity-return" onClick={onReturn}>Volver al explorador</button>}
  <div className="hero overview-hero analytical-hero"><h1 ref={title} tabIndex={-1}>{organization.name}</h1><p>Perfil de compras · {year}{active(filters)?' · Según los filtros activos':''}</p></div>
  {note&&!conflict&&<p className="data-note">{note}</p>}
  {conflict?<section className="panel"><EmptyState message="El organismo del perfil no coincide con el filtro global de organismo." onReset={onReset}/></section>:error?<p role="alert">{error} <button onClick={()=>setRetry(n=>n+1)}>Reintentar</button></p>:!data?<p role="status">Cargando perfil del organismo…</p>:<>
   {isZeroCount(data.llamados)&&isZeroCount(data.adjudicaciones)?<section className="panel"><EmptyState message="No hay llamados ni adjudicaciones activas para este organismo en la selección actual." onReset={onReset}/></section>:<>
   <div className="cards supplier-kpis">{[['Llamados iniciados',data.llamados],['Adjudicaciones activas',data.adjudicaciones],['Proveedores adjudicatarios',data.proveedores]].map(([label,value])=><section className="panel" key={label}><small>{label}</small><strong className="metric">{fmt(value)}</strong></section>)}</div>
    {hasMonthlyActivity(data.mensual)&&<section className="panel supplier-trend"><h2>Evolución mensual de la actividad</h2><p className="muted">Último llamado: {fmtDate(data.ultimo_llamado)} · Última adjudicación activa: {fmtDate(data.ultima_adjudicacion)}</p>
     <div className="org-legend"><span><i/>Llamados</span><span><i/>Adjudicaciones activas</span></div>
     <div className="supplier-months org-months" role="list" aria-label="Llamados y adjudicaciones activas por mes">{data.mensual.map(m=><div className="supplier-month" role="listitem" key={m.mes}><div className="org-month-numbers"><strong aria-label={'Llamados: '+fmt(m.llamados)}>{fmt(m.llamados)}</strong><strong aria-label={'Adjudicaciones activas: '+fmt(m.adjudicaciones)}>{fmt(m.adjudicaciones)}</strong></div><div className="supplier-month-track org-month-track" aria-hidden="true"><span style={{height:100*m.llamados/max+'%'}}/><span style={{height:100*m.adjudicaciones/max+'%'}}/></div><small>{months[m.mes-1]}</small></div>)}</div>
    </section>}
    <div className="supplier-detail-grid">
     <Breakdown title="Principales proveedores adjudicatarios" rows={data.proveedores_top.map(r=>({id:r.proveedor_id,nombre:r.nombre,value:r.adjudicaciones}))} total={data.adjudicaciones} onClick={r=>onEntity('proveedores',{id:r.id,name:r.nombre})} note={data.proveedores>10?'10 proveedores con más adjudicaciones activas, de '+fmt(data.proveedores)+' identificados.':undefined}/>
     <div className="supplier-detail-side"><Breakdown title="Rubros de los llamados" rows={data.categorias.map(r=>({id:String(r.familia_codigo),nombre:readable(r.nombre),value:r.llamados}))} total={data.llamados} note="Un llamado puede incluir varios rubros; los recuentos no se suman."/><Breakdown title="Modalidades de los llamados" rows={data.modalidades.map(r=>({id:r.nombre,nombre:r.nombre,value:r.llamados}))} total={data.llamados}/></div>
    </div>
   </>}
   <details className="compare-details supplier-method"><summary>Cómo interpretar los datos</summary><p className="muted">Llamados y adjudicaciones son eventos independientes, no una tasa de éxito ni una medida de gasto. En los archivos analizados, cada adjudicación corresponde a un solo proveedor dentro de una compra, cuando la fuente lo informa.</p></details>
  </>}
 </div>
}
function OrganizationResults({year,filters,data,onSelect,onReset,failed}:Scope&{data:AnnualData|undefined,onReset?:()=>void,failed?:boolean,onSelect:(o:Organization)=>void}){
 const [query,setQuery]=useState(''),[results,setResults]=useState<Row[]|null>(null),[submitted,setSubmitted]=useState(''),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const request=useRef(0);
 useEffect(()=>()=>{request.current++},[]);
 async function search(){const q=query.trim();if(q.length<2)return;const id=++request.current;setBusy(true);setError('');setResults(null);try{const rows=await rpc<Row[]>('buscar_organismos_filtrados',{p_anio:year,p_texto:q,...args(filters)});if(id===request.current){setResults(rows);setSubmitted(q)}}catch{if(id===request.current)setError('No se pudo realizar la búsqueda.')}finally{if(id===request.current)setBusy(false)}}
 const ranked=(results??data?.buyers??[]).filter(r=>r.organismo_id!=null);
 const showRank=results===null&&!filters.buyer;
 return <section className="panel scoped-ranking supplier-ranking">
  {data&&<div className="analysis-summary"><div><small>Organismos con llamados</small><strong>{fmt(data.summary.organismos)}</strong></div><div><small>Llamados</small><strong>{fmt(data.summary.llamados)}</strong></div><span className="muted">Último llamado: {fmtDate(data.summary.ultimo_llamado)}</span></div>}
  <form className="supplier-search" onSubmit={e=>{e.preventDefault();void search()}}><label htmlFor="org-query">Buscar organismo</label><div><input id="org-query" value={query} onChange={e=>setQuery(e.target.value)} maxLength={120} placeholder="Nombre o identificador" /><button type="submit" disabled={busy||query.trim().length<2}>{busy?'Buscando…':'Buscar'}</button>{(results!==null||error||busy)&&<button type="button" className="text-button" onClick={()=>{request.current++;setBusy(false);setResults(null);setError('');setQuery('')}}>Limpiar</button>}</div></form>
  {error&&<p role="alert">{error} <button className="text-button" onClick={()=>void search()}>Reintentar</button></p>}
  <div className="ranking-heading"><h2>{results!==null?'Resultados de búsqueda':filters.buyer?'Organismo seleccionado':'Organismos por cantidad de llamados'}</h2><span className="muted">{results!==null?(ranked.length===25?'Primeros 25 resultados':' '+fmt(ranked.length)+(ranked.length===1?' resultado':' resultados'))+' para «'+submitted+'»':data&&showRank?'Mostrando '+fmt(ranked.length)+' de '+fmt(data.summary.organismos):''}</span></div>
  {!busy&&!error&&ranked.length===0&&(results!==null||!!data)?<EmptyState message={results!==null?"No se encontraron organismos con la búsqueda y los filtros seleccionados.":"No hay organismos con llamados iniciados para el período y los filtros seleccionados."} onReset={onReset} onClearSearch={results!==null?()=>{request.current++;setBusy(false);setResults(null);setError('');setQuery('')}:undefined}/>:<div className="table" tabIndex={0} role="region" aria-label="Organismos compradores"><table className={"ranking supplier-table org-table"+(!showRank?" ranking-single":"")}><thead><tr>{showRank&&<th scope="col">Pos.</th>}<th scope="col">Organismo</th><th scope="col">Llamados</th>{results!==null&&<th scope="col">Adjudicaciones activas</th>}</tr></thead><tbody>
   {!ranked.length&&<tr><td colSpan={showRank||results!==null?3:2}>{busy?'Buscando organismos…':error?'No se pudo completar la búsqueda.':!data&&results===null?(failed?'Ranking no disponible. Reintentá la consulta.':'Cargando ranking…'):'No hay organismos en esta selección del ranking. Probá buscar por nombre.'}</td></tr>}
   {ranked.map((r,i)=><tr key={String(r.organismo_id)}>{showRank&&<td>{i+1}</td>}<td><button className="supplier-name" onClick={()=>onSelect({id:String(r.organismo_id),name:String(r.organismo??r.organismo_id)})}>{r.organismo??r.organismo_id}<span aria-hidden="true">↗</span><span className="supplier-sr"> — Ver perfil de compras</span></button>{results!==null&&<small className="org-id">{r.organismo_id}</small>}</td><td>{fmt(r.llamados)}</td>{results!==null&&<td>{fmt(r.adjudicaciones)}</td>}</tr>)}
  </tbody></table></div>}
 </section>
}
export function Organizations({year,filters,data,initial,onEntity,onReturn,onReset,failed}:Scope&{data:AnnualData|undefined,onReset?:()=>void,failed?:boolean,initial?:Organization,onEntity:EntityNavigation,onReturn?:()=>void}){
 const [organization,setOrganization]=useState<Organization|null>(initial??null);
 const heading=useRef<HTMLHeadingElement>(null);
 function select(o:Organization){setOrganization(o);window.scrollTo({top:0,behavior:'instant'})}
 function back(){setOrganization(null);window.scrollTo({top:0,behavior:'instant'});requestAnimationFrame(()=>heading.current?.focus())}
 return <>{organization&&<OrganizationProfile organization={organization} year={year} filters={filters} onBack={back} onEntity={onEntity} onReturn={onReturn} onReset={onReset}/>}<div className="supplier-list" hidden={!!organization}><div className="hero overview-hero analytical-hero"><h1 ref={heading} tabIndex={-1}>Organismos compradores en {year}</h1><p>Ranking y perfiles de compra.</p></div><OrganizationResults key={year+JSON.stringify(filters)} year={year} filters={filters} data={data} onSelect={select} onReset={onReset} failed={failed}/><details className="compare-details supplier-method"><summary>Cómo interpretar los datos</summary><p className="muted">Ranking por llamados iniciados, no por gasto.</p></details></div></>
}
