import assert from 'node:assert/strict';
import test from 'node:test';
import {active,args,EMPTY_FILTERS,filterFields,removeFilter,selectedFilters} from '../src/filter-model.ts';
import {primaryNav,primaryTab,pathFor,resolveTab} from '../src/navigation.ts';
import {readPeriods,selectPeriod} from '../src/periods.ts';

const options={
 categorias:[{familia_codigo:12,familia:'EQUIPAMIENTO MÉDICO Y DE LABORATORIO'}],
 organismos:[{organismo_id:'123',organismo:'Administración Nacional de Educación Pública - Consejo de Formación en Educación'}],
 modalidades:[{modalidad_detalle:'Compra Directa'}],
};
const selected={family:'12',buyer:'123',modality:'Compra Directa'};

test('full names are resolved per dimension without changing RPC parameters',()=>{
 const fields=filterFields(options);
 assert.deepEqual(selectedFilters(selected,fields),[
  {key:'family',label:'Rubro de productos y servicios',name:'Equipamiento médico y de laboratorio'},
  {key:'buyer',label:'Organismo comprador',name:options.organismos[0].organismo},
  {key:'modality',label:'Modalidad de contratación',name:'Compra Directa'},
 ]);
 assert.deepEqual(args(selected),{p_familia:12,p_organismo:'123',p_modalidad:'Compra Directa'});
});
test('removing one dimension preserves the other two, and reset clears only filters',()=>{
 const next=removeFilter(selected,'buyer');
 assert.deepEqual(next,{family:'12',buyer:'',modality:'Compra Directa'});
 assert.equal(selected.buyer,'123');
 assert.deepEqual(args(next),{p_familia:12,p_organismo:null,p_modalidad:'Compra Directa'});
 assert.equal(active(EMPTY_FILTERS),false);
 assert.deepEqual(args(EMPTY_FILTERS),{p_familia:null,p_organismo:null,p_modalidad:null});
});
test('unresolved values are identified rather than silently dropped',()=>{
 assert.equal(selectedFilters(selected,filterFields(null))[0].name,'Identificador: 12');
 assert.equal(selectedFilters(selected,filterFields(null)).length,3);
});
test('navigation preserves legacy links and exposes four primary sections',()=>{
 assert.deepEqual(primaryNav.map(g=>g.name),['Observatorio','Consultas','Herramientas','Acerca del proyecto']);
 assert.equal(resolveTab('herramientas'),'herramientas');
 assert.equal(resolveTab('articulos'),'mercado');
 assert.equal(resolveTab('productos-servicios'),'mercado');
 assert.equal(resolveTab('contrataciones'),'explorador');
 assert.equal(resolveTab('fuentes'),'metodologia');
 assert.equal(resolveTab('contacto'),'metodologia');
 assert.equal(resolveTab('consultas'),'modalidades');
 assert.equal(primaryTab('organismos'),'modalidades');
 assert.equal(pathFor('mercado'),'productos-servicios');
});
test('2015–2026 remain selectable through dynamic data including future years',()=>{
 const years=Array.from({length:12},(_,i)=>({anio:2015+i,actualizacion_fuente:null}));
 const periods=readPeriods(years);
 assert.equal(selectPeriod(periods,null).anio,2026);
 for(const {anio} of years)assert.equal(selectPeriod(periods,anio).anio,anio);
 assert.equal(selectPeriod(readPeriods([...years,{anio:2027,actualizacion_fuente:null}]),null).anio,2027);
});
