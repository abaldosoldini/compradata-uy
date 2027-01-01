import {useEffect,useRef,useState} from 'react';
import {rpc} from './services/api';
import {active,EMPTY_FILTERS,filterFields,removeFilter,selectedFilters,selectedName,type Filters,type Options} from './filter-model';
export {active,args,EMPTY_FILTERS,type Filters} from './filter-model';

export function readFilters():Filters{try{const f=JSON.parse(localStorage.getItem('compradata-filters')||'null');return f&&typeof f.family==='string'&&typeof f.buyer==='string'&&typeof f.modality==='string'&&(!f.family||/^\d+$/.test(f.family))?f:EMPTY_FILTERS}catch{return EMPTY_FILTERS}}

export function FilterBar({value,onChange}:{value:Filters,onChange:(f:Filters)=>void}){
 const [options,setOptions]=useState<Options|null>(null),[error,setError]=useState(false),[retry,setRetry]=useState(0),[open,setOpen]=useState(false);
 const root=useRef<HTMLElement>(null),trigger=useRef<HTMLButtonElement>(null);
 useEffect(()=>{const controller=new AbortController();setError(false);rpc<Options>('obtener_opciones_globales',{},controller.signal).then(o=>{if(!controller.signal.aborted)setOptions(o)}).catch(()=>{if(!controller.signal.aborted)setError(true)});return()=>controller.abort()},[retry]);
 useEffect(()=>{if(!open)return;const outside=(event:PointerEvent)=>{if(event.target instanceof Node&&!root.current?.contains(event.target))setOpen(false)};const escape=(event:KeyboardEvent)=>{if(event.key==='Escape'){setOpen(false);trigger.current?.focus()}};document.addEventListener('pointerdown',outside);document.addEventListener('keydown',escape);return()=>{document.removeEventListener('pointerdown',outside);document.removeEventListener('keydown',escape)}},[open]);
 const fields=filterFields(options);
 const selected=selectedFilters(value,fields);
 const close=()=>{setOpen(false);trigger.current?.focus()};
 const clear=()=>{onChange(EMPTY_FILTERS);trigger.current?.focus()};
 return <section className="scope-filter" aria-label="Filtros globales" ref={root}>
  <button ref={trigger} type="button" className={'scope-filter-toggle'+(active(value)?' has-filters':'')} aria-expanded={open} aria-controls={open?'scope-filter-panel':undefined} onClick={()=>setOpen(v=>!v)}>
   <svg width="16" height="16" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round"><path d="M4 7h16M4 17h16"/><circle cx="9" cy="7" r="2.5" fill="var(--paper)"/><circle cx="15" cy="17" r="2.5" fill="var(--paper)"/></svg>
   <span>{open?'Ocultar filtros':'Filtros'}</span>{selected.length>0&&<span className="scope-count" aria-label={selected.length+' activos'}>{selected.length}</span>}
  </button>
  <div className="scope-selection">
   <div className="scope-selection-head">
    <span className="scope-status" role="status">{selected.length===0?'Sin filtros adicionales':selected.length===1?'1 filtro activo':selected.length+' filtros activos'}</span>
    {selected.length>0&&<button type="button" className="text-button scope-reset" onClick={clear}>Restablecer filtros</button>}
   </div>
   {selected.length>0&&<ul className="scope-chips" aria-label="Filtros activos">{selected.map(f=><li className="scope-chip" key={f.key}><span><small>{f.label}</small><strong>{f.name}</strong></span><button type="button" aria-label={'Quitar filtro '+f.label+': '+f.name} onClick={()=>{onChange(removeFilter(value,f.key));trigger.current?.focus()}}>×</button></li>)}</ul>}
  </div>
  {open&&<div id="scope-filter-panel" className="scope-filter-panel" role="region" aria-label="Configurar filtros">
   <p className="scope-feedback scope-instructions">Los filtros se combinan y se aplican al instante en las secciones de datos. El período se mantiene al restablecerlos.</p>
   <div className="scope-fields">{fields.map(field=><label key={field.key}>{field.label}<select aria-label={field.label} value={value[field.key]} disabled={!options} onChange={e=>onChange({...value,[field.key]:e.target.value})}><option value="">{field.all}</option>{value[field.key]&&!field.items.some(i=>i.value===value[field.key])&&<option value={value[field.key]}>{selectedName(field,value[field.key])}</option>}{field.items.map(i=><option key={i.value} value={i.value}>{i.label}</option>)}</select></label>)}</div>
   <div className="scope-panel-actions"><button type="button" className="scope-done" onClick={close}>Listo</button></div>
   {error?<p className="scope-feedback" role="alert">No se pudieron cargar las opciones. <button type="button" className="text-button" onClick={()=>setRetry(n=>n+1)}>Reintentar</button></p>:!options?<p className="scope-feedback" role="status">Cargando filtros…</p>:<p className="scope-feedback muted">El rubro se determina por los artículos solicitados o adjudicados, según el indicador.</p>}
  </div>}
 </section>
}
