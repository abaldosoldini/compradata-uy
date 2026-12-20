import {useEffect,useState} from 'react';
import {rpc} from './services/api';
import {fmt,fmtDate} from './comparison';

type Article={codigo:string,articulo:string,adjudicaciones:number};
type Modality={modalidad:string,adjudicaciones:number};
type Result={articulos:Article[],total_articulos:number,modalidades:Modality[],adjudicaciones:number,con_catalogo:number,ultima_fecha:string|null,ultima_fecha_resultados:string|null,total_anual:number,sin_modalidad:number};
const PAGE=20;

export function AwardedProducts({year}:{year:number}){
 const [modality,setModality]=useState('');
 const [draft,setDraft]=useState('');
 const [query,setQuery]=useState('');
 const [page,setPage]=useState(0);
 const [result,setResult]=useState<Result|null>(null);
 const [loadedKey,setLoadedKey]=useState('');
 const [error,setError]=useState('');
 const [revision,setRevision]=useState(0);
 const key=JSON.stringify([year,modality,query,page,revision]);
 const ready=result!==null&&loadedKey===key&&!error;
 useEffect(()=>{
  let ignore=false;setError('');
  rpc<Result>('obtener_articulos_adjudicados',{p_anio:year,p_modalidad:modality||null,p_texto:query||null,p_limite:PAGE,p_offset:page*PAGE})
   .then(data=>{if(!ignore){setResult(data);setLoadedKey(key)}})
   .catch(()=>{if(!ignore)setError('No se pudieron cargar los artículos adjudicados.')});
  return()=>{ignore=true};
 },[year,modality,query,page,revision,key]);
 function changeModality(value:string){setModality(value);setPage(0)}
 function search(value:string){setQuery(value.trim());setPage(0)}
 const noModality=result?.sin_modalidad??0;
 return <section className="panel article-panel" aria-label="Productos y servicios adjudicados">
   <div className="article-heading"><h2>Productos y servicios adjudicados</h2>
   <p className="muted">Artículos del catálogo oficial, ordenados por cantidad de adjudicaciones activas. Una adjudicación no confirma la entrega del bien o servicio.</p></div>
   <div className="article-filters">
    <label className="article-mode">Modalidad de contratación<select value={modality} disabled={!result} onChange={e=>changeModality(e.target.value)}>
     <option value="">Todas las modalidades</option>
     {result?.modalidades.map(m=><option key={m.modalidad} value={m.modalidad}>{m.modalidad}</option>)}
    </select></label>
    <form className="article-search" onSubmit={e=>{e.preventDefault();search(draft)}}>
      <label>Producto o servicio<input aria-label="Buscar artículo por nombre o código" placeholder="Ej. papel, guantes, limpieza…" value={draft} maxLength={200} onChange={e=>setDraft(e.target.value)}/></label>
      <button type="submit">Buscar</button>
      {query&&<button type="button" className="text-button" onClick={()=>{setDraft('');search('')}}>Limpiar</button>}
    </form>
   </div>
   {result&&noModality>0&&<p className="muted article-coverage">{fmt(noModality)} de {fmt(result.total_anual)} adjudicaciones del año no tienen modalidad vinculada; se incluyen al elegir «Todas» o «Sin modalidad registrada».</p>}
   {error&&<p role="alert">{error} <button onClick={()=>setRevision(r=>r+1)}>Reintentar</button></p>}
   {!ready&&!error&&<p role="status">Cargando artículos adjudicados…</p>}
   {ready&&<>
    <div className="article-results-head">
      <div><strong>{fmt(result.total_articulos)} artículos distintos</strong><p className="muted">Última adjudicación en los resultados: {fmtDate(result.ultima_fecha_resultados)}</p></div>
      <span className="muted">{fmt(result.con_catalogo)} de {fmt(result.adjudicaciones)} adjudicaciones {modality?'de la modalidad seleccionada':'del año'} con artículo de catálogo</span>
    </div>
    {result.articulos.length>0?<div className="article-table-wrap"><table className="article-table"><thead><tr><th>Artículo / servicio</th><th>Adjudicaciones activas</th></tr></thead><tbody>
     {result.articulos.map((r,i)=><tr key={r.codigo}><td><div className="article-name"><span className="article-rank">{page*PAGE+i+1}</span><div>{r.articulo}<small>Código ARCE: {r.codigo}</small></div></div></td><td>{fmt(r.adjudicaciones)}</td></tr>)}
    </tbody></table></div>:<p role="status">No se encontraron artículos para esta búsqueda.</p>}
    {result.total_articulos>PAGE&&<div className="article-pagination"><span>Mostrando {fmt(page*PAGE+1)}–{fmt(Math.min((page+1)*PAGE,result.total_articulos))} de {fmt(result.total_articulos)}</span><div><button disabled={page===0} onClick={()=>setPage(p=>p-1)}>Anterior</button><button disabled={(page+1)*PAGE>=result.total_articulos} onClick={()=>setPage(p=>p+1)}>Siguiente</button></div></div>}
    <p className="muted">Cada decisión cuenta una vez por artículo; puede incluir varios artículos. No son cantidades físicas ni montos pagados.</p>
   </>}
 </section>
}
