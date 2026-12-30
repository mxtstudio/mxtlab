import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const vercel = JSON.parse(await readFile(new URL('../vercel.json', import.meta.url), 'utf8'));
const nextConfig = await readFile(new URL('../dept-os-mcp/next.config.js', import.meta.url), 'utf8');
const staticHeaders = vercel.headers.find((entry) => entry.source === '/(.*)')?.headers ?? [];
const staticCsp = staticHeaders.find((header) => header.key.toLowerCase() === 'content-security-policy')?.value;

assert.ok(staticCsp, 'Static Vercel deployment must define Content-Security-Policy');
assert.match(staticCsp, /default-src 'self'/);
assert.match(staticCsp, /object-src 'none'/);
assert.match(staticCsp, /base-uri 'self'/);
assert.match(staticCsp, /https:\\/\\/mqiwckclyohjdhjaoaor\\.supabase\\.co/);
assert.match(nextConfig, /key:\\s*'Content-Security-Policy'/, 'Next.js API project must define Content-Security-Policy');
assert.match(nextConfig, /object-src 'none'/);
assert.match(nextConfig, /base-uri 'self'/);
assert.match(nextConfig, /https:\\/\\/mqiwckclyohjdhjaoaor\\.supabase\\.co/);

console.log('Deployment security header configuration checks passed.');
