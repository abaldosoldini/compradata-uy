import {useEffect,useState} from 'react';
import {active,args,type Filters} from './filters';
import {rpc} from './services/api';
import {fmt,fmtDate} from './comparison';

type Article={codigo:string,articulo:string,adjudicaciones:number};
type Modality={modalidad:string,adjudicaciones:number};
type Result={articulos:Article[],total_articulos:number,modalidades:Modality[],adjudicaciones:number,con_catalogo:number,ultima_fecha:string|null,ultima_fecha_resultados:string|null,total_anual:number,sin_modalidad:number};
const PAGE=20;

export function AwardedProducts({year,filters}:{year:number,filters:Filters}){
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
  let ignore=false;setError('');
  rpc<Result>(active(filters)?'obtener_articulos_filtrados':'obtener_articulos_adjudicados',{p_anio:year,...(active(filters)?args(filters):{p_modalidad:null}),p_texto:query||null,p_limite:PAGE,p_offset:page*PAGE})
   .then(data=>{if(!ignore){setResult(data);setLoadedKey(key)}})
   .catch(()=>{if(!ignore)setError('No se pudieron cargar los artículos adjudicados.')});
  return()=>{ignore=true};
 },[year,filters,query,page,revision,key]);
 function search(value:string){setQuery(value.trim());setPage(0)}
 const noModality=result?.sin_modalidad??0;
 return <section className="panel article-panel" aria-label="Productos y servicios adjudicados">
   <div className="article-heading"><h2>Ranking de artículos adjudicados</h2>
   <p className="muted">Ordenados por cantidad de adjudicaciones activas en el período y la selección. Una adjudicación no confirma la entrega del bien o servicio.</p></div>
   <div className="article-filters">
    <form className="article-search" onSubmit={e=>{e.preventDefault();search(draft)}}>
      <label>Producto o servicio<input aria-label="Buscar artículo por nombre o código" placeholder="Ej. papel, guantes, limpieza…" value={draft} maxLength={200} onChange={e=>setDraft(e.target.value)}/></label>
      <button type="submit">Buscar</button>
      {query&&<button type="button" className="text-button" onClick={()=>{setDraft('');search('')}}>Limpiar</button>}
    </form>
   </div>
   {ready&&noModality>0&&<p className="muted article-coverage">{fmt(noModality)} de {fmt(result.total_anual)} adjudicaciones de la selección no tienen modalidad vinculada.</p>}
   {error&&<p role="alert">{error} <button onClick={()=>setRevision(r=>r+1)}>Reintentar</button></p>}
   {!ready&&!error&&<p role="status">Cargando artículos adjudicados…</p>}
   {ready&&<>
    <div className="article-results-head">
      <div><strong>{fmt(result.total_articulos)} artículos distintos</strong><p className="muted">Última adjudicación en los resultados: {fmtDate(result.ultima_fecha_resultados)}</p></div>
      <span className="muted">{fmt(result.con_catalogo)} de {fmt(result.adjudicaciones)} adjudicaciones {active(filters)?'de la selección':'del año'} con artículo de catálogo</span>
    </div>
    {result.articulos.length>0?<div className="article-table-wrap"><table className="article-table"><thead><tr><th>Artículo / servicio</th><th>Adjudicaciones activas</th></tr></thead><tbody>
     {result.articulos.map((r,i)=><tr key={r.codigo}><td><div className="article-name"><span className="article-rank">{page*PAGE+i+1}</span><div>{r.articulo}<small>Código ARCE: {r.codigo}</small></div></div></td><td>{fmt(r.adjudicaciones)}</td></tr>)}
    </tbody></table></div>:<p role="status">No se encontraron artículos con estos filtros y búsqueda.</p>}
    {result.total_articulos>PAGE&&<div className="article-pagination"><span>Mostrando {fmt(page*PAGE+1)}–{fmt(Math.min((page+1)*PAGE,result.total_articulos))} de {fmt(result.total_articulos)}</span><div><button disabled={page===0} onClick={()=>setPage(p=>p-1)}>Anterior</button><button disabled={(page+1)*PAGE>=result.total_articulos} onClick={()=>setPage(p=>p+1)}>Siguiente</button></div></div>}
    <p className="muted">Cada decisión cuenta una vez por artículo; puede incluir varios artículos. No son cantidades físicas ni montos pagados.</p>
   </>}
 </section>
}
