import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const vercel = JSON.parse(await readFile(new URL('../vercel.json', import.meta.url), 'utf8'));
const nextConfig = await readFile(new URL('../dept-os-mcp/next.config.js', import.meta.url), 'utf8');
const staticHeaders = vercel.headers.find((entry) => entry.source === '/(.*)')?.headers ?? [];
const staticCsp = staticHeaders.find((header) => header.key.toLowerCase() === 'content-security-policy')?.value ?? '';

for (const directive of ["default-src 'self'", "object-src 'none'", "base-uri 'self'", 'https://mqiwckclyohjdhjaoaor.supabase.co']) {
  assert.ok(staticCsp.includes(directive), `Static Vercel CSP is missing: ${directive}`);
  assert.ok(nextConfig.includes(directive), `Next.js CSP is missing: ${directive}`);
}
assert.ok(nextConfig.includes("key: 'Content-Security-Policy'"), 'Next.js API project must define Content-Security-Policy');

console.log('Deployment security header configuration checks passed.');
