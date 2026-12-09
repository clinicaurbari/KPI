import { NextRequest, NextResponse } from 'next/server';
import { crearAuthIndependiente } from '@/lib/independiente/auth';
import { validarRolBackend } from '@/lib/independiente/postgres';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

async function atender(request: NextRequest) {
 if (process.env.COMITE_BACKEND !== 'independiente') return new NextResponse(null,{status:404});
 try { await validarRolBackend(); return crearAuthIndependiente().handler(request); } catch { return NextResponse.json({error:'Servicio de autenticación no disponible.'},{status:503}); }
}
export { atender as GET, atender as POST };
