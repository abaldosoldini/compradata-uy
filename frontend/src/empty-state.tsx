export const isZeroCount=(value:unknown)=>value===0||value==='0';

export function hasMonthlyActivity(rows:ReadonlyArray<{llamados?:unknown,adjudicaciones?:unknown}>){
 return rows.some(row=>Number(row.llamados)>0||Number(row.adjudicaciones)>0);
}

export function EmptyState({message,onReset,onClearSearch}:{message:string,onReset?:()=>void,onClearSearch?:()=>void}){
 return <div className="empty-state" role="status">
  <svg width="36" height="36" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.5 15.5 4.5 4.5M8 10.5h5" strokeLinecap="round"/></svg>
  <h3>Sin resultados</h3><p>{message}</p>
  {(onReset||onClearSearch)&&<div className="empty-actions">{onClearSearch&&<button type="button" onClick={onClearSearch}>Limpiar búsqueda</button>}{onReset&&<button type="button" onClick={onReset}>Restablecer filtros</button>}</div>}
 </div>
}
