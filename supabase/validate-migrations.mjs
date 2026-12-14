import { readdir, readFile } from 'node:fs/promises';

const directory = 'supabase/migrations';
const ledger = JSON.parse(await readFile('supabase/migration-ledger.json', 'utf8'));
const applied = new Map(ledger.applied_migrations.map((item) => [item.version, item.name]));
const pending = new Map((ledger.pending_migrations ?? []).map((item) => [item.version, item.name]));
const files = (await readdir(directory)).filter((name) => name.endsWith('.sql')).sort();
const errors = [];
const seen = new Set();

for (const file of files) {
  const match = /^(\d{14})_([a-z0-9_]+)\.sql$/.exec(file);
  if (!match) {
    errors.push(\`Invalid migration filename: \${file}\`);
    continue;
  }

  const [, version, name] = match;
  if (seen.has(version)) errors.push(\`Duplicate migration version: \${version}\`);
  seen.add(version);

  const appliedName = applied.get(version);
  const pendingName = pending.get(version);

  if (appliedName && pendingName) {
    errors.push(\`Migration is marked both applied and pending: \${file}\`);
  } else if (appliedName && appliedName !== name) {
    errors.push(\`Applied migration name mismatch for \${version}: file=\${name}, live=\${appliedName}\`);
  } else if (pendingName && pendingName !== name) {
    errors.push(\`Pending migration name mismatch for \${version}: file=\${name}, pending=\${pendingName}\`);
  } else if (!appliedName && !pendingName) {
    errors.push(\`Migration is neither recorded as applied nor explicitly pending: \${file}\`);
  }
}

for (const [version] of pending) {
  if (applied.has(version)) errors.push(\`Pending migration is already present in the live ledger: \${version}\`);
  if (!seen.has(version)) errors.push(\`Pending migration has no SQL source file: \${version}\`);
}

const missing = ledger.applied_migrations.filter((item) => !seen.has(item.version));
console.log(\`Validated \${files.length} local migrations against \${applied.size} applied and \${pending.size} pending ledger entries.\`);
console.log(\`\${missing.length} historical applied migrations have no source file; see supabase/MIGRATION_DRIFT.md.\`);

if (errors.length) {
  for (const error of errors) console.error(\`ERROR: \${error}\`);
  process.exitCode = 1;
}
