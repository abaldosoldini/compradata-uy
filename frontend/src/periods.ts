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

export function cutoffNotice(period: Period): string {
 const status = classifyCutoff(period);
 if (period.actualizacion_fuente === null || status === 'sin_corte') {
  return `Datos ${period.anio} · Última actualización de la fuente no informada.`;
 }
 const corte = period.actualizacion_fuente.split('-').reverse().join('/');
 const detalle = status === 'posterior_al_cierre'
  ? 'posterior al cierre anual; no garantiza datos completos'
  : 'no posterior al cierre anual';
 return `Datos ${period.anio} · Última actualización informada de la fuente: ${corte} (${detalle}).`;
}
