/** Cálculo de avance para métricas de objetivos. */
export type TipoMetrica = 'manual' | 'monto' | 'porcentaje' | 'tareas';

/** Los valores de monto y porcentaje representan metas que se deben alcanzar o superar. */
export function calcularAvanceNumerico(actual: number, meta: number): number {
 if (!Number.isFinite(actual) || actual < 0 || !Number.isFinite(meta) || meta <= 0) {
  throw new RangeError('El valor actual debe ser no negativo y la meta debe ser mayor que cero.');
 }
 return Math.min(100, Math.round((actual / meta) * 10000) / 100);
}

export function calcularAvanceTareas(completadas: number, total: number): number {
 if (!Number.isSafeInteger(completadas) || !Number.isSafeInteger(total) || completadas < 0 || total < 0 || completadas > total) {
  throw new RangeError('Las cantidades de tareas no son válidas.');
 }
 return total === 0 ? 0 : Math.round((completadas / total) * 10000) / 100;
}

/** Interpreta metas simples en formato boliviano, sin mezclar cantidades distintas. */
export function valorManual(meta: string | null, avance: number): string {
 const partes = meta?.trim().match(/^(?:>=?|≥)?\s*(\d+(?:[.,]\d+)*(?:\s\d{3})*)\s*(%|Bs(?:\s*\/\s*mes)?)$/i);
 if (!partes || !Number.isFinite(avance)) return '—';
 const [, texto, unidad] = partes;
 const numero = texto.replace(/\s/g, '');
 const normalizado = /^\d{1,3}(?:\.\d{3})+(?:,\d+)?$/.test(numero)
  ? numero.replace(/\./g, '').replace(',', '.')
  : /^\d{1,3}(?:,\d{3})+(?:\.\d+)?$/.test(numero)
   ? numero.replace(/,/g, '')
   : numero.replace(',', '.');
 const objetivo = Number(normalizado);
 if (!Number.isFinite(objetivo)) return '—';
 const actual = (objetivo * avance / 100).toLocaleString('es-BO', {maximumFractionDigits: 2});
 return actual + ' ' + unidad;
}
