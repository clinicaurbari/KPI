import 'server-only';
import { betterAuth } from 'better-auth';
import { hashPassword, verifyPassword } from 'better-auth/crypto';
import bcrypt from 'bcryptjs';
import { postgresIndependiente } from './postgres';

/** Inicialización diferida: la aplicación publicada sigue usando su backend actual. */
export function crearAuthIndependiente() {
 const secret = process.env.COMITE_AUTH_SECRET;
 const baseURL = process.env.COMITE_APP_URL;
 if (!secret || secret.length < 32 || !baseURL) throw new Error('Falta configurar la autenticación independiente.');
 const url = new URL(baseURL);
 const httpPermitido = url.protocol === 'http:' && process.env.COMITE_PERMITIR_HTTP_INSEGURO === 'si';
 if (!['http:','https:'].includes(url.protocol) || (process.env.NODE_ENV === 'production' && url.protocol !== 'https:' && !httpPermitido)) throw new Error('La autenticación requiere HTTPS o habilitar explícitamente HTTP para la red local.');
 return betterAuth({
  database: postgresIndependiente(),
  secret,
  baseURL,
  basePath: '/api/independiente/auth',
  trustedOrigins: [url.origin],
  databaseHooks: {session: {create: {before: async (session) => {
   // El inicio de sesión no debe habilitar cuentas o perfiles desactivados.
   const result=await postgresIndependiente().query('select public.independiente_usuario_activo($1) as activo',[session.userId]);
   return result.rows[0]?.activo ? {data:session} : false;
  }}}},
  user: {modelName: 'comite_auth_usuarios'},
  session: {modelName: 'comite_auth_sesiones', cookieCache: {enabled: false}},
  account: {modelName: 'comite_auth_cuentas'},
  verification: {modelName: 'comite_auth_verificaciones'},
  rateLimit: {enabled: true, storage: 'database', modelName: 'comite_auth_limites', customRules: {'/sign-in/email': {window: 60, max: 5}}},
  emailAndPassword: {
   enabled: true,
   disableSignUp: true,
   minPasswordLength: 12,
   maxPasswordLength: 128,
   revokeSessionsOnPasswordReset: true,
   password: {
    hash: hashPassword,
    verify: async ({hash,password}) => {
     // Los hashes bcrypt existentes se comprueban durante la migración.
     if (/^\$2[aby]\$/.test(hash)) return Buffer.byteLength(password,'utf8') <= 72 && bcrypt.compare(password, hash);
     return verifyPassword({hash,password});
    },
   },
  },
  advanced: {useSecureCookies: url.protocol === 'https:', database: {generateId: 'uuid'}},
 });
}
