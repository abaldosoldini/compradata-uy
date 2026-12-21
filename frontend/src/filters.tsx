import {useEffect,useRef,useState} from 'react';
import {rpc} from './services/api';
export type Filters={family:string,buyer:string,modality:string};
export const EMPTY_FILTERS:Filters={family:'',buyer:'',modality:''};
export const active=(f:Filters)=>Boolean(f.family||f.buyer||f.modality);
export const args=(f:Filters)=>({p_familia:f.family?Number(f.family):null,p_organismo:f.buyer||null,p_modalidad:f.modality||null});
type Options={categorias:{familia_codigo:number,familia:string}[],organismos:{organismo_id:string,organismo:string|null}[],modalidades:{modalidad_detalle:string}[]};
export function readFilters():Filters{try{const f=JSON.parse(localStorage.getItem('compradata-filters')||'null');return f&&typeof f.family==='string'&&typeof f.buyer==='string'&&typeof f.modality==='string'&&(!f.family||/^\d+$/.test(f.family))?f:EMPTY_FILTERS}catch{return EMPTY_FILTERS}}
function displayName(name:string){return name.length>3&&name===name.toLocaleUpperCase('es-UY')?name.charAt(0)+name.slice(1).toLocaleLowerCase('es-UY'):name}
export function FilterBar({value,onChange}:{value:Filters,onChange:(f:Filters)=>void}){
 const [options,setOptions]=useState<Options|null>(null),[error,setError]=useState(false),[retry,setRetry]=useState(0),[open,setOpen]=useState(false);
 const root=useRef<HTMLElement>(null),trigger=useRef<HTMLButtonElement>(null);
 useEffect(()=>{let ignore=false;setError(false);rpc<Options>('obtener_opciones_globales').then(o=>{if(!ignore)setOptions(o)}).catch(()=>{if(!ignore)setError(true)});return()=>{ignore=true}},[retry]);
 useEffect(()=>{if(!open)return;const outside=(event:PointerEvent)=>{if(event.target instanceof Node&&!root.current?.contains(event.target))setOpen(false)};const escape=(event:KeyboardEvent)=>{if(event.key==='Escape'){setOpen(false);trigger.current?.focus()}};document.addEventListener('pointerdown',outside);document.addEventListener('keydown',escape);return()=>{document.removeEventListener('pointerdown',outside);document.removeEventListener('keydown',escape)}},[open]);
 const fields:{key:keyof Filters,label:string,items:{value:string,label:string}[]}[]=[
  {key:'family',label:'Rubro',items:options?.categorias.map(c=>({value:String(c.familia_codigo),label:displayName(c.familia)}))??[]},
  {key:'buyer',label:'Organismo',items:options?.organismos.map(c=>({value:c.organismo_id,label:c.organismo||c.organismo_id}))??[]},
  {key:'modality',label:'Modalidad',items:options?.modalidades.map(c=>({value:c.modalidad_detalle,label:c.modalidad_detalle}))??[]}
 ];
 const selected=fields.filter(f=>value[f.key]).map(f=>({...f,name:f.items.find(i=>i.value===value[f.key])?.label||value[f.key]}));
 const select=(field:typeof fields[number])=>{const {key,label,items}=field;const unique=[...new Map(items.map(i=>[i.value,i])).values()];return <label key={key}>{label}<select value={value[key]} disabled={!options} onChange={e=>onChange({...value,[key]:e.target.value})}><option value="">Todos</option>{value[key]&&!unique.some(i=>i.value===value[key])&&<option value={value[key]}>{value[key]}</option>}{unique.map(i=><option key={i.value} value={i.value}>{i.label}</option>)}</select></label>};
 const close=()=>{setOpen(false);trigger.current?.focus()};
 return <section className="scope-filter" aria-label="Filtros globales" ref={root}>
  <div className="scope-chips" aria-label="Filtros activos">{selected.map(f=><span className="scope-chip" key={f.key} title={f.label+': '+f.name}><span>{f.name}</span><button type="button" aria-label={'Quitar filtro '+f.label} onClick={()=>onChange({...value,[f.key]:''})}>×</button></span>)}</div>
  <button ref={trigger} type="button" className={'scope-filter-toggle'+(active(value)?' has-filters':'')} aria-expanded={open} aria-controls="scope-filter-panel" onClick={()=>setOpen(v=>!v)}>
   <svg width="16" height="16" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><path d="M4 7h16M4 17h16"/><circle cx="9" cy="7" r="2.5" fill="var(--paper)"/><circle cx="15" cy="17" r="2.5" fill="var(--paper)"/></svg>
   <span>Filtros</span>{selected.length>0&&<span className="scope-count">{selected.length}</span>}
  </button>
  {open&&<div id="scope-filter-panel" className="scope-filter-panel" role="region" aria-label="Configurar filtros">
   <div className="scope-panel-head"><h2>Personalizá los datos</h2><button type="button" className="scope-close" aria-label="Cerrar filtros" onClick={close}>×</button></div>
   <div className="scope-fields">{fields.map(select)}</div>
   {error?<p role="alert">No se pudieron cargar los filtros. <button onClick={()=>setRetry(n=>n+1)}>Reintentar</button></p>:!options?<p role="status">Cargando filtros…</p>:<p className="muted">El rubro se determina por los artículos solicitados o adjudicados, según el indicador.</p>}
   <div className="scope-panel-actions"><button type="button" className="text-button" disabled={!active(value)} onClick={()=>onChange(EMPTY_FILTERS)}>Restablecer</button><button type="button" className="scope-done" onClick={close}>Listo</button></div>
  </div>}
 </section>
}
