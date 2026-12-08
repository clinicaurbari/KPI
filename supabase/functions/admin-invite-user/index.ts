import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';

type Acceso = { area_id: string; consultar: boolean; registrar: boolean };
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
});

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Método no permitido.' }, 405);

  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !anonKey || !serviceKey) return json({ error: 'El servicio de invitaciones no está configurado.' }, 500);
  const callerClient = createClient(url, anonKey, { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } }, auth: { persistSession: false, autoRefreshToken: false } });
  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

  try {
    const { data: { user: caller }, error: authError } = await callerClient.auth.getUser();
    if (authError || !caller) return json({ error: 'Sesión no válida.' }, 401);
    const { data: allowed, error: permissionError } = await callerClient.rpc('tiene_permiso', { p_recurso: 'usuarios', p_accion: 'administrar' });
    if (permissionError) return json({ error: 'No se pudieron verificar los permisos.' }, 500);
    if (allowed !== true) return json({ error: 'No tienes permiso para administrar usuarios.' }, 403);

    let body: Record<string, unknown>;
    try {
      const parsed: unknown = await req.json();
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error();
      body = parsed as Record<string, unknown>;
    } catch { return json({ error: 'El contenido de la solicitud no es válido.' }, 400); }
    const nombre = typeof body.nombre === 'string' ? body.nombre.trim() : '';
    const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
    const perfilId = typeof body.perfilId === 'string' ? body.perfilId : '';
    if (!nombre || nombre.length > 200 || !email || email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: 'Nombre y correo válido son obligatorios.' }, 400);
    if (!uuid.test(perfilId) || !Array.isArray(body.accesos)) return json({ error: 'Selecciona un perfil y proporciona los accesos por área.' }, 400);
    const accesos: Acceso[] = [];
    const seen = new Set<string>();
    for (const item of body.accesos) {
      if (!item || typeof item !== 'object' || Array.isArray(item)) return json({ error: 'Los accesos por área no son válidos.' }, 400);
      const row = item as Record<string, unknown>;
      if (typeof row.area_id !== 'string' || !uuid.test(row.area_id) || typeof row.consultar !== 'boolean' || typeof row.registrar !== 'boolean' || (row.registrar && !row.consultar) || seen.has(row.area_id.toLowerCase())) return json({ error: 'Los accesos deben ser únicos y el registro requiere consulta.' }, 400);
      seen.add(row.area_id.toLowerCase());
      accesos.push({ area_id: row.area_id, consultar: row.consultar, registrar: row.registrar });
    }
    if (accesos.length > 1000) return json({ error: 'Demasiadas áreas seleccionadas.' }, 400);

    const [{ data: perfil, error: perfilError }, { data: existente, error: existenciaError }] = await Promise.all([
      admin.from('perfiles_acceso').select('id').eq('id', perfilId).eq('activo', true).maybeSingle(),
      admin.from('usuarios').select('id').eq('email', email).maybeSingle(),
    ]);
    if (perfilError || existenciaError) return json({ error: 'No se pudo comprobar el perfil o el correo.' }, 500);
    if (!perfil) return json({ error: 'El perfil seleccionado no existe o está inactivo.' }, 400);
    if (existente) return json({ error: 'Ya existe un usuario con ese correo; utiliza la administración de usuarios.' }, 409);
    if (accesos.length) {
      const { data: areas, error: areaError } = await admin.from('areas').select('id').in('id', accesos.map(a => a.area_id)).eq('activa', true);
      if (areaError) return json({ error: 'No se pudieron comprobar las áreas.' }, 500);
      if ((areas?.length ?? 0) !== accesos.length) return json({ error: 'Una o más áreas no existen o están inactivas.' }, 400);
    }

    const redirectTo = Deno.env.get('INVITE_REDIRECT_URL');
    if (!redirectTo) return json({ error: 'El servicio de invitaciones no tiene configurada la dirección de activación.' }, 500);
    const { data: invited, error: inviteError } = await admin.auth.admin.inviteUserByEmail(email, {
      data: { nombre }, redirectTo,
    });
    if (inviteError || !invited.user) return json({ error: inviteError?.message ?? 'No se pudo enviar la invitación.' }, 400);

    // Se aplica en una sola transacción con el JWT del actor, no con service_role.
    // Si falla no se borra la identidad: la invitación ya pudo llegar por correo.
    // El trigger crea la cuenta inactiva hasta completar la configuración.
    try {
      const { error: configError } = await callerClient.rpc('configurar_usuario_invitado', {
        p_usuario: invited.user.id, p_perfil: perfilId, p_accesos: accesos,
      });
      if (configError) throw configError;
    } catch {
      return json({ ok: false, userId: invited.user.id, invitacionEnviada: true, error: 'La invitación fue enviada, pero no se pudieron configurar el perfil y las áreas. Revisa el usuario en Administración antes de darle acceso.' });
    }
    return json({ ok: true, userId: invited.user.id, message: 'Invitación enviada por correo.' });
  } catch {
    return json({ error: 'No se pudo completar la invitación.' }, 500);
  }
});
