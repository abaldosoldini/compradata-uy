import {useEffect,useState} from 'react';
import {fmt,fmtDate,type CategoryModalityRow as Row} from './comparison';
import {active,args,type Filters} from './filters';
import {rpc} from './services/api';

type Family={key:string,name:string,total:number,modes:Record<string,number>};
const PRINCIPALES=[
 {name:'Compra Directa',color:'#326F93'},
 {name:'Concurso de Precios',color:'#326C62'},
 {name:'Licitación Abreviada',color:'#8D5F29'},
 {name:'Licitación Pública',color:'#6D5B91'},
 {name:'Compra por Excepción',color:'#984F55'}
];
const OTHER='Otras modalidades';
const MISSING='Sin modalidad registrada';
const COLORS=[...PRINCIPALES,{name:OTHER,color:'#65747D'},{name:MISSING,color:'#C7CDD1'}];
const names=new Set(PRINCIPALES.map(m=>m.name));
function groupMode(name:string){return names.has(name)||name===MISSING?name:OTHER}
function percentage(n:number,total:number){return total?n/total*100:0}
function fmtPercent(n:number){return n>0&&n<0.1?'<0,1 %':n.toLocaleString('es-UY',{maximumFractionDigits:1,minimumFractionDigits:0})+' %'}
function sentenceCase(s:string){return s.charAt(0).toUpperCase()+s.slice(1).toLowerCase()}
function families(rows:Row[]){
 const groups=new Map<string,Family>();
 for(const row of rows){
  const key=JSON.stringify([row.familia_codigo,row.familia]);
  if(!groups.has(key))groups.set(key,{key,name:row.familia?sentenceCase(row.familia):'Sin rubro identificado',total:0,modes:{}});
  const r=groups.get(key)!;r.total+=Number(row.llamados);r.modes[row.modalidad]=(r.modes[row.modalidad]??0)+Number(row.llamados);
 }
 return [...groups.values()].sort((a,b)=>b.total-a.total||a.name.localeCompare(b.name,'es'));
}
export function CategoryModalities({year,filters,preloaded}:{year:number,filters:Filters,preloaded?:Row[]}){
 const [rows,setRows]=useState<Row[]|null>(preloaded??null),[error,setError]=useState(false),[retry,setRetry]=useState(0);
 const [expanded,setExpanded]=useState<string|null>(null);
 useEffect(()=>{
  let ignore=false;setError(false);setExpanded(null);if(preloaded){setRows(preloaded);return;}setRows(null);
  (active(filters)?rpc<{categoryModalities:Row[]}>('obtener_indicadores_filtrados',{p_anio:year,...args(filters)}).then(r=>r.categoryModalities):rpc<Row[]>('obtener_modalidades_por_rubro',{p_anio:year})).then(data=>{if(!ignore)setRows(data)}).catch(()=>{if(!ignore)setError(true)});
  return()=>{ignore=true};
 },[year,retry,filters,preloaded]);
 const group=rows?families(rows):[];
 const singleMode=Boolean(filters.modality);
 const maxTotal=Math.max(1,...group.map(f=>f.total));
 const legend=singleMode?[{name:filters.modality,color:COLORS.find(c=>c.name===filters.modality)?.color??'#356b91'}]:COLORS.filter(m=>rows?.some(r=>groupMode(r.modalidad)===m.name&&r.llamados>0));
 const latest=rows?.reduce((date,r)=>r.ultima_fecha>date?r.ultima_fecha:date,'');
 return <section className="panel category-modes" aria-label="Distribución de modalidades por rubro">
  <h2>{singleMode?'Llamados por rubro':'Modalidades de contratación por rubro'}</h2>
  <p className="muted">Último llamado con artículos registrados: {rows?fmtDate(latest):'—'}</p>
  <p className="category-modes-intro">{singleMode?'La longitud de cada barra representa el número de llamados de ese rubro para la modalidad seleccionada.':'Cada barra representa el 100 % de los llamados de su rubro. Seleccioná una barra para ver el detalle por modalidad.'}</p>
  {error?<p role="alert">No se pudo cargar la distribución. <button onClick={()=>setRetry(n=>n+1)}>Reintentar</button></p>:!rows?<p role="status">Cargando distribución por rubro…</p>:!group.length?<p>No hay llamados con artículos registrados en este período.</p>:<>
   <div className="cm-legend" aria-label="Modalidades de contratación">{legend.map(m=><span key={m.name}><i style={{background:m.color}}/>{m.name}</span>)}</div>
   <div className="cm-chart">
    <div className="cm-columns"><span>Rubro</span><span>{singleMode?'Cantidad relativa de llamados':'Distribución por modalidad'}</span><span>Llamados</span></div>
    {group.map(f=>{
     const segments=singleMode?legend.map(m=>({...m,value:f.total})):legend.map(m=>({...m,value:Object.entries(f.modes).reduce((n,[mode,count])=>groupMode(mode)===m.name?n+count:n,0)})).filter(m=>m.value>0);
     const isOpen=expanded===f.key;
     return <div key={f.key} className="cm-row">
      <button type="button" className={'cm-row-button'+(isOpen?' expanded':'')} aria-expanded={isOpen} aria-label={f.name+', '+fmt(f.total)+' llamados. Ver desglose de modalidades'} onClick={()=>setExpanded(isOpen?null:f.key)}>
       <span className="cm-name">{f.name}</span>
       <span className="cm-bar" aria-hidden="true">{segments.map(m=>{
        const pct=percentage(m.value,singleMode?maxTotal:f.total);return <span className="cm-segment" key={m.name} title={m.name+': '+fmt(m.value)+' llamados'+(singleMode?'':' ('+fmtPercent(pct)+')')} style={{width:pct+'%',background:m.color,color:m.name===MISSING?'#17334f':'white'}}>{!singleMode&&pct>=9&&<span>{fmtPercent(pct)}</span>}</span>
       })}</span>
       <span className="cm-total">{fmt(f.total)} <span className="cm-chevron" aria-hidden="true">{isOpen?'⌃':'⌄'}</span></span>
      </button>
      {isOpen&&<div className="cm-detail"><table aria-label={'Modalidades de '+f.name}><thead><tr><th>Modalidad</th><th>Llamados</th>{!singleMode&&<th>Participación</th>}</tr></thead><tbody>{Object.entries(f.modes).sort((a,b)=>b[1]-a[1]).map(([mode,n])=><tr key={mode}><td><i style={{background:COLORS.find(m=>m.name===groupMode(mode))?.color}}/>{mode}</td><td>{fmt(n)}</td>{!singleMode&&<td>{fmtPercent(percentage(n,f.total))}</td>}</tr>)}</tbody></table></div>}
     </div>
    })}
   </div>
   <p className="muted cm-footnote">Un llamado puede pertenecer a más de un rubro. {!singleMode&&'Los porcentajes se calculan dentro de cada rubro, no sobre el total nacional.'}</p>
  </>}
 </section>
}

export function Modalities({year,filters,data}:{year:number,filters:Filters,data:import('./comparison').AnnualData}){
 const [rows,setRows]=useState<import('./comparison').Row[]|null>(active(filters)?data.modalities:null);
 const [error,setError]=useState(false),[retry,setRetry]=useState(0),[showAll,setShowAll]=useState(false);
 useEffect(()=>{
  let ignore=false;setError(false);
  if(active(filters)){setRows(data.modalities);return;}
  setRows(null);
  rpc<import('./comparison').Row[]>('obtener_modalidades',{p_anio:year}).then(r=>{if(!ignore)setRows(r)}).catch(()=>{if(!ignore)setError(true)});
  return()=>{ignore=true};
 },[year,filters,data,retry]);
 const groups=new Map<string,number>();
 for(const r of rows??[]){
  const name=String(r.modalidad_detalle??'').trim()||MISSING;
  groups.set(name,(groups.get(name)??0)+Number(r.llamados));
 }
 const distribution=[...groups].sort((a,b)=>b[1]-a[1]);
 const total=distribution.reduce((n,[,v])=>n+v,0);
 const visible=showAll?distribution:distribution.slice(0,6);
 return <div className="modality-dashboard">
  <section className="panel modality-summary">
   <div className="ranking-heading"><h2>Distribución de llamados por modalidad</h2><span className="muted">Último llamado: {fmtDate(data.summary.ultimo_llamado)}</span></div>
   {error?<p role="alert">No se pudo cargar la distribución. <button onClick={()=>setRetry(n=>n+1)}>Reintentar</button></p>:!rows?<p role="status">Cargando modalidades…</p>:!total?<p>No hay llamados en esta selección.</p>:<>
    <div className="modality-kpis">
     <div><small>Llamados en la distribución</small><strong>{fmt(total)}</strong></div>
     <div><small>Modalidades registradas</small><strong>{fmt(distribution.filter(([name])=>name!==MISSING).length)}</strong></div>
     <div><small>Modalidad más frecuente</small><strong className="modality-leader">{distribution[0][0]}</strong><span>{fmtPercent(percentage(distribution[0][1],total))} de los llamados de la distribución</span></div>
    </div>
    <div className="modality-ranking" aria-label="Llamados y participación por modalidad">
     {visible.map(([name,count])=><div className="modality-line" key={name}>
      <span className="modality-name">{name}</span><span className="modality-track" aria-hidden="true"><i style={{width:percentage(count,total)+'%',background:COLORS.find(c=>c.name===groupMode(name))?.color}}/></span>
      <strong>{fmt(count)}</strong><span className="modality-pct">{fmtPercent(percentage(count,total))}</span>
     </div>)}
    </div>
    {distribution.length>6&&<button className="text-button modality-more" onClick={()=>setShowAll(v=>!v)} aria-expanded={showAll}>{showAll?'Ver principales modalidades':'Ver las '+distribution.length+' modalidades'} {showAll?'⌃':'⌄'}</button>}
    <p className="muted">Participación sobre los {fmt(total)} llamados de la distribución. No representa montos adjudicados.{total!==Number(data.summary.llamados)?' Total de llamados según el resumen: '+fmt(data.summary.llamados)+'.':''}</p>
   </>}
  </section>
  <CategoryModalities year={year} filters={filters} preloaded={data.categoryModalities}/>
 </div>
}
