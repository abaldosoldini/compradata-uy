export type NavItem = {id:string; name:string};
export const consultations:readonly NavItem[] = [
 {id:'modalidades',name:'Modalidades'},
 {id:'organismos',name:'Organismos'},
 {id:'proveedores',name:'Proveedores'},
 {id:'mercado',name:'Productos y servicios'},
 {id:'explorador',name:'Explorador'},
];
export const primaryNav:readonly NavItem[] = [
 {id:'inicio',name:'Observatorio'},
 {id:'modalidades',name:'Consultas'},
 {id:'herramientas',name:'Herramientas'},
 {id:'metodologia',name:'Acerca del proyecto'},
];
export function isConsultation(id:string){return consultations.some(i=>i.id===id)}
export function primaryTab(id:string){return isConsultation(id)?'modalidades':id}
export function pathFor(id:string){return id==='mercado'?'productos-servicios':id==='modalidades'?'consultas':id==='metodologia'?'acerca-del-proyecto':id}
export function resolveTab(hash:string){
 const aliases:Record<string,string>={articulos:'mercado','productos-servicios':'mercado',contrataciones:'explorador',consultas:'modalidades',fuentes:'metodologia',contacto:'metodologia','acerca-del-proyecto':'metodologia',estacionalidad:'herramientas',observatorio:'inicio'};
 const id=aliases[hash]??hash;
 return primaryNav.some(i=>i.id===id)||isConsultation(id)?id:'inicio';
}
