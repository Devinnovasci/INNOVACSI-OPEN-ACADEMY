/** @type {import('next').NextConfig} */
const basePath = '/verify';

const nextConfig = {
  reactStrictMode: true,
  transpilePackages: ['@innovasci/ui', '@innovasci/auth', '@innovasci/schema-types', '@innovasci/config'],
  experimental: {
    optimizePackageImports: ['@innovasci/ui'],
  },
  basePath,
  assetPrefix: `${basePath}/`,
  // Standalone deployments open at the domain root, so send it to the app's basePath.
  async redirects() {
    return [
      {
        source: '/',
        destination: basePath,
        basePath: false,
        permanent: false,
      },
    ];
  },
  images: {
    domains: ['localhost'],
    remotePatterns: [
      { protocol: 'https', hostname: '**.supabase.co' },
      { protocol: 'https', hostname: '**.cloudflarestream.com' },
      { protocol: 'https', hostname: '**.vercel.app' },
    ],
  },
  async headers() {
    return [
      {
        source: '/:path*',
        headers: [
          { key: 'X-DNS-Prefetch-Control', value: 'on' },
          { key: 'X-Content-Type-Options', value: 'nosniff' },
          { key: 'Referrer-Policy', value: 'origin-when-cross-origin' },
        ],
      },
    ];
  },
};

module.exports = nextConfig;