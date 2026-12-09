import 'server-only';
import { NextRequest, NextResponse } from 'next/server';
import { AccesoNoAutorizado } from './contexto';

export function backendActivo(): boolean { return process.env.COMITE_BACKEND === 'independiente'; }
export function verificarOrigen(request: NextRequest): boolean {
 const origen = request.headers.get('origin');
 if (!origen || !process.env.COMITE_APP_URL) return false;
 try { return origen === new URL(process.env.COMITE_APP_URL).origin; } catch { return false; }
}
export function responderError(error: unknown): NextResponse {
 if (error instanceof AccesoNoAutorizado) return NextResponse.json({error:'Inicia sesión para continuar.'},{status:401});
 // No exponer SQL, conexión ni datos internos en respuestas HTTP.
 return NextResponse.json({error:'No se pudo completar la operación.'},{status:500});
}
export const uuidValido = (valor:unknown):valor is string => typeof valor==='string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(valor);
export const fechaValida = (valor:unknown):valor is string => typeof valor==='string' && /^\d{4}-\d{2}-\d{2}$/.test(valor);
