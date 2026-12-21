import {useEffect,useState} from 'react';
import {active,args,type Filters} from './filters';
import {rpc} from './services/api';
import {fmt,fmtDate} from './comparison';
import {EmptyState} from './empty-state';

type Article={codigo:string,articulo:string,adjudicaciones:number};
type Result={articulos:Article[],total_articulos:number,adjudicaciones:number,con_catalogo:number,ultima_fecha:string|null,ultima_fecha_resultados:string|null,total_anual:number,sin_modalidad:number};
const PAGE=20;

export function AwardedProducts({year,filters,onReset}:{year:number,filters:Filters,onReset?:()=>void}){
 const [draft,setDraft]=useState('');
 const [query,setQuery]=useState('');
 const [page,setPage]=useState(0);
 const [result,setResult]=useState<Result|null>(null);
 const [loadedKey,setLoadedKey]=useState('');
 const [error,setError]=useState('');
 const [revision,setRevision]=useState(0);
 const key=JSON.stringify([year,filters,query,page,revision]);
 const ready=result!==null&&loadedKey===key&&!error;
 useEffect(()=>{
  let ignore=false;setError('');const controller=new AbortController();const timer=window.setTimeout(()=>{
  rpc<Result>(active(filters)?'obtener_articulos_filtrados':'obtener_articulos_adjudicados',{p_anio:year,...(active(filters)?args(filters):{p_modalidad:null}),p_texto:query||null,p_limite:PAGE,p_offset:page*PAGE},controller.signal)
   .then(data=>{if(!ignore){setResult(data);setLoadedKey(key)}})
   .catch(()=>{if(!ignore)setError('No se pudieron cargar los productos y servicios adjudicados.')});
  },180);return()=>{ignore=true;window.clearTimeout(timer);controller.abort()};
 },[year,filters,query,page,revision,key]);
 function search(value:string){setQuery(value.trim());setPage(0)}
 const coverage=ready&&result.adjudicaciones>0?result.con_catalogo/result.adjudicaciones*100:null;
 const maxCount=ready?Math.max(1,...result.articulos.map(r=>r.adjudicaciones)):1;
 return <>
   {ready&&<div className="product-kpis" aria-label="Resumen de productos y servicios">
    <section className="panel"><small>{query?'Coincidencias de búsqueda':'Productos y servicios distintos'}</small><strong>{fmt(result.total_articulos)}</strong><span>{query?'Nombre o código de catálogo':'Registrados en el catálogo ARCE'}</span></section>
    <section className="panel"><small>Adjudicaciones con catálogo</small><strong>{fmt(result.con_catalogo)}</strong><span>De {fmt(result.adjudicaciones)} adjudicaciones activas de la selección</span></section>
    <section className="panel"><small>Cobertura del catálogo</small><strong>{coverage===null?'—':(coverage<100&&coverage>=99.995?'<100':coverage.toLocaleString('es-UY',{maximumFractionDigits:2}))+' %'}</strong><div className="product-coverage-track" aria-hidden="true"><i style={{width:(coverage??0)+'%'}}/></div><span>Adjudicaciones con productos o servicios identificados</span></section>
   </div>}
   <section className="panel article-panel" aria-label="Productos y servicios adjudicados">
   <div className="article-heading"><h2>Ranking de productos y servicios</h2>
   <p className="muted">Ordenados por número de adjudicaciones activas, no por unidades vendidas ni por monto.</p></div>
   <div className="article-filters">
    <form className="article-search" onSubmit={e=>{e.preventDefault();search(draft)}}>
      <label>Producto o servicio<input aria-label="Buscar producto o servicio por nombre o código" placeholder="Ej. papel, guantes, limpieza…" value={draft} maxLength={200} onChange={e=>setDraft(e.target.value)}/></label>
      <button type="submit">Buscar</button>
      {query&&<button type="button" className="text-button" onClick={()=>{setDraft('');search('')}}>Limpiar</button>}
    </form>
   </div>
   {error&&<p role="alert">{error} <button onClick={()=>setRevision(r=>r+1)}>Reintentar</button></p>}
   {!ready&&!error&&<p role="status">Cargando productos y servicios…</p>}
   {ready&&<>
    <div className="article-results-head">
      <div><strong>{query?'Resultados para “'+query+'”':'Productos y servicios adjudicados'}</strong><p className="muted">Última adjudicación en los resultados: {fmtDate(result.ultima_fecha_resultados)}</p></div>
      <span className="muted">{fmt(result.total_articulos)} resultados</span>
    </div>
    {result.articulos.length>0?<><p className="muted product-bar-note">Barras relativas al mayor número de adjudicaciones de esta página.</p><div className="article-table-wrap"><table className="article-table product-table"><thead><tr><th>Producto o servicio</th><th>Adjudicaciones activas</th></tr></thead><tbody>
     {result.articulos.map((r,i)=><tr key={r.codigo}><td><div className="article-name"><span className="article-rank">{page*PAGE+i+1}</span><div>{r.articulo}<small>Código ARCE: {r.codigo}</small></div></div></td><td><div className="product-volume"><strong>{fmt(r.adjudicaciones)}</strong><span className="product-volume-track" aria-hidden="true"><i style={{width:r.adjudicaciones/maxCount*100+'%'}}/></span></div></td></tr>)}
    </tbody></table></div></>:<EmptyState message={result.adjudicaciones===0?"No hay adjudicaciones activas para el período y los filtros seleccionados.":query?"No se encontraron productos ni servicios con ese nombre o código.":"No hay productos ni servicios identificados en el catálogo para esta selección."} onReset={onReset} onClearSearch={query?()=>{setDraft('');search('')}:undefined}/>}
    {result.total_articulos>PAGE&&<div className="article-pagination"><span>Mostrando {fmt(page*PAGE+1)}–{fmt(Math.min((page+1)*PAGE,result.total_articulos))} de {fmt(result.total_articulos)}</span><div><button disabled={page===0} onClick={()=>setPage(p=>p-1)}>Anterior</button><button disabled={(page+1)*PAGE>=result.total_articulos} onClick={()=>setPage(p=>p+1)}>Siguiente</button></div></div>}
    <p className="muted">Cada decisión cuenta una vez por producto o servicio del catálogo; una misma adjudicación puede incluir varios. No confirma la entrega del bien o servicio.</p>
   </>}
 </section></>
}
