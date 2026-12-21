import {useEffect,useState} from 'react';
import {rpc} from './services/api';
export type Filters={family:string,buyer:string,modality:string};
export const EMPTY_FILTERS:Filters={family:'',buyer:'',modality:''};
export const active=(f:Filters)=>Boolean(f.family||f.buyer||f.modality);
export const args=(f:Filters)=>({p_familia:f.family?Number(f.family):null,p_organismo:f.buyer||null,p_modalidad:f.modality||null});
type Options={categorias:{familia_codigo:number,familia:string}[],organismos:{organismo_id:string,organismo:string|null}[],modalidades:{modalidad_detalle:string}[]};
export function readFilters():Filters{try{const f=JSON.parse(localStorage.getItem('compradata-filters')||'null');return f&&typeof f.family==='string'&&typeof f.buyer==='string'&&typeof f.modality==='string'&&(!f.family||/^\d+$/.test(f.family))?f:EMPTY_FILTERS}catch{return EMPTY_FILTERS}}
export function FilterBar({value,onChange}:{value:Filters,onChange:(f:Filters)=>void}){
 const [options,setOptions]=useState<Options|null>(null),[error,setError]=useState(false),[retry,setRetry]=useState(0);
 useEffect(()=>{let ignore=false;setError(false);rpc<Options>('obtener_opciones_globales').then(o=>{if(!ignore)setOptions(o)}).catch(()=>{if(!ignore)setError(true)});return()=>{ignore=true}},[retry]);
 const select=(key:keyof Filters,label:string,items:{value:string,label:string}[])=>{const unique=[...new Map(items.map(i=>[i.value,i])).values()];return <label>{label}<select value={value[key]} disabled={!options} onChange={e=>onChange({...value,[key]:e.target.value})}><option value="">Todos</option>{value[key]&&!unique.some(i=>i.value===value[key])&&<option value={value[key]}>{value[key]}</option>}{unique.map(i=><option key={i.value} value={i.value}>{i.label}</option>)}</select></label>};
 return <section className="global-filters" aria-label="Filtros globales">
 <div className="global-filter-title"><strong>Filtros globales</strong><button type="button" className="text-button" disabled={!active(value)} onClick={()=>onChange(EMPTY_FILTERS)}>Restablecer</button></div>
 <div className="global-filter-fields">
 {select('family','Rubro',options?.categorias.map(c=>({value:String(c.familia_codigo),label:c.familia}))??[])}
 {select('buyer','Organismo',options?.organismos.map(c=>({value:c.organismo_id,label:c.organismo||c.organismo_id}))??[])}
 {select('modality','Modalidad',options?.modalidades.map(c=>({value:c.modalidad_detalle,label:c.modalidad_detalle}))??[])}
 </div>
 {error?<p role="alert">No se pudieron cargar los filtros. <button onClick={()=>setRetry(n=>n+1)}>Reintentar</button></p>:!options?<p role="status">Cargando filtros…</p>:active(value)&&<p className="muted">Rubro según artículos solicitados o adjudicados, según el indicador.</p>}
 </section>
}
