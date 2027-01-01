export type Row=Record<string,string|number|null>;
export type CategoryModalityRow={familia_codigo:number|null,familia:string|null,modalidad:string,llamados:number,ultima_fecha:string};
export type AnnualData={summary:Row,monthly:Row[],categories:Row[],modalities:Row[],buyers:Row[],suppliers:Row[],categoryModalities?:CategoryModalityRow[]};
export const fmt=(n:unknown)=>n==null?'—':Number(n).toLocaleString('es-UY');
export const fmtDate=(value:unknown)=>typeof value==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(value)?value.split('-').reverse().join('/'):'Sin registros';
export const metrics=[
  ['llamados','Llamados','Iniciados en el período.'],
  ['adjudicaciones','Adjudicaciones','Por fecha, con estado activo en la fuente.'],
  ['organismos','Organismos compradores','Con llamados iniciados.'],
  ['proveedores','Proveedores registrados','Identificadores distintos, con adjudicaciones incluidas.']
] as const;
