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
