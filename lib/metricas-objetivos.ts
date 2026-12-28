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
