import assert from 'node:assert/strict';
import { readFile, readdir } from 'node:fs/promises';
import { join, relative } from 'node:path';
import { Script } from 'node:vm';

const [homepage, shared, styles, telemetry, subjects, subjectLearning, teacherGuides, teacherCentre, teacherCentreScript, uptime, privacy, lessonStyles] = await Promise.all([
  readFile('index.html', 'utf8'),
  readFile('assets/js/main.js', 'utf8'),
  readFile('assets/css/style.css', 'utf8'),
  readFile('assets/js/site-health.js', 'utf8'),
  readFile('subjects.html', 'utf8'),
  readFile('subject-learning.html', 'utf8'),
  readFile('teacher-guides.html', 'utf8'),
  readFile('teacher-centre.html', 'utf8'),
  readFile('assets/js/teacher-centre.js', 'utf8'),
  readFile('.github/workflows/uptime.yml', 'utf8'),
  readFile('privacy.html', 'utf8'),
  readFile('assets/css/lesson-enhance.css', 'utf8'),
]);

async function collectHtmlFiles(directory = '.') {
  const entries = await readdir(directory, { withFileTypes: true });
  const files = [];
  for (const entry of entries) {
    if (entry.isDirectory()) {
      if (['.git', 'node_modules', '.vercel', 'coverage', 'dist'].includes(entry.name)) continue;
      files.push(...await collectHtmlFiles(join(directory, entry.name)));
    } else if (entry.isFile() && entry.name.toLowerCase().endsWith('.html')) {
      files.push(join(directory, entry.name));
    }
  }
  return files;
}

function validateInlineScripts(html, filename) {
  let index = 0;
  for (const match of html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script\s*>/gi)) {
    const attributes = match[1] || '';
    const source = match[2].trim();
    if (!source || /\bsrc\s*=/.test(attributes) ||
        /\btype\s*=\s*["'](?:application\/ld\+json|module)["']/i.test(attributes)) continue;
    try {
      new Script(source, { filename: filename + '#inline-' + (++index) });
    } catch (error) {
      throw new Error(filename + ': inline script ' + index + ' has invalid syntax: ' + error.message);
    }
  }
}

validateInlineScripts('<script>const fixture = true;</script >', 'closing-tag-whitespace-fixture');

function assertStorageCallsGuarded(source, filename) {
  const lines = source.split(/\r?\n/);
  const patterns = /(?:localStorage|sessionStorage)\.(?:getItem|setItem|removeItem)\s*\(/g;
  let match;
  while ((match = patterns.exec(source))) {
    const lineIndex = source.slice(0, match.index).split('\n').length - 1;
    const context = lines.slice(Math.max(0, lineIndex - 1), lineIndex + 1).join('\n');
    assert.match(
      context,
      /\btry\b/,
      filename + ': browser storage access must be protected by try/catch near line ' + (lineIndex + 1),
    );
  }
}

for (const [page, name] of [
  [homepage, 'index.html'],
  [subjects, 'subjects.html'],
  [subjectLearning, 'subject-learning.html'],
  [teacherGuides, 'teacher-guides.html'],
  [teacherCentre, 'teacher-centre.html'],
]) validateInlineScripts(page, name);

assertStorageCallsGuarded(homepage, 'index.html');
assertStorageCallsGuarded(shared, 'assets/js/main.js');

for (const [source, filename] of [[homepage, 'index.html'], [shared, 'assets/js/main.js']]) {
  assert.match(source, /Array\.isArray\(value\)/, filename + ': completion data must be validated before use');
  assert.match(source, /Storage can be disabled/, filename + ': theme preference reads must tolerate blocked storage');
}

assert.match(shared, /function isBannerDismissed\(\)[\s\S]{0,180}sessionStorage\.getItem/, 'WhatsApp banner dismissal must use a guarded storage helper');
assert.match(shared, /loadSiteHealthMonitor[\s\S]{0,300}site-health\.js/, 'Shared pages must load the site health monitor');
assert.match(homepage, /M25 76V24h12l13 20 13-20h12v52H62V46L50 64 38 46v30z/, 'Homepage favicon must render the MXT monogram');
assert.match(homepage, /aria-hidden="true" inert/, 'Closed mobile navigation must be hidden from assistive technology and keyboard focus');
const desktopNavigation = homepage.split('<ul class="nav-links">')[1]?.split('</ul>')[0] || '';
const mobileNavigation = homepage.split('id="mobile-drawer"')[1]?.split('</div>')[0] || '';
assert.equal(desktopNavigation.split('href="/subjects.html"').length - 1, 1, 'Desktop navigation must contain one Subjects link');
assert.match(mobileNavigation, /Explore All Subjects/, 'Mobile navigation must expose the subject directory');
assert.match(desktopNavigation, /Practice &amp; Quizzes/, 'Desktop navigation must expose learning tools beyond Agriculture');
assert.doesNotMatch(desktopNavigation, /Grade 9 Agriculture|Grade 10 Agriculture|Grade 11 Agriculture|Grade 12 Agriculture/, 'Primary desktop navigation must not frame MXT Lab as Agriculture-only');
assert.match(homepage, /Privacy policy/, 'Homepage footer must expose the privacy policy');
assert.match(homepage, /Terms of use/, 'Homepage footer must expose the terms of use');
assert.match(homepage, /footer-grid[\s\S]*Explore learning/, 'Homepage footer must group links around broad learning discovery');
assert.match(homepage, /--ink3:#626259/, 'Homepage muted text colour must meet stronger contrast against the light background');
assert.match(styles, /--ink3:#626259/, 'Shared muted text colour must meet stronger contrast against the light background');
assert.match(teacherCentre, /A dedicated workspace for teachers/, 'Teacher Centre must not be framed as Agriculture-only');
assert.match(homepage, /drawer\.inert = !isOpen/, 'Mobile navigation must toggle inert when opened and closed');
assert.match(teacherCentre, /aria-hidden="true" inert/, 'Teacher Centre mobile navigation must start inert');
assert.match(teacherCentreScript, /mobileDrawer\.inert = !isOpen/, 'Teacher Centre menu must toggle keyboard accessibility');
assert.match(teacherCentreScript, /event\.key === 'Escape'/, 'Teacher Centre menu must close with Escape');
assert.match(subjects, /aria-hidden="true" inert/, 'Subjects directory mobile navigation must start inert');
assert.match(subjects, /mobileLinks\.inert = !open/, 'Subjects directory menu must toggle inert');
assert.match(teacherGuides, /aria-hidden="true" inert/, 'Teacher guide mobile navigation must start inert');
assert.match(teacherGuides, /button\.addEventListener\('click'/, 'Teacher guide menu button must have a working click handler');
assert.match(teacherGuides, /links\.inert = false/, 'Opening the teacher guide menu must restore keyboard accessibility');
assert.match(teacherGuides, /links\.inert = true/, 'Closing the teacher guide menu must remove hidden links from keyboard focus');
assert.match(teacherGuides, /event\.key === 'Escape'/, 'Teacher guide menu must close with Escape');
assert.match(teacherGuides, /if \(event\.target\.closest\('a'\)\) closeMenu\(\)/, 'Selecting a teacher guide menu link must close the menu');
assert.match(homepage, /class="sc" href="\/subject-learning\.html\?subject=Mathematics/, 'Homepage hero must feature a subject beyond Agriculture');
assert.match(homepage, /class="sc" href="\/subject-learning\.html\?subject=Science/, 'Homepage hero must feature Science');
assert.match(homepage, /class="sc" href="\/subject-learning\.html\?subject=English/, 'Homepage hero must feature English');
assert.match(homepage, /class="sc" href="\/subject-learning\.html\?subject=Business%20Studies/, 'Homepage hero must feature Business Studies');
assert.doesNotMatch(homepage.slice(homepage.indexOf('<div class="hero-visual"'), homepage.indexOf('</section>', homepage.indexOf('<div class="hero-visual"'))), /Grade 9 Agriculture|Grade 10 Agriculture|Grade 11 Agriculture|Grade 12 Agriculture/, 'Homepage hero must not be dominated by Agriculture grade cards');
assert.match(styles, /:focus-visible\s*\{/, 'Keyboard focus indicators must be visible');
assert.match(styles, /body\.menu-open\s*\{\s*overflow:\s*hidden;/, 'Background scrolling must stop while mobile navigation is open');
assert.match(homepage, /src="\/assets\/js\/site-health\.js"/, 'Homepage must load the site health monitor');
for (const [page, name] of [[subjects, 'subjects.html'], [subjectLearning, 'subject-learning.html'], [teacherGuides, 'teacher-guides.html'], [teacherCentre, 'teacher-centre.html']]) {
  assert.ok(page.includes('src="/assets/js/site-health.js"'), name + ' must load the site health monitor');
}
assert.match(telemetry, /G-57V6ZXCDK8/, 'Pages without the inline Google tag must initialise the existing GA4 property');
assert.match(telemetry, /mxt_web_vital/, 'Site health monitor must emit web vital events');
assert.match(telemetry, /mxt_runtime_health/, 'Site health monitor must emit aggregate runtime health');
assert.match(privacy, /page URLs \(including query parameters where present\), page titles, referrer information/, 'Privacy notice must disclose standard Google Analytics URL and referrer collection');
assert.match(telemetry, /custom health events omit form values/, 'Custom health telemetry must document its narrower data collection');
assert.doesNotMatch(telemetry, /\n\s*trackCurrentPage\(\);\s*\n\}\)\(\);/, 'Initial page view must not be double-counted by the custom SPA event');

assert.match(uptime, /\/api\/student\/progress/, 'Scheduled uptime checks must exercise the same-origin student API proxy');
assert.match(uptime, /status.*401|!=.*401/, 'Scheduled API check must verify unauthenticated requests are rejected');
assert.match(privacy, /page-loading and interaction timings/, 'Privacy notice must disclose site-health analytics');
assert.match(privacy, /student scores, URLs, query strings or raw browser error messages/, 'Privacy notice must state which sensitive learning/error content is excluded from custom telemetry');
assert.doesNotMatch(telemetry, /error\.message|location\.href|input\.value/, 'Telemetry must not transmit error text, full URLs, or form values');
const allHtmlFiles = await collectHtmlFiles();
const allHtml = new Map();
for (const filename of allHtmlFiles) {
  const page = await readFile(filename, 'utf8');
  const label = relative('.', filename).replaceAll('\\', '/');
  allHtml.set(label, page);
  validateInlineScripts(page, label);
  assertStorageCallsGuarded(page, label);
  const footerCount = [...page.matchAll(/<footer\b/gi)].length;
  assert.ok(footerCount <= 1, label + ': pages must not render duplicate footer elements');
}

for (const privatePage of ['teacher-os.html', 'dashboard.html', 'student-dashboard.html', 'admin-dashboard.html']) {
  const page = allHtml.get(privatePage);
  assert.ok(page, privatePage + ': private route must exist');
  assert.match(page, /name=["']robots["'][^>]*noindex\s*,\s*nofollow/i, privatePage + ': private route must be noindex,nofollow');
  assert.doesNotMatch(page, /googletagmanager\.com\/gtag|gtag\(['"]config['"]/, privatePage + ': private account activity must not be sent to GA4');
  assert.match(page, /id=["']hamburger["']/, privatePage + ': private route must have a mobile navigation toggle');
  assert.match(page, /id=["']mobile-drawer["'][\s\S]*?aria-hidden=["']true["'][\s\S]*?inert/, privatePage + ': mobile drawer must start inaccessible while closed');
}

assert.match(telemetry, /privateRoute[\s\S]{0,240}if \(privateRoute\) return/, 'Site telemetry must exit on private account and staff routes');
const homePage = allHtml.get('index.html');
const aboutPage = allHtml.get('about.html');
const termsPage = allHtml.get('terms.html');
const privacyPage = allHtml.get('privacy.html');
const contactPage = allHtml.get('contact.html');
const subjectsPage = allHtml.get('subjects.html');
const subjectPathway = allHtml.get('subject-learning.html');
const teacherCentreScript = await readFile('assets/js/teacher-centre.js', 'utf8');
const styleSheet = await readFile('assets/css/style.css', 'utf8');

assert.ok(!/AdSense|adsense-active/i.test(homePage), 'Homepage ad labels must match the active ad provider');
assert.ok(homePage.includes('<span class="home-subject-kicker">Starter pathway</span><h3>Mathematics</h3>'), 'Mathematics must be described as a starter pathway');
assert.ok(homePage.includes('<span class="home-subject-kicker">Starter pathway</span><h3>Science</h3>'), 'Science must be described as a starter pathway');
assert.ok(subjectPathway.includes('These starter pathways are being developed against PNG curriculum documents'), 'Starter subject pathways must disclose their curriculum-development status');
assert.ok(!/No sign-up required|No subscriptions, no sign-up/i.test(aboutPage), 'About page must describe account-only features accurately');
assert.ok(/saved progress|teacher application/i.test(aboutPage), 'About page must explain why some features require sign-in');
assert.ok(/teacher applications|approved teacher tools/i.test(termsPage), 'Terms must cover account and teacher access');
assert.ok(termsPage.includes('Last updated: 17 December 2026'), 'Terms date must match the current revision');
assert.ok(privacyPage.includes('Supabase') && privacyPage.includes('Adsterra'), 'Privacy policy must name current data and advertising providers');
assert.ok(privacyPage.includes('Last updated: 17 December 2026'), 'Privacy policy date must match the current revision');
assert.ok(contactPage.includes('action="https://formspree.io/f/mojbeweo"'), 'Contact form action must match the configured Formspree endpoint');
assert.ok(!contactPage.includes('formspree.io/f/mxtlab'), 'Retired contact form endpoint must not remain');
assert.ok(teacherCentreScript.includes("mobileDrawer.addEventListener('click'"), 'Teacher centre mobile links must use delegated click handling');
assert.ok(subjectsPage.includes("mobileLinks.addEventListener('click'"), 'Subjects mobile links must use delegated click handling');
assert.ok(telemetry.includes('buildAnchorMenu') && telemetry.includes('teacher-mobile-drawer'), 'Custom public mobile menus must use the shared link builder');
assert.ok(styleSheet.includes(':not(:has(#teacher-menu-toggle))'), 'Teacher-centre navigation must not be forced into the legacy horizontal menu');

for (const [filename, page] of allHtml) {
  if (filename.startsWith('lessons/')) {
    assert.match(page, /A PNG-first learning and resource hub for secondary students and teachers/, filename + ': lesson footer brand copy must be subject-neutral');
    assert.doesNotMatch(page, /An interactive Agriculture learning platform/, filename + ': outdated Agriculture-only footer copy must not remain');
  }
}


assert.match(shared, /function initLessonReadingExperience\(\)/, 'Shared browser bundle must initialise the lesson reading experience');
assert.match(shared, /lesson-reading-progress/, 'Lesson pages must receive a reading-progress indicator');
assert.match(shared, /lesson-toc/, 'Lesson pages must receive a generated section navigator');
assert.match(shared, /new IntersectionObserver/, 'Lesson section navigation must identify the active section');
assert.match(lessonStyles, /\.lesson-toc\s*\{/, 'Lesson stylesheet must style the section navigator');
assert.match(lessonStyles, /\.lesson-reading-progress\s*\{/, 'Lesson stylesheet must style reading progress');
assert.match(lessonStyles, /@media\(max-width:760px\)[\s\S]*\.lesson-layout/, 'Lesson layout must adapt to phone screens');
assert.match(lessonStyles, /\.qopt:focus-within/, 'Quiz answer controls must have a visible keyboard focus state');


assert.match(homepage, /class="footer-legal"[\s\S]*privacy.html[\s\S]*terms.html/, 'Legal links must have a dedicated footer row');
assert.match(homepage, /@media\(max-width:1080px\)[\s\S]*#navbar \.hamburger\{display:flex\}/, 'Homepage navigation must collapse before the desktop row becomes cramped');
assert.match(homepage, /\.mobile-drawer\{display:block\}/, 'Homepage mobile drawer must become visible at compact widths');
assert.match(styles, /@media\(max-width:1040px\)[\s\S]*#navbar \.hamburger\{display:flex\}/, 'Shared navigation must collapse before tablet-width crowding');
assert.match(styles, /\.mobile-drawer\{display:block\}/, 'Shared mobile drawer must become visible at compact widths');
assert.match(styles, /\.nav-links\{display:flex/, 'Desktop navigation must retain its full horizontal layout above the compact breakpoint');
assert.match(styles, /\.hamburger\{display:none/, 'Hamburger must remain hidden in the normal desktop layout');
assert.match(styles, /\.mobile-drawer\{display:none;[^}]*transform:translateX\(100%\)/, 'Closed mobile drawer must remain off-canvas');
assert.match(styles, /\.mobile-drawer\.open\{transform:translateX\(0\)\}/, 'Open mobile drawer must slide into view');
assert.match(styles, /@media\(max-width:1040px\)[\s\S]*#navbar \.nav-links\{display:none!important\}[\s\S]*#navbar \.hamburger\{display:flex\}/, 'Compact navigation must hide desktop links and show the menu toggle together');

assert.match(homepage, /#back-top\{right:16px;left:auto/, 'Back-to-top control must not overlap footer text on mobile');
assert.doesNotMatch(homepage, /<footer class="site-footer"><p>© 2026 Brendan Kirori/, 'Homepage must not render a duplicate copyright strip below the main footer');
console.log('Browser resilience, navigation accessibility, favicon and privacy-safe telemetry checks passed.');
