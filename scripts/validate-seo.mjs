import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const sitemap = fs.readFileSync(path.join(root, 'sitemap.xml'), 'utf8');
const errors = [];
const urls = [...sitemap.matchAll(/<loc>([^<]+)<\/loc>/g)].map((m) => m[1]);
const lastmods = [...sitemap.matchAll(/<lastmod>([^<]+)<\/lastmod>/g)].map((m) => m[1]);
const seenTitles = new Map();

if (!urls.length) errors.push('sitemap.xml contains no URLs');
if (new Set(urls).size !== urls.length) errors.push('sitemap.xml contains duplicate URLs');
if (lastmods.length !== urls.length) errors.push('every sitemap URL must have one lastmod value');

const metaContent = (html, attr, value) => {
  const tags = html.match(/<meta\b[^>]*>/gi) ?? [];
  const needle = value.toLowerCase();
  const tag = tags.find((candidate) => {
    const lower = candidate.toLowerCase();
    return lower.includes(attr.toLowerCase() + '="' + needle + '"') || lower.includes(attr.toLowerCase() + "='" + needle + "'");
  });
  return tag?.match(/\bcontent=["']([^"']*)["']/i)?.[1]?.trim() ?? '';
};
const canonicalHref = (html) => {
  const tags = html.match(/<link\b[^>]*>/gi) ?? [];
  const tag = tags.find((candidate) => /\brel=["']canonical["']/i.test(candidate));
  return tag?.match(/\bhref=["']([^"']+)["']/i)?.[1] ?? '';
};

for (let i = 0; i < urls.length; i += 1) {
  const url = urls[i];
  let parsed;
  try { parsed = new URL(url); } catch { errors.push('invalid sitemap URL: ' + url); continue; }
  if (parsed.protocol !== 'https:' || parsed.hostname !== 'mxtlab.online') {
    errors.push('non-canonical sitemap host: ' + url);
    continue;
  }
  const relative = parsed.pathname === '/' ? 'index.html' : decodeURIComponent(parsed.pathname.replace(/^\//, ''));
  const file = path.resolve(root, relative);
  if (!file.startsWith(root + path.sep) || !fs.existsSync(file)) {
    errors.push('sitemap URL has no local file: ' + url);
    continue;
  }
  const html = fs.readFileSync(file, 'utf8');
  const title = html.match(/<title\b[^>]*>([\s\S]*?)<\/title>/i)?.[1]?.replace(/\s+/g, ' ').trim() ?? '';
  const description = metaContent(html, 'name', 'description');
  const canonical = canonicalHref(html);
  const robots = metaContent(html, 'name', 'robots').toLowerCase();
  if (!title) errors.push('missing title: ' + url);
  if (!description || description.length < 50 || description.length > 200) errors.push('missing or unsuitable description: ' + url);
  if (canonical !== url) errors.push('canonical URL mismatch: ' + url + ' (found ' + canonical + ')');
  if (robots.includes('noindex')) errors.push('noindex page is present in sitemap: ' + url);
  const prior = seenTitles.get(title);
  if (prior) errors.push('duplicate title: ' + title + ' (' + prior + ', ' + url + ')');
  else seenTitles.set(title, url);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(lastmods[i] ?? '')) errors.push('invalid lastmod for ' + url);
  if (relative.startsWith('lessons/') && !/@type["']?\s*:\s*["']LearningResource["']/.test(html)) {
    errors.push('lesson missing LearningResource structured data: ' + url);
  }
}

// Keep homepage organization metadata aligned with the live subject directory.
const homepage = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
const subjectsPage = fs.readFileSync(path.join(root, 'subjects.html'), 'utf8');
const organizationJsonLd = [...homepage.matchAll(/<script\\b[^>]*type=["']application\\/ld\\+json["'][^>]*>([\\s\\S]*?)<\\/script>/gi)]
  .map((match) => {
    try { return JSON.parse(match[1]); } catch { return null; }
  })
  .find((entry) => entry?.['@type'] === 'EducationalOrganization');
const structuredSubjects = organizationJsonLd?.teaches;
const directorySubjects = [...subjectsPage.matchAll(/<article\\b[^>]*class=["'][^"']*subject-card[^"']*["'][^>]*data-subject=["']([^"']+)["']/gi)]
  .map((match) => match[1]);
if (!Array.isArray(structuredSubjects)) {
  errors.push('homepage EducationalOrganization schema must list its subject areas');
} else if (JSON.stringify([...structuredSubjects].sort()) !== JSON.stringify([...directorySubjects].sort())) {
  errors.push('homepage structured-data subject areas must match the subject directory');
}

const noindexPages = [
  'admin-dashboard.html',
  'apply-teacher.html',
  'dashboard.html',
  'student-dashboard.html',
  'teacher-dashboard.html',
  'teacher-os.html',
  'teachers.html',
];
for (const relative of noindexPages) {
  const file = path.resolve(root, relative);
  if (!file.startsWith(root + path.sep) || !fs.existsSync(file)) {
    errors.push('missing private route: ' + relative);
    continue;
  }
  const html = fs.readFileSync(file, 'utf8');
  const robots = metaContent(html, 'name', 'robots').toLowerCase();
  if (!robots.includes('noindex')) errors.push('private route must declare noindex: ' + relative);
}

const robotsFile = path.join(root, 'robots.txt');
if (!fs.existsSync(robotsFile) || !/Sitemap:\s*https:\/\/mxtlab\.online\/sitemap\.xml/i.test(fs.readFileSync(robotsFile, 'utf8'))) {
  errors.push('robots.txt must advertise the canonical sitemap');
}
if (errors.length) {
  console.error('SEO validation failed:');
  for (const error of errors) console.error(' - ' + error);
  process.exitCode = 1;
} else {
  console.log('SEO validation passed for ' + urls.length + ' canonical, indexable sitemap URLs.');
}
