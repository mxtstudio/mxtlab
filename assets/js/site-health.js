/**
 * MXT Lab lightweight site health and engagement telemetry.
 *
 * Sends aggregate Core Web Vitals and runtime-error counts to the existing
 * Google Analytics property. These custom health events omit form values,
 * user identifiers, URLs, query strings and raw error messages. Standard
 * Google Analytics page-view collection is configured separately and may
 * process page URLs and referrers as disclosed in the privacy notice.
 */
(() => {

  // Normalize legacy public-page markup so older routes share the same
  // footer, navigation and keyboard behaviour as the refreshed entry pages.
  function normalizeSharedShell() {
    // Remove only the redundant copyright strip when a full footer already exists.
    const hasContentFooter = [...document.querySelectorAll('footer')]
      .some(footer => !footer.classList.contains('site-footer'));
    if (hasContentFooter) {
      document.querySelectorAll('footer.site-footer').forEach(footer => {
        if (/all rights reserved/i.test(footer.textContent || '')) footer.remove();
      });
    }

    // The subject pathway used the legacy compact footer class.
    const legacyFooter = document.querySelector('footer.foot');
    if (legacyFooter) {
      legacyFooter.classList.add('site-footer');
      legacyFooter.style.marginTop = '0';
    }

    // Keep role-based links inside their semantic navigation lists.
    const desktopList = document.querySelector('#navbar .nav-links');
    document.querySelectorAll('#navbar > .nav-wrap > li[data-nav-role]').forEach(item => {
      if (desktopList && item.parentElement !== desktopList) desktopList.append(item);
    });
    const mobileList = document.querySelector('#mobile-drawer .mob-links');
    document.querySelectorAll('#mobile-drawer > li[data-nav-role]').forEach(item => {
      if (mobileList && item.parentElement !== mobileList) mobileList.append(item);
    });

    // Closed lesson drawers must not expose off-screen links to keyboard users.
    document.querySelectorAll('.mobile-drawer').forEach(drawer => {
      const toggle = drawer.id
        ? document.querySelector('[aria-controls="' + drawer.id + '"]')
        : null;
      const open = drawer.classList.contains('open') ||
        (toggle && toggle.getAttribute('aria-expanded') === 'true');
      if (!open) {
        drawer.setAttribute('aria-hidden', 'true');
        drawer.inert = true;
        if (toggle) toggle.setAttribute('aria-expanded', 'false');
      }
    });

    // Bind the standard drawer on legacy account pages that do not load main.js.
    const standardToggle = document.getElementById('hamburger');
    const standardDrawer = document.getElementById('mobile-drawer');
    if (standardToggle && standardDrawer && standardToggle.dataset.menuBound !== 'true') {
      const setStandardMenu = open => {
        standardToggle.classList.toggle('open', open);
        standardDrawer.classList.toggle('open', open);
        standardToggle.setAttribute('aria-expanded', String(open));
        standardDrawer.setAttribute('aria-hidden', String(!open));
        standardDrawer.inert = !open;
        document.body.classList.toggle('menu-open', open);
        if (open) {
          const first = standardDrawer.querySelector('a,button');
          if (first) first.focus({ preventScroll: true });
        } else if (document.activeElement !== standardToggle) {
          standardToggle.focus({ preventScroll: true });
        }
      };
      standardToggle.dataset.menuBound = 'true';
      standardToggle.addEventListener('click', () => {
        setStandardMenu(standardToggle.getAttribute('aria-expanded') !== 'true');
      });
      standardDrawer.addEventListener('click', event => {
        if (event.target.closest('a')) setStandardMenu(false);
      });
      document.addEventListener('keydown', event => {
        if (event.key === 'Escape' && standardToggle.getAttribute('aria-expanded') === 'true') {
          setStandardMenu(false);
        }
      });
    }

    // The teacher-guide page had two competing click handlers on one button.
    // Replace the button to discard both, then attach one authoritative handler.
    const oldGuideToggle = document.getElementById('library-menu-toggle');
    const guideLinks = document.getElementById('library-mobile-links');
    if (oldGuideToggle && guideLinks) {
      const guideToggle = oldGuideToggle.cloneNode(true);
      oldGuideToggle.replaceWith(guideToggle);
      const setGuideMenu = open => {
        guideLinks.hidden = !open;
        guideLinks.inert = !open;
        guideLinks.setAttribute('aria-hidden', String(!open));
        guideToggle.setAttribute('aria-expanded', String(open));
        document.body.classList.toggle('menu-open', open);
        if (!open && guideLinks.contains(document.activeElement)) guideToggle.focus();
      };
      setGuideMenu(false);
      guideToggle.addEventListener('click', () => {
        setGuideMenu(guideToggle.getAttribute('aria-expanded') !== 'true');
      });
      guideLinks.addEventListener('click', event => {
        if (event.target.closest('a')) setGuideMenu(false);
      });
      document.addEventListener('keydown', event => {
        if (event.key === 'Escape' && guideToggle.getAttribute('aria-expanded') === 'true') {
          setGuideMenu(false);
        }
      });
    }

    // Public pages share one navigation structure. Keep the staff workspace
    // isolated from public navigation and never duplicate IDs for role links.
    if (!/\/teacher-os\.html$/i.test(window.location.pathname) &&
        !document.querySelector('#navbar[data-nav-scope="private"]')) {
      const publicLinks = [
        ['/', 'Home'],
        ['/subjects.html', 'Subjects'],
        ['/resources.html', 'Study Resources'],
        ['/quiz.html', 'Practice & Quizzes'],
        ['/teacher-guides.html', 'Teacher Guides'],
        ['/teacher-centre.html', 'For Teachers'],
        ['/about.html', 'About']
      ];
      const roleLinks = [
        ['apply-teacher', '/apply-teacher.html', 'Apply for Teacher Access'],
        ['teacher-dashboard', '/teacher-dashboard.html', 'Teacher Workspace'],
        ['admin-dashboard', '/admin-dashboard.html', 'Admin Dashboard']
      ];
      const buildLinkList = (list, mobile = false) => {
        if (!list) return;
        const fragment = document.createDocumentFragment();
        publicLinks.forEach(([href, label]) => {
          const item = document.createElement('li');
          const link = document.createElement('a');
          link.href = href;
          link.textContent = label;
          if (window.location.pathname === href ||
              (href === '/' && window.location.pathname === '/index.html')) {
            link.setAttribute('aria-current', 'page');
          }
          item.appendChild(link);
          fragment.appendChild(item);
        });
        roleLinks.forEach(([role, href, label]) => {
          const item = document.createElement('li');
          item.dataset.navRole = role;
          item.style.display = 'none';
          const link = document.createElement('a');
          link.href = href;
          link.textContent = label;
          item.appendChild(link);
          fragment.appendChild(item);
        });
        list.replaceChildren(fragment);
        list.setAttribute('aria-label', mobile ? 'Mobile site links' : 'Main site links');
      };
      // Remove legacy role placeholders that were incorrectly placed beside a UL.
      document.querySelectorAll('#navbar > .nav-wrap > li[data-nav-role], #mobile-drawer > li[data-nav-role]')
        .forEach(item => item.remove());
      buildLinkList(document.querySelector('#navbar .nav-links'));
      buildLinkList(document.querySelector('#mobile-drawer .mob-links, #teacher-mobile-drawer .mob-links'), true);

      const buildAnchorMenu = (container, extraLinks = []) => {
        if (!container) return;
        const fragment = document.createDocumentFragment();
        [...publicLinks, ...extraLinks].forEach(([href, label]) => {
          const link = document.createElement('a');
          link.href = href;
          link.textContent = label;
          link.style.display = 'block';
          link.style.padding = '9px 4px';
          if (window.location.pathname === href ||
              (href === '/' && window.location.pathname === '/index.html')) {
            link.setAttribute('aria-current', 'page');
          }
          fragment.appendChild(link);
        });
        roleLinks.forEach(([role, href, label]) => {
          const item = document.createElement('div');
          item.dataset.navRole = role;
          item.style.display = 'none';
          const link = document.createElement('a');
          link.href = href;
          link.textContent = label;
          link.style.display = 'block';
          link.style.padding = '9px 4px';
          item.appendChild(link);
          fragment.appendChild(item);
        });
        container.replaceChildren(fragment);
        container.setAttribute('aria-label', 'Mobile site links');
      };
      buildAnchorMenu(document.getElementById('subjects-mobile-links'), [
        ['/topics.html', 'Agriculture learning area']
      ]);
      buildAnchorMenu(document.getElementById('library-mobile-links'));

      const navBadge = document.querySelector('#navbar .nav-badge');
      if (navBadge) navBadge.textContent = 'PNG Education';
      window.dispatchEvent(new CustomEvent('mxt:public-nav-ready'));
      const explore = document.querySelector('#navbar .btn-nav-cta');
      if (explore && (
        /explore (?:topics|agriculture)/i.test(explore.textContent || '') ||
        /\/topics\.html(?:$|[?#])/i.test(explore.getAttribute('href') || '')
      )) {
        explore.href = '/subjects.html';
        explore.textContent = 'Explore Subjects →';
      }
    }

    // The homepage's mobile primary action should lead to subject discovery,
    // not send every learner into the Agriculture topic browser.
    const mobileExplore = [...document.querySelectorAll('#mobile-drawer .mob-footer button')]
      .find(button => /explore topics/i.test(button.textContent || ''));
    if (mobileExplore) {
      const subjectLink = document.createElement('a');
      subjectLink.className = mobileExplore.className;
      subjectLink.href = '/subjects.html';
      subjectLink.textContent = 'Explore Subjects →';
      mobileExplore.replaceWith(subjectLink);
    }

    const heroNote = document.querySelector('#page-home .hero-note');
    if (heroNote && /all available lessons are complete/i.test(heroNote.textContent || '')) {
      heroNote.textContent =
        'Agriculture currently has the deepest interactive lesson library; other subject pathways are expanding.';
    }
  }

  normalizeSharedShell();

  // Never send account, student or staff-workspace activity to GA4.
  const privateRoute = /^\/(?:teacher-os|dashboard|student-dashboard|admin-dashboard)\.html$/i
    .test(window.location.pathname);
  if (privateRoute) return;

  'use strict';

  // Reuse the site's existing GA4 property; initialise it only on pages that
  // do not already include the standard Google tag snippet.
  if (typeof window.gtag !== 'function') {
    window.dataLayer = window.dataLayer || [];
    window.gtag = function () { window.dataLayer.push(arguments); };
    window.gtag('js', new Date());
    window.gtag('config', 'G-57V6ZXCDK8');
    const analyticsScript = document.createElement('script');
    analyticsScript.async = true;
    analyticsScript.src = 'https://www.googletagmanager.com/gtag/js?id=G-57V6ZXCDK8';
    document.head.appendChild(analyticsScript);
  }

  const startedAt = performance.now();
  const health = {
    js_errors: 0,
    promise_rejections: 0,
    long_tasks: 0
  };
  const sent = new Set();

  function send(name, params = {}) {
    if (typeof window.gtag !== 'function') return;
    window.gtag('event', name, {
      event_category: 'MXT Lab health',
      non_interaction: true,
      ...params
    });
  }

  function reportMetric(name, value, extra = {}) {
    if (!Number.isFinite(value) || sent.has(name)) return;
    sent.add(name);
    send('mxt_web_vital', {
      metric_name: name,
      metric_value: Math.round(value * 100) / 100,
      ...extra
    });
  }

  function observe(type, callback, options = {}) {
    if (!('PerformanceObserver' in window)) return null;
    try {
      const observer = new PerformanceObserver(list => callback(list.getEntries()));
      observer.observe({ type, buffered: true, ...options });
      return observer;
    } catch (_) {
      return null;
    }
  }

  // Largest Contentful Paint: final value is reported when the page is hidden.
  let latestLcp = 0;
  const lcpObserver = observe('largest-contentful-paint', entries => {
    for (const entry of entries) latestLcp = entry.startTime;
  });

  // Cumulative Layout Shift: ignore shifts caused by recent user input.
  let clsValue = 0;
  let clsSessionValue = 0;
  let clsSessionStart = 0;
  let clsLastShift = 0;
  observe('layout-shift', entries => {
    for (const entry of entries) {
      if (entry.hadRecentInput) continue;
      const startsNewSession = !clsSessionStart ||
        entry.startTime - clsLastShift > 1000 ||
        entry.startTime - clsSessionStart > 5000;
      if (startsNewSession) {
        clsSessionValue = entry.value;
        clsSessionStart = entry.startTime;
      } else {
        clsSessionValue += entry.value;
      }
      clsLastShift = entry.startTime;
      clsValue = Math.max(clsValue, clsSessionValue);
    }
  });

  // Interaction to Next Paint approximation: track the longest interaction.
  // This is deliberately labelled max interaction latency, not official INP.
  let maxInteraction = 0;
  observe('event', entries => {
    for (const entry of entries) {
      if (entry.interactionId && entry.duration > maxInteraction) {
        maxInteraction = entry.duration;
      }
    }
  }, { durationThreshold: 40 });

  observe('longtask', entries => {
    health.long_tasks += entries.length;
  });

  observe('paint', entries => {
    for (const entry of entries) {
      if (entry.name === 'first-contentful-paint') {
        reportMetric('fcp_ms', entry.startTime);
      }
    }
  });

  function reportNavigationTiming() {
    const nav = performance.getEntriesByType('navigation')[0];
    if (!nav) return;
    reportMetric('ttfb_ms', nav.responseStart - nav.requestStart);
    reportMetric('dom_content_loaded_ms', nav.domContentLoadedEventEnd);
    reportMetric('load_ms', nav.loadEventEnd);
  }

  window.addEventListener('error', () => {
    health.js_errors += 1;
  });

  window.addEventListener('unhandledrejection', () => {
    health.promise_rejections += 1;
  });

  let pageHealthReported = false;
  function reportPageHealth() {
    if (pageHealthReported) return;
    pageHealthReported = true;
    if (lcpObserver) lcpObserver.disconnect();
    if (latestLcp > 0) reportMetric('lcp_ms', latestLcp);
    reportMetric('cls', clsValue);
    reportMetric('max_interaction_latency_ms', maxInteraction);
    reportNavigationTiming();

    const elapsed = Math.round(performance.now() - startedAt);
    send('mxt_runtime_health', {
      js_error_count: health.js_errors,
      promise_rejection_count: health.promise_rejections,
      long_task_count: health.long_tasks,
      page_lifetime_ms: elapsed
    });
  }

  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') reportPageHealth();
  });
  window.addEventListener('pagehide', reportPageHealth, { once: true });

  // The site uses client-side page navigation. Record page names, not URLs.
  function trackCurrentPage() {
    const active = document.querySelector('.page.active');
    const pathParts = window.location.pathname.split('/').filter(Boolean);
    const routeName = pathParts.length
      ? pathParts.slice(-2).join('_').replace(/\.html$/i, '')
      : 'home';
    const pageName = active && active.id
      ? active.id.replace(/^page-/, '').slice(0, 40)
      : routeName.slice(0, 40);
    send('mxt_virtual_page_view', { page_name: pageName });
  }

  if (typeof window.nav === 'function') {
    const originalNav = window.nav;
    window.nav = function trackedNav(page, ...args) {
      const result = originalNav.call(this, page, ...args);
      window.setTimeout(trackCurrentPage, 220);
      return result;
    };
  }

})();
