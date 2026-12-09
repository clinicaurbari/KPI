import { createBrowserClient } from '@supabase/ssr';
import type { SupabaseClient } from '@supabase/supabase-js';
import { clienteIndependiente } from './independiente/cliente';
export function supabaseBrowser(): SupabaseClient {
  if (process.env.NEXT_PUBLIC_COMITE_BACKEND === 'independiente') return clienteIndependiente() as unknown as SupabaseClient;
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) throw new Error('Configura Supabase o el backend independiente.');
  return createBrowserClient(url, key);
}
