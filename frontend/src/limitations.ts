import type {CutoffStatus} from './periods';

// Registro transitorio de limitaciones revisadas a mano. No calcula la cobertura ni modifica indicadores.
// Son datos planos, para poder trasladarlos al catálogo de períodos de la API sin cambiar las vistas.
// Cada entrada se retira cuando se cumple su condición `retiro`.
export const REVISADO = '2027-01-01';

// produccion: comprobado en la base publicada. archivos: observado en los archivos de origen. pendiente: sin confirmar.
export type Evidence = 'produccion' | 'archivos' | 'pendiente';
export type Placement = 'detalle' | 'mensual' | 'proveedores' | 'organismo' | 'proyecto';
export type Limitation = {
 id: string;
 desde: number | null;
 hasta: number | null;
 evidencia: Evidence;
 ubicaciones: Partial<Record<Placement, string>>;
 organismos?: readonly string[];
 retiro: string;
};
export type Headline = {desde: number; hasta: number; texto: string};

// Franja siempre visible. {anio} se reemplaza por el período seleccionado.
export const HEADLINES: readonly Headline[] = [
 {desde: 2015, hasta: 2022, texto: 'Cobertura en revisión: evitá comparar los totales con otros años.'},
 {desde: 2023, hasta: 2023, texto: 'Datos incompletos, sobre todo en octubre: evitá comparar los totales con otros años.'},
 {desde: 2024, hasta: 2026, texto: 'Desde 2024 la fuente incluye menos registros de varios organismos: evitá comparar los totales con otros años.'},
];
const SIN_REVISAR = 'Cobertura sin revisar: evitá comparar los totales con otros años.';

// Organismos cuyos registros con identificador «i» la fuente deja de incluir desde 2024.
const ORGANISMOS = ['98-1', '81-1', '64-1', '51-1', '53-1', '66-1', '61-1', '60-1', '65-1'] as const;

export const LIMITATIONS: readonly Limitation[] = [
 {id: 'comparabilidad-2015-2017', desde: 2015, hasta: 2017, evidencia: 'pendiente',
  ubicaciones: {
   detalle: 'No compares los totales de {anio} con los de otros años: no tenemos una segunda fuente para comprobar si faltan compras.',
   proyecto: 'No tenemos una segunda fuente para comprobar si faltan compras entre 2015 y 2017.',
  },
  retiro: 'Contraste de 2015 a 2017 con una segunda fuente oficial.'},
 {id: 'comparabilidad-2018-2022', desde: 2018, hasta: 2022, evidencia: 'archivos',
  ubicaciones: {
   detalle: 'No compares los totales de {anio} con los de otros años: la fuente no incluye la misma proporción de llamados todos los años.',
   proyecto: 'Entre 2018 y 2022, la fuente no incluye la misma proporción de llamados todos los años.',
  },
  retiro: 'Validación de la cobertura de cada año.'},
 {id: 'octubre-2023', desde: 2023, hasta: 2023, evidencia: 'archivos',
  ubicaciones: {
   detalle: 'No compares los totales de 2023 con los de otros años: al archivo de origen le faltan casi todos los registros actualizados entre el 10 y el 31 de octubre. Un valor bajo en ese mes no prueba que haya habido menos compras.',
   mensual: 'Octubre de 2023 está incompleto en la fuente.',
   proyecto: 'Al archivo de 2023 le faltan casi todos los registros actualizados entre el 10 y el 31 de octubre.',
  },
  retiro: 'Recuperación y validación de los registros de octubre de 2023.'},
 {id: 'cambio-2024-antes', desde: 2023, hasta: 2023, evidencia: 'archivos',
  ubicaciones: {detalle: 'Desde 2024 la fuente ya no incluye un tipo de registro que usaban varios organismos.'},
  retiro: 'Recuperación de esos registros o definición de una serie comparable.'},
 {id: 'cambio-2024', desde: 2024, hasta: 2026, evidencia: 'archivos',
  ubicaciones: {
   detalle: 'No compares los totales de {anio} con los de otros años, tampoco entre 2024, 2025 y 2026: una baja no prueba que los organismos hayan comprado menos.',
   proyecto: 'Desde 2024 la fuente ya no incluye un tipo de registro que usaban varios organismos. Una baja no prueba que hayan comprado menos.',
  },
  retiro: 'Recuperación de esos registros o definición de una serie comparable.'},
 {id: 'organismos-2024', desde: 2024, hasta: 2026, evidencia: 'archivos', organismos: ORGANISMOS,
  ubicaciones: {
   detalle: 'Intendencia de Montevideo, Intendencia de Canelones y ANP casi no aparecen. BROU y BSE tienen muchas menos adjudicaciones. OSE, UTE, ANCAP y ANTEL aparecen en distinta medida según el año. No conocemos el motivo.',
   organismo: 'Desde 2024 la fuente ya no incluye un tipo de registro que este organismo usaba. Una cifra baja o nula no prueba que haya comprado menos.',
   proyecto: 'Ese cambio afecta sobre todo a Intendencia de Montevideo, Intendencia de Canelones, ANP, BROU, BSE, OSE, UTE, ANCAP y ANTEL.',
  },
  retiro: 'Recuperación de esos registros o definición de una serie comparable.'},
 {id: 'organismos-2015-2023', desde: 2015, hasta: 2023, evidencia: 'archivos', organismos: ORGANISMOS,
  ubicaciones: {organismo: 'Parte de estos registros son de un tipo que la fuente deja de incluir desde 2024. No compares estos años con los siguientes.'},
  retiro: 'Recuperación de esos registros o definición de una serie comparable.'},
 {id: 'octubre-2026', desde: 2026, hasta: 2026, evidencia: 'archivos',
  ubicaciones: {
   detalle: 'La fuente no tiene registros actualizados entre el 23 y el 29 de octubre de 2026: puede faltar información. Eso no significa que no haya habido compras en esos días.',
   mensual: 'Octubre de 2026 puede estar incompleto en la fuente: un valor bajo no prueba que haya habido menos compras.',
   proyecto: 'El archivo de 2026 no tiene registros actualizados entre el 23 y el 29 de octubre: puede faltar información. Eso no significa que no haya habido compras en esos días.',
  },
  retiro: 'Una actualización de la fuente que incluya esos días, ya validada.'},
 {id: 'proveedores-identificador', desde: 2022, hasta: 2023, evidencia: 'archivos',
  ubicaciones: {
   detalle: 'Algunas empresas figuran con dos identificadores y pueden contarse dos veces como proveedores.',
   proveedores: 'Algunas empresas pueden contarse dos veces.',
   proyecto: 'En 2022 y 2023, algunas empresas figuran con dos identificadores y pueden contarse dos veces.',
  },
  retiro: 'Unificación validada de los identificadores de proveedores.'},
 {id: 'sin-proveedor-2015', desde: 2015, hasta: 2015, evidencia: 'archivos',
  ubicaciones: {
   detalle: 'El 9 % de las adjudicaciones activas de 2015 no informa proveedor.',
   proyecto: 'El 9 % de las adjudicaciones activas de 2015 no informa proveedor.',
  },
  retiro: 'Una fuente que informe esos proveedores.'},
 {id: 'sin-productos', desde: 2015, hasta: 2023, evidencia: 'archivos',
  ubicaciones: {
   detalle: 'Algunos llamados no informan productos y no se cuentan en los rubros.',
   proyecto: 'Entre 2015 y 2023, algunos llamados no informan productos y no se cuentan en los rubros.',
  },
  retiro: 'Una fuente que informe esos productos.'},
 {id: 'totales-conciliados', desde: 2015, hasta: 2026, evidencia: 'produccion',
  ubicaciones: {proyecto: 'Los totales anuales de llamados y adjudicaciones publicados, sin filtros, coinciden con los recalculados desde los archivos de origen de 2015 a 2026. Esto no prueba que los archivos incluyan todas las compras.'},
  retiro: 'Nueva carga de datos: repetir la comprobación.'},
 {id: 'contraste-arce', desde: null, hasta: null, evidencia: 'pendiente',
  ubicaciones: {
   detalle: 'Las cifras muestran lo que informan los archivos, no todas las compras del Estado.',
   proyecto: 'Falta contrastar los datos con ARCE para saber qué compras no están incluidas.',
  },
  retiro: 'Contraste con ARCE documentado por año.'},
 {id: 'totales-por-revisar', desde: null, hasta: null, evidencia: 'pendiente',
  ubicaciones: {proyecto: 'Falta comprobar en la base publicada los totales por mes, organismo, proveedor y rubro, y los resultados con filtros.'},
  retiro: 'Recálculo independiente de esos indicadores.'},
 {id: 'horas', desde: null, hasta: null, evidencia: 'pendiente',
  ubicaciones: {proyecto: 'Falta confirmar la zona horaria de la fuente. Algunos llamados podrían figurar un día antes.'},
  retiro: 'Confirmación de la zona horaria de la fuente.'},
 {id: 'repetidas', desde: null, hasta: null, evidencia: 'pendiente',
  ubicaciones: {proyecto: 'Hay compras con datos iguales e identificadores distintos. Falta determinar si son compras repetidas o independientes.'},
  retiro: 'Revisión de una muestra contra ARCE.'},
];

const covers = ({desde, hasta}: {desde: number | null; hasta: number | null}, year: number) =>
 (desde === null || year >= desde) && (hasta === null || year <= hasta);
const fill = (text: string, year: number) => text.replaceAll('{anio}', String(year));

export function headlineFor(year: number): string {
 return fill(HEADLINES.find(item => covers(item, year))?.texto ?? SIN_REVISAR, year);
}

// Un año sin revisión propia recibe un aviso neutro, nunca las limitaciones de otros períodos.
export function detailsFor(year: number, cutoff: CutoffStatus): string[] {
 const reviewed = HEADLINES.some(item => covers(item, year));
 return [
  ...(reviewed ? [] : [`No compares los totales de ${year} con los de otros años: todavía no revisamos su cobertura.`]),
  ...(cutoff === 'no_posterior_al_cierre' ? [`La última actualización informada de la fuente no es posterior al cierre de ${year}: el año puede estar incompleto.`] : []),
  ...LIMITATIONS.filter(item => covers(item, year)).flatMap(item => item.ubicaciones.detalle ?? []).map(text => fill(text, year)),
 ];
}

export function noteFor(year: number, placement: 'mensual' | 'proveedores'): string | undefined {
 return LIMITATIONS.find(item => covers(item, year) && item.ubicaciones[placement])?.ubicaciones[placement];
}

export function organizationNote(year: number, organizationId: string): string | undefined {
 return LIMITATIONS.find(item => covers(item, year) && item.organismos?.includes(organizationId) && item.ubicaciones.organismo)?.ubicaciones.organismo;
}

export function projectLimitations(evidence: Evidence): string[] {
 return LIMITATIONS.filter(item => item.evidencia === evidence).flatMap(item => item.ubicaciones.proyecto ?? []);
}
