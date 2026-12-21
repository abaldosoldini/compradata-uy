export type Row=Record<string,string|number|null>;
export type CategoryModalityRow={familia_codigo:number|null,familia:string|null,modalidad:string,llamados:number,ultima_fecha:string};
export type AnnualData={summary:Row,monthly:Row[],categories:Row[],modalities:Row[],buyers:Row[],suppliers:Row[],categoryModalities?:CategoryModalityRow[]};
export const fmt=(n:unknown)=>n==null?'—':Number(n).toLocaleString('es-UY');
export const fmtDate=(value:unknown)=>typeof value==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(value)?value.split('-').reverse().join('/'):'Sin registros';
export const metrics=[
  ['llamados','Llamados','Procesos con llamado iniciado en el año.'],
  ['adjudicaciones','Adjudicaciones activas','Decisiones de adjudicación registradas en el año.'],
  ['organismos','Organismos compradores','Organismos distintos con llamados.'],
  ['proveedores','Proveedores adjudicatarios','Proveedores distintos con adjudicaciones activas.']
] as const;
