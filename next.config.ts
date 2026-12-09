import type { NextConfig } from 'next';
const nextConfig: NextConfig = {
 reactStrictMode: true,
 output: process.env.COMITE_BACKEND === 'independiente' ? 'standalone' : undefined,
};
export default nextConfig;
