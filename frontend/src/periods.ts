export type Period = {
 anio: number;
 actualizacion_fuente: string | null;
};

export function readPeriods(value: unknown): Period[] {
 if (!Array.isArray(value)) throw new Error('Catálogo de períodos inválido.');
 const periods = new Map<number, Period>();
 for (const period of value) {
  if (!period || !Number.isSafeInteger(period.anio) || period.anio <= 0 || periods.has(period.anio) ||
      (period.actualizacion_fuente !== null && typeof period.actualizacion_fuente !== 'string')) {
   throw new Error('Catálogo de períodos inválido.');
  }
  periods.set(period.anio, {anio: period.anio, actualizacion_fuente: period.actualizacion_fuente});
 }
 return [...periods.values()].sort((a, b) => b.anio - a.anio);
}

export function selectPeriod(periods: Period[], preferredYear: number | null): Period | undefined {
 return periods.find(period => period.anio === preferredYear) ?? periods[0];
}

export type CutoffStatus = 'no_posterior_al_cierre' | 'posterior_al_cierre' | 'sin_corte';

function isCivilDate(value: string): boolean {
 const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
 return match !== null &&
  new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]))).toISOString().slice(0, 10) === value;
}

// Depende solo del corte del propio período, nunca del reloj del sistema.
// El 31/12 cuenta como no posterior al cierre. Ningún estado acredita completitud.
export function classifyCutoff({anio, actualizacion_fuente: corte}: Period): CutoffStatus {
 if (corte === null || !isCivilDate(corte)) return 'sin_corte';
 return Number(corte.slice(0, 4)) > anio ? 'posterior_al_cierre' : 'no_posterior_al_cierre';
}

// Período publicado al que pertenece una fecha civil de evento (YYYY-MM-DD).
export function periodOf(periods: Period[], fecha: string | null | undefined): Period | undefined {
 if (typeof fecha !== 'string' || !isCivilDate(fecha)) return undefined;
 return periods.find(period => period.anio === Number(fecha.slice(0, 4)));
}

// Sin período o sin fecha válida, la actualización se declara no informada.
export function sourceUpdate(period: Period | undefined): string {
 const status = period ? classifyCutoff(period) : 'sin_corte';
 if (!period || period.actualizacion_fuente === null || status === 'sin_corte') {
  return 'Última actualización de la fuente no informada.';
 }
 const corte = period.actualizacion_fuente.split('-').reverse().join('/');
 const detalle = status === 'posterior_al_cierre'
  ? 'posterior al cierre anual; no garantiza datos completos'
  : 'no posterior al cierre anual';
 return `Última actualización informada de la fuente: ${corte} (${detalle}).`;
}

export function cutoffNotice(period: Period): string {
 return `Datos ${period.anio} · ${sourceUpdate(period)}`;
}

// El período de la ficha es el de la fecha de inicio del llamado, no el de sus adjudicaciones.
export function tenderNotice(periods: Period[], fechaInicio: string | null | undefined): string {
 const period = periodOf(periods, fechaInicio);
 const origen = period ? `Período del llamado: ${period.anio}, según su fecha de inicio.` : 'Período del llamado no informado.';
 return `${origen} ${sourceUpdate(period)} La actualización se refiere al período del llamado, no a sus adjudicaciones, que tienen su propia fecha y pueden ser de otros años.`;
}
