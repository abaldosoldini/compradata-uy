export type Filters = {family:string; buyer:string; modality:string};
export const EMPTY_FILTERS: Filters = {family:'', buyer:'', modality:''};

export const FILTER_DIMENSIONS = [
 {key:'family', label:'Rubro de productos y servicios', all:'Todos los rubros'},
 {key:'buyer', label:'Organismo comprador', all:'Todos los organismos'},
 {key:'modality', label:'Modalidad de contratación', all:'Todas las modalidades'},
] as const;

export type FilterKey = keyof Filters;
type Item = {value:string; label:string};
export type FilterField = typeof FILTER_DIMENSIONS[number] & {items:Item[]};
export type Options = {
 categorias:{familia_codigo:number; familia:string}[];
 organismos:{organismo_id:string; organismo:string|null}[];
 modalidades:{modalidad_detalle:string}[];
};

export const active = (f:Filters) => Boolean(f.family || f.buyer || f.modality);
export const args = (f:Filters) => ({p_familia:f.family?Number(f.family):null,p_organismo:f.buyer||null,p_modalidad:f.modality||null});
export const removeFilter = (f:Filters,key:FilterKey):Filters => ({...f,[key]:''});

function displayName(name:string) {
 return name.length>3 && name===name.toLocaleUpperCase('es-UY')
  ? name.charAt(0)+name.slice(1).toLocaleLowerCase('es-UY') : name;
}
export function filterFields(options:Options|null):FilterField[] {
 const items:Record<FilterKey,Item[]> = {
  family:options?.categorias.map(c=>({value:String(c.familia_codigo),label:displayName(c.familia)}))??[],
  buyer:options?.organismos.map(c=>({value:c.organismo_id,label:c.organismo||c.organismo_id}))??[],
  modality:options?.modalidades.map(c=>({value:c.modalidad_detalle,label:c.modalidad_detalle}))??[],
 };
 return FILTER_DIMENSIONS.map(d=>({...d,items:[...new Map(items[d.key].map(i=>[i.value,i])).values()]}));
}
export function selectedName(field:FilterField,value:string) {
 return field.items.find(i=>i.value===value)?.label ??
  (field.key==='modality'?value:'Identificador: '+value);
}
export function selectedFilters(value:Filters,fields:FilterField[]) {
 return fields.filter(f=>value[f.key]).map(f=>({key:f.key,label:f.label,name:selectedName(f,value[f.key])}));
}
