import type { NextConfig } from 'next';
const nextConfig: NextConfig = {
 reactStrictMode: true,
 // Standalone es para la imagen Docker; Vercel genera su propio formato.
 output: process.env.COMITE_BACKEND === 'independiente' && !process.env.VERCEL ? 'standalone' : undefined,
};
export default nextConfig;
