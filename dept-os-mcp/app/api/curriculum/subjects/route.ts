import { createClient } from '@supabase/supabase-js';
import { AsyncLocalStorage } from 'node:async_hooks';
import { z } from 'zod';
import { getServiceClient } from '@/lib/supabase';

export const runtime = 'nodejs';
export const maxDuration = 30;

const authContext = new AsyncLocalStorage<{ userId: string }>();

async function verifySupabaseAccessToken(token: string): Promise<string | null> {
  const url = process.env.SUPABASE_URL;
  const anonKey = process.env.SUPABASE_ANON_KEY;
  if (!url || !anonKey) return null;
  try {
    const client = createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data, error } = await client.auth.getUser(token);
    if (error || !data.user?.id) return null;
    // Ensure the user exists in profiles (optional but mirrors MCP route)
    const { data: profile, error: profileError } = await getServiceClient()
      .from('profiles')
      .select('id')
      .eq('id', data.user.id)
      .maybeSingle();
    if (profileError || !profile) return null;
    return data.user.id;
  } catch {
    return null;
  }
}

function unauthorized(): Response {
  return new Response(JSON.stringify({ error: 'Unauthorized' }), { status: 401, headers: { 'content-type': 'application/json', 'cache-control': 'private, no-store' } });
}

function databaseFailure(operation: string, error: { message?: string; code?: string }): Response {
  // Keep database diagnostics in server logs; never expose schema/query details to callers.
  console.error('[curriculum/subjects] database operation failed', {
    operation,
    code: error.code ?? 'unknown',
    message: error.message ?? 'No database error message supplied',
  });
  return new Response(JSON.stringify({ error: 'Unable to load curriculum data' }), {
    status: 500,
    headers: { 'content-type': 'application/json', 'cache-control': 'private, no-store' },
  });
}

export async function GET(request: Request): Promise<Response> {
  const authHeader = request.headers.get('authorization');
  const match = authHeader?.match(/^Bearer\\s+(.+)$/i);
  if (!match) return unauthorized();
  const userId = await verifySupabaseAccessToken(match[1].trim());
  if (!userId) return unauthorized();

  return authContext.run({ userId }, async () => {
    const supabase = getServiceClient();
    const { data: subjects, error: subErr } = await supabase.from('subjects').select('*');
    if (subErr) return databaseFailure('subjects', subErr);
    const { data: strands, error: strandErr } = await supabase.from('strands').select('*');
    if (strandErr) return databaseFailure('strands', strandErr);
    const { data: units, error: unitErr } = await supabase.from('units').select('*');
    if (unitErr) return databaseFailure('units', unitErr);
    const { data: standards, error: stdErr } = await supabase.from('content_standards').select('*');
    if (stdErr) return databaseFailure('content_standards', stdErr);
    const { data: benchmarks, error: bmErr } = await supabase.from('benchmarks').select('*');
    if (bmErr) return databaseFailure('benchmarks', bmErr);
    const { data: topics, error: topErr } = await supabase.from('topics').select('*');
    if (topErr) return databaseFailure('topics', topErr);

    const topicsByBenchmark = topics.reduce((acc, t) => {
      (acc[t.benchmark_id] = acc[t.benchmark_id] || []).push(t);
      return acc;
    }, {} as Record<string, any[]>);
    const benchmarksNested = benchmarks.map(b => ({ ...b, topics: topicsByBenchmark[b.id] || [] }));
    const standardsNested = standards.map(s => ({ ...s, benchmarks: benchmarksNested.filter(b => b.standard_id === s.id) }));
    const unitsNested = units.map(u => ({ ...u, standards: standardsNested.filter(s => s.unit_id === u.id) }));
    const strandsNested = strands.map(s => ({ ...s, units: unitsNested.filter(u => u.strand_id === s.id) }));
    const subjectsNested = subjects.map(sub => ({ ...sub, strands: strandsNested.filter(st => st.subject_id === sub.id) }));

    return new Response(JSON.stringify({ curriculum: subjectsNested }), {
      status: 200,
      headers: { 'content-type': 'application/json', 'cache-control': 'private, no-store' },
    });
  });
}
