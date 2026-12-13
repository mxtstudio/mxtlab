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
      ? pathParts.slice(-2).join('_').replace(/\\.html$/i, '')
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

  trackCurrentPage();
})();
