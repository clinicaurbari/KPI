import { corsHeaders } from '../_shared/cors.ts';

// El endpoint se conserva para responder de forma segura a clientes antiguos.
Deno.serve(req => {
 if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
 return new Response(JSON.stringify({ error: 'Las invitaciones por correo están deshabilitadas.' }), {
  status: 410, headers: { ...corsHeaders, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
 });
});
