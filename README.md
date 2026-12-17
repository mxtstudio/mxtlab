# MXT Lab

**PNG FIRST.** MXT Lab is a Papua New Guinea–focused secondary education platform for students and teachers in Grades 9–12.

The platform brings together curriculum discovery, learning resources, revision activities and teacher support. Agriculture is currently the most developed interactive lesson library; the subject directory also covers 11 secondary learning areas, with subject content and pathway depth continuing to expand.

## What the platform provides

- **Subject directory:** Browse 11 learning areas, including Agriculture, English, Mathematics, Science, Social Science, Business Studies, Arts, Technology and Industrial Arts, Physical Education, Character and Social Development, and Christian and Citizenship Values Education.
- **Agriculture learning library:** 68 individual lesson pages across Grades 9–12, organised around the five Agriculture strands: Crops, Animals, Aquaculture, Natural Resources, and Agribusiness.
- **Learning activities:** Topic explanations, key terms, revision resources and quizzes.
- **Student tools:** Account and learning-progress experiences, backed by authenticated API routes.
- **Teacher support:** Public Teacher Centre, PNG secondary teacher-guide directory, and a department-based workspace for approved staff.
- **Platform operations:** Search-friendly public pages, uptime checks, site-health telemetry and automated repository quality checks.

Features are labelled according to their actual implementation status. Prototype or demonstration data must not be presented as verified student or teacher records.

## Repository structure

- index.html — public homepage and main Agriculture experience.
- subjects.html — secondary subject directory.
- subject-learning.html — subject learning pathways.
- teacher-guides.html — teacher-guide directory.
- teacher-centre.html — public teacher entry point.
- lessons/ — individual lesson pages.
- assets/css/ — shared and lesson-specific stylesheets.
- assets/js/ — shared browser behaviour, subject data, authentication and lesson modules.
- assets/js/lessons/ — page-specific lesson modules.
- scripts/ — repository validation and quality checks.
- supabase/ — database migrations and migration validation.
- dept-os-mcp/ — separate Next.js API and MCP application.

## Deployment architecture

MXT Lab uses two Vercel projects:

1. The static website for the public learning experience.
2. The Next.js application for authenticated APIs and MCP services.

The static website proxies its /api/* requests to the Next.js application through the configured same-origin rewrite. Keep this boundary explicit; do not change DNS, API origins, authentication or database configuration as part of an unrelated visual update.

A branch preview is for validation. Production changes should be released only after the consolidated review and required checks pass.

## Quality checks

The GitHub Actions quality workflow checks:

- JavaScript syntax across browser modules.
- Lesson-page and lesson-module correspondence.
- Browser-storage resilience and mobile-navigation accessibility.
- Inline JavaScript syntax on key public pages.
- Sitemap XML, internal links and local assets.
- API proxy origin and cache controls.
- Public-page SEO metadata.
- Supabase migration-ledger consistency.
- MCP regression tests and dependency security audit.

Run the static-site checks from the repository root:

- node scripts/validate-lesson-loading.mjs
- node scripts/validate-browser-resilience.mjs
- node scripts/validate-site-links.mjs
- node scripts/validate-api-proxy.mjs
- node scripts/validate-seo.mjs

## Development principles

- Keep the learning experience mobile-first, accessible and usable on low-bandwidth connections.
- Preserve published lesson URLs and stable curriculum identifiers.
- Keep student, teacher and administrator permissions enforced by authenticated server-side controls.
- Never use demonstration values as real learner-performance analytics.
- Prefer small, testable changes within one consolidated release branch.
- Do not reset production data or modify student records as part of front-end maintenance.

## Project status

MXT Lab is actively evolving. Agriculture provides the deepest lesson coverage today; additional subject pathways, teacher tools and learning analytics are being developed and validated progressively.
