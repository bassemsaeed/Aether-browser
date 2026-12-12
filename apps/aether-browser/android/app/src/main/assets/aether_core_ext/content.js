'use strict';

/**
 * Aether Core Content Script (lean document_start entry):
 * - Reader Mode (reader.js) and Element Zapper (zapper.js) are lazy-injected on demand.
 * - Static cosmetic ad-blocking CSS is registered via browser.contentScripts.register()
 *   with clean fallback here if registration is unavailable.
 * - Zero forced synchronous layouts on DOMContentLoaded; deduplicated & idle-scheduled pageMeta.
 */
(function () {
  if (window.__aetherCoreInjected) return;
  window.__aetherCoreInjected = true;

  let currentConfig = {
    adBlockEnabled: true,
    cosmeticAdBlock: true,
    staticCosmeticRegistered: false,
    allowlisted: false,
    allowlistedHosts: null,
    customCosmeticSelectors: [],
    customCosmeticRules: null,
    forceDarkGlobal: false,
    forceDarkSite: null,
    forceDarkSites: null,
    zappedSelectors: [],
    boost: null,
    boosts: null,
    userscripts: []
  };

  const executedScripts = new Set();
  const injectedUserCssIds = new Set();
  let lastReportedMetaKey = '';
  let metaIdleScheduled = false;
  let forceDarkApplied = false;

  const FALLBACK_COSMETIC_CSS = `
    ins.adsbygoogle,
    iframe[id^="google_ads_iframe"],
    div[id^="div-gpt-ad"],
    div[data-ad-unit],
    div[data-ad-slot],
    [data-testid="placementTracking"],
    .ad-banner,
    .ad-slot,
    .OUTBRAIN,
    #taboola-below-article-thumbnails,
    div[id^="taboola-"] {
      display: none !important;
      visibility: hidden !important;
      height: 0 !important;
      min-height: 0 !important;
      pointer-events: none !important;
    }
  `;

  // Counter-invert media elements (including <video>) so Force Dark never renders negative colors.
  const FORCE_DARK_CSS = `
    html[data-aether-dark="1"]:not([data-aether-reader="1"]) {
      filter: invert(0.92) hue-rotate(180deg) !important;
      background-color: #101216 !important;
      color-scheme: dark !important;
    }
    html[data-aether-dark="1"]:not([data-aether-reader="1"]) img,
    html[data-aether-dark="1"]:not([data-aether-reader="1"]) picture,
    html[data-aether-dark="1"]:not([data-aether-reader="1"]) video,
    html[data-aether-dark="1"]:not([data-aether-reader="1"]) canvas,
    html[data-aether-dark="1"]:not([data-aether-reader="1"]) iframe,
    html[data-aether-dark="1"]:not([data-aether-reader="1"]) #aether-zapper-bar {
      filter: invert(1) hue-rotate(180deg) !important;
    }
  `;

  function hostKey() {
    return (location.hostname || '').toLowerCase().replace(/^www\./, '');
  }

  function setStyleText(id, css) {
    let el = document.getElementById(id);
    if (!css) {
      if (el) el.remove();
      return;
    }
    if (!el) {
      el = document.createElement('style');
      el.id = id;
      el.textContent = css;
      (document.head || document.documentElement).appendChild(el);
    } else if (el.textContent !== css) {
      el.textContent = css;
    }
  }

  function isAllowlisted() {
    if (typeof currentConfig.allowlisted === 'boolean' && !Array.isArray(currentConfig.allowlistedHosts)) {
      return currentConfig.allowlisted;
    }
    if (Array.isArray(currentConfig.allowlistedHosts)) {
      const h = hostKey();
      const raw = (location.hostname || '').toLowerCase();
      return currentConfig.allowlistedHosts.some((entry) => {
        const e = String(entry).toLowerCase().replace(/^www\./, '');
        return e === h || e === raw || h.endsWith('.' + e);
      });
    }
    return Boolean(currentConfig.allowlisted);
  }

  function getForceDarkSiteOverride() {
    if (currentConfig.forceDarkSite === true || currentConfig.forceDarkSite === false) {
      return currentConfig.forceDarkSite;
    }
    const map = currentConfig.forceDarkSites;
    if (map && typeof map === 'object') {
      const rawHost = (location.hostname || '').toLowerCase();
      const cleanHost = rawHost.replace(/^www\./, '');
      if (Object.prototype.hasOwnProperty.call(map, cleanHost)) return Boolean(map[cleanHost]);
      if (Object.prototype.hasOwnProperty.call(map, rawHost)) return Boolean(map[rawHost]);
    }
    return null;
  }

  function getHostZappedSelectors() {
    if (Array.isArray(currentConfig.zappedSelectors)) {
      return currentConfig.zappedSelectors;
    }
    if (currentConfig.zappedSelectors && typeof currentConfig.zappedSelectors === 'object') {
      return currentConfig.zappedSelectors[hostKey()] || [];
    }
    return [];
  }

  function getHostBoost() {
    if (currentConfig.boost && typeof currentConfig.boost === 'object') {
      return currentConfig.boost;
    }
    if (currentConfig.boosts && typeof currentConfig.boosts === 'object') {
      return currentConfig.boosts[hostKey()] || null;
    }
    return null;
  }

  function getHostCustomCosmeticSelectors() {
    if (Array.isArray(currentConfig.customCosmeticSelectors)) {
      return currentConfig.customCosmeticSelectors;
    }
    if (Array.isArray(currentConfig.customCosmeticRules)) {
      const h = hostKey();
      const out = [];
      for (const rule of currentConfig.customCosmeticRules) {
        if (rule && (rule.host === '*' || h === rule.host || h.endsWith('.' + rule.host))) {
          out.push(rule.selector);
        }
      }
      return out;
    }
    return [];
  }

  function matchesPattern(pattern, url) {
    if (!pattern || !url || pattern.length > 256) return false;
    const trimmed = pattern.trim().replace(/\*+/g, '*');
    if (trimmed === '*' || trimmed === '<all_urls>' || trimmed === '*://*/*') {
      return true;
    }
    if (!trimmed.includes('*') && !trimmed.includes('://')) {
      const h = (location.hostname || '').toLowerCase();
      const target = trimmed.toLowerCase();
      return h === target || h.endsWith('.' + target);
    }
    if ((trimmed.match(/\*/g) || []).length > 8) return false;
    const escaped = trimmed
      .replace(/[.+?^${}()|[\]\\]/g, '\\$&')
      .replace(/\\\*\\\./g, '(?:[^/]+\\.)?')
      .replace(/\*/g, '.*');
    try {
      return new RegExp('^' + escaped + '$', 'i').test(url);
    } catch (_) {
      return false;
    }
  }

  function isSafeCssSelector(sel) {
    return typeof sel === 'string' &&
      sel.length > 0 &&
      sel.length <= 512 &&
      !sel.toLowerCase().includes('</style');
  }

  // --- Smart Force Dark ---
  function isPageAlreadyDark() {
    const hadAttr = document.documentElement.getAttribute('data-aether-dark') === '1';
    try {
      // Zero-layout fast path: check <meta name="color-scheme" content="dark"> first
      const csMeta = document.querySelector('meta[name="color-scheme"]');
      if (csMeta) {
        const content = (csMeta.getAttribute('content') || '').toLowerCase();
        if (content.includes('dark') && !content.includes('light')) return true;
      }
      // Temporarily strip our own attribute so we never measure our injected #101216 / dark color-scheme!
      if (hadAttr) {
        document.documentElement.removeAttribute('data-aether-dark');
      }
      const checkEl = (el) => {
        if (!el) return null;
        const bg = getComputedStyle(el).backgroundColor;
        const m = bg && bg.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?\)/);
        if (!m) return null;
        const a = m[4] !== undefined ? parseFloat(m[4]) : 1;
        if (a < 0.25) return null;
        const lum = (0.2126 * +m[1] + 0.7152 * +m[2] + 0.0722 * +m[3]) / 255;
        return lum < 0.32;
      };
      const b = checkEl(document.body);
      if (b !== null) return b;
      const h = checkEl(document.documentElement);
      if (h !== null) return h;
      const cs = getComputedStyle(document.documentElement).colorScheme;
      if (cs && cs.includes('dark') && !cs.includes('light')) return true;
    } catch (_) {
    } finally {
      if (hadAttr && forceDarkApplied) {
        document.documentElement.setAttribute('data-aether-dark', '1');
      }
    }
    return false;
  }

  function applyForceDark() {
    const siteOverride = getForceDarkSiteOverride();
    const enabled = siteOverride !== null ? siteOverride : Boolean(currentConfig.forceDarkGlobal);

    if (!enabled || (document.body && siteOverride !== true && isPageAlreadyDark())) {
      setStyleText('aether-force-dark-style', '');
      document.documentElement.removeAttribute('data-aether-dark');
      forceDarkApplied = false;
      return;
    }

    document.documentElement.setAttribute('data-aether-dark', '1');
    setStyleText('aether-force-dark-style', FORCE_DARK_CSS);
    forceDarkApplied = true;
  }

  // --- Cosmetic Ad Blocker + Custom Cosmetic Rules ---
  function applyCosmeticAdBlock() {
    if (!currentConfig.adBlockEnabled || !currentConfig.cosmeticAdBlock || isAllowlisted()) {
      setStyleText('aether-cosmetic-adblock', '');
      return;
    }

    const extraSelectors = getHostCustomCosmeticSelectors().filter(isSafeCssSelector);
    const needBaseFallback = !currentConfig.staticCosmeticRegistered;
    if (!needBaseFallback && extraSelectors.length === 0) {
      setStyleText('aether-cosmetic-adblock', '');
      return;
    }

    const baseCss = needBaseFallback ? FALLBACK_COSMETIC_CSS : '';
    const customCss = extraSelectors.length > 0
      ? `\n${extraSelectors.join(',\n')} { display: none !important; }`
      : '';
    setStyleText('aether-cosmetic-adblock', baseCss + customCss);
  }

  // --- Zapped Elements (Zen Boosts Element Zapper) ---
  function applyZappedElements() {
    const selectors = getHostZappedSelectors().filter(isSafeCssSelector);
    if (!selectors.length) {
      setStyleText('aether-zapped-style', '');
      return;
    }
    const css = selectors.map((s) => `${s} { display: none !important; }`).join('\n');
    setStyleText('aether-zapped-style', css);
  }

  // Exposed in the shared extension content-script sandbox for lazy-loaded zapper.js
  window.__aetherAddZappedSelector = function (selector) {
    if (!selector) return;
    if (!Array.isArray(currentConfig.zappedSelectors)) {
      const h = hostKey();
      currentConfig.zappedSelectors = Array.isArray(currentConfig.zappedSelectors && currentConfig.zappedSelectors[h])
        ? currentConfig.zappedSelectors[h].slice()
        : [];
    }
    if (!currentConfig.zappedSelectors.includes(selector)) {
      currentConfig.zappedSelectors.push(selector);
      applyZappedElements();
    }
  };

  // --- Zen Boosts (Per-Site Visual Customization) ---
  function applyBoost() {
    const boost = getHostBoost();
    if (!boost || !boost.enabled) {
      setStyleText('aether-zen-boost', '');
      return;
    }
    const rules = [];
    if (boost.fontFamily && boost.fontFamily !== 'default') {
      rules.push(`body, p, div, span, li, a, h1, h2, h3 { font-family: ${boost.fontFamily} !important; }`);
    }
    if (typeof boost.fontScale === 'number' && boost.fontScale !== 100) {
      rules.push(`html { font-size: ${boost.fontScale}% !important; }`);
    }
    const filters = [];
    if (typeof boost.brightness === 'number' && boost.brightness !== 100) {
      filters.push(`brightness(${boost.brightness}%)`);
    }
    if (typeof boost.contrast === 'number' && boost.contrast !== 100) {
      filters.push(`contrast(${boost.contrast}%)`);
    }
    if (filters.length) {
      rules.push(`body { filter: ${filters.join(' ')} !important; }`);
    }
    if (boost.customCss) rules.push(boost.customCss);

    setStyleText('aether-zen-boost', rules.join('\n'));
  }

  // --- Userscripts & Per-Site CSS ---
  function applyUserscripts(phase) {
    const scripts = Array.isArray(currentConfig.userscripts) ? currentConfig.userscripts : [];
    if (scripts.length === 0 && injectedUserCssIds.size === 0) return;

    const url = location.href;
    const activeIds = new Set();

    for (const s of scripts) {
      if (!s || !s.enabled) continue;
      if (s.matchPattern && !matchesPattern(s.matchPattern, url)) continue;
      activeIds.add(s.id);

      const cssId = 'aether-user-css-' + s.id;
      let cssEl = document.getElementById(cssId);
      if (s.css && s.css.trim().length > 0) {
        if (!cssEl) {
          cssEl = document.createElement('style');
          cssEl.id = cssId;
          cssEl.setAttribute('data-aether-user-css', s.id);
          cssEl.textContent = s.css;
          (document.head || document.documentElement).appendChild(cssEl);
        } else if (cssEl.textContent !== s.css) {
          cssEl.textContent = s.css;
        }
        injectedUserCssIds.add(s.id);
      } else if (cssEl) {
        cssEl.remove();
        injectedUserCssIds.delete(s.id);
      }

      const runAt = s.runAt || 'document_end';
      const shouldRunNow =
        (runAt === 'document_start' && (phase === 'start' || phase === 'end')) ||
        (runAt !== 'document_start' && phase === 'end');

      if (shouldRunNow && s.js && s.js.trim().length > 0) {
        const execKey = s.id + ':' + s.js.length + ':' + s.js.slice(0, 64) + ':' + s.js.slice(-64);
        if (!executedScripts.has(execKey)) {
          executedScripts.add(execKey);
          try {
            new Function(s.js)();
          } catch (err) {
            console.warn('[Aether Userscript]', s.name, err);
          }
        }
      }
    }

    if (injectedUserCssIds.size > 0) {
      for (const id of Array.from(injectedUserCssIds)) {
        if (!activeIds.has(id)) {
          const el = document.getElementById('aether-user-css-' + id);
          if (el) el.remove();
          injectedUserCssIds.delete(id);
        }
      }
    }
  }

  // --- Page Metadata & Seamless Top Status Bar Color (Zero Forced Layouts on DCL) ---
  function parseColorToHex(colorStr) {
    if (!colorStr) return '';
    const s = String(colorStr).trim();
    if (/^#[0-9a-f]{6}$/i.test(s)) return s.toLowerCase();
    if (/^#[0-9a-f]{3}$/i.test(s)) {
      return ('#' + s[1] + s[1] + s[2] + s[2] + s[3] + s[3]).toLowerCase();
    }
    const m = s.match(/^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([\d.]+))?\s*\)$/i);
    if (!m) return '';
    const alpha = m[4] !== undefined ? parseFloat(m[4]) : 1;
    if (alpha < 0.78) return '';
    const hex = (n) => Math.max(0, Math.min(255, parseInt(n, 10))).toString(16).padStart(2, '0');
    return '#' + hex(m[1]) + hex(m[2]) + hex(m[3]);
  }

  function extractMetaThemeColor() {
    if (document.documentElement.getAttribute('data-aether-dark') === '1') {
      return '#101216';
    }
    try {
      const metas = document.querySelectorAll('meta[name="theme-color"]');
      for (let i = 0; i < metas.length; i++) {
        const meta = metas[i];
        const media = meta.getAttribute('media');
        if (media && window.matchMedia && !window.matchMedia(media).matches) continue;
        const hex = parseColorToHex(meta.getAttribute('content'));
        if (hex) return hex;
      }
    } catch (_) {}
    return '';
  }

  function extractComputedTopBarColor() {
    const metaColor = extractMetaThemeColor();
    if (metaColor) return metaColor;
    try {
      const probeX = Math.max(8, Math.floor((window.innerWidth || 360) / 2));
      let el = document.elementFromPoint ? document.elementFromPoint(probeX, 4) : null;
      let steps = 0;
      while (el && steps < 10) {
        const hex = parseColorToHex(getComputedStyle(el).backgroundColor);
        if (hex) return hex;
        el = el.parentElement;
        steps++;
      }
      for (const root of [document.body, document.documentElement]) {
        if (!root) continue;
        const hex = parseColorToHex(getComputedStyle(root).backgroundColor);
        if (hex) return hex;
      }
    } catch (_) {}
    return '#ffffff';
  }

  function extractFaviconUrl() {
    for (const sel of [
      'link[rel="apple-touch-icon"]',
      'link[rel="icon"][sizes="192x192"]',
      'link[rel="icon"]',
      'link[rel="shortcut icon"]'
    ]) {
      const el = document.querySelector(sel);
      if (el && el.href) return el.href;
    }
    if (location.origin && location.origin.startsWith('http')) {
      return location.origin + '/favicon.ico';
    }
    return '';
  }

  function sendPageMetaIfChanged(themeColor) {
    try {
      const faviconUrl = extractFaviconUrl();
      const key = `${location.href}|${faviconUrl}|${themeColor}`;
      if (key === lastReportedMetaKey) return;
      lastReportedMetaKey = key;
      browser.runtime.sendMessage({
        type: 'pageMeta',
        url: location.href,
        faviconUrl,
        themeColor
      }).catch(() => {});
    } catch (_) {}
  }

  function scheduleIdlePageMeta() {
    if (metaIdleScheduled) return;
    metaIdleScheduled = true;
    const run = () => {
      metaIdleScheduled = false;
      sendPageMetaIfChanged(extractComputedTopBarColor());
    };
    if (typeof window.requestIdleCallback === 'function') {
      window.requestIdleCallback(run, { timeout: 1200 });
    } else if (typeof window.requestAnimationFrame === 'function') {
      window.requestAnimationFrame(() => setTimeout(run, 0));
    } else {
      setTimeout(run, 120);
    }
  }

  function reportPageMeta(allowLayoutFallback) {
    const metaColor = extractMetaThemeColor();
    if (metaColor) {
      sendPageMetaIfChanged(metaColor);
      return;
    }
    if (allowLayoutFallback) {
      scheduleIdlePageMeta();
    }
  }

  function applyAll(phase) {
    applyForceDark();
    applyCosmeticAdBlock();
    applyZappedElements();
    applyBoost();
    applyUserscripts(phase);
  }

  browser.runtime.onMessage.addListener((message, sender) => {
    if (!message || typeof message !== 'object') return;
    if (sender && sender.id && browser.runtime && browser.runtime.id && sender.id !== browser.runtime.id) {
      return;
    }
    if (message.type === 'configUpdate' && message.config) {
      const prevDark = forceDarkApplied;
      currentConfig = message.config;
      applyAll(document.readyState === 'loading' ? 'start' : 'end');
      if (forceDarkApplied !== prevDark) {
        reportPageMeta(true);
      }
    } else if (message.type === 'evalJs' && typeof message.code === 'string') {
      try { new Function(message.code)(); } catch (_) {}
    }
  });

  browser.runtime.sendMessage({ type: 'getConfig' }).then((resp) => {
    if (resp && resp.config) {
      const prevDark = forceDarkApplied;
      currentConfig = resp.config;
      applyAll(document.readyState === 'loading' ? 'start' : 'end');
      if (document.readyState !== 'loading' && forceDarkApplied !== prevDark) {
        reportPageMeta(false);
      }
    }
  }).catch(() => {});

  // --- Chrome-Style Pull-to-Refresh Gesture (rAF-throttled, cached scroll-top, GPU-contained) ---
  function initPullToRefresh() {
    if (window.__aetherPtrInit || window.top !== window.self) return;
    window.__aetherPtrInit = true;

    let startY = 0;
    let startX = 0;
    let pulling = false;
    let pullDist = 0;
    let thresholdReached = false;
    let rafId = 0;
    let pendingHide = false;
    let badge = null;
    const THRESHOLD = 88;

    function isAtScrollTop(target) {
      if ((window.scrollY || document.documentElement.scrollTop || 0) > 1) return false;
      let el = target;
      let hops = 0;
      while (el && el !== document.body && el !== document.documentElement && hops < 8) {
        if (el.scrollTop > 1) return false;
        el = el.parentElement;
        hops++;
      }
      return true;
    }

    function ensureBadge() {
      if (badge) return badge;
      badge = document.createElement('div');
      badge.id = 'aether-ptr-badge';
      badge.style.cssText = [
        'position:fixed',
        'top:14px',
        'left:50%',
        'width:40px',
        'height:40px',
        'margin-left:-20px',
        'border-radius:999px',
        'background:#151924',
        'color:#fff',
        'border:1px solid rgba(255,255,255,0.18)',
        'box-shadow:0 6px 20px rgba(0,0,0,0.35)',
        'display:flex',
        'align-items:center',
        'justify-content:center',
        'font-size:20px',
        'font-weight:700',
        'pointer-events:none',
        'z-index:2147483645',
        'contain:layout style paint',
        'will-change:transform, opacity',
        'opacity:0',
        'transform:translateY(-56px) scale(0.75)',
        'transition:opacity 120ms ease'
      ].join(';');
      badge.textContent = '↻';
      (document.body || document.documentElement).appendChild(badge);
      return badge;
    }

    function flushBadgeFrame() {
      rafId = 0;
      if (pendingHide) {
        pendingHide = false;
        if (badge) {
          badge.style.opacity = '0';
          badge.style.transform = 'translateY(-56px) scale(0.75)';
        }
        if (thresholdReached) {
          thresholdReached = false;
          if (badge) badge.style.color = '#FFFFFF';
        }
        return;
      }
      if (!pulling || pullDist <= 0) return;
      const b = ensureBadge();
      const progress = Math.min(1, pullDist / THRESHOLD);
      const ty = -46 + progress * 60;
      const rot = Math.round(progress * 270);
      b.style.opacity = String(Math.min(1, progress * 1.15));
      b.style.transform = `translateY(${ty.toFixed(1)}px) scale(${(0.78 + progress * 0.24).toFixed(2)}) rotate(${rot}deg)`;
      const reached = progress >= 1;
      if (reached !== thresholdReached) {
        thresholdReached = reached;
        b.style.color = reached ? '#8C9EFF' : '#FFFFFF';
      }
    }

    function scheduleBadgeFrame() {
      if (!rafId) {
        rafId = requestAnimationFrame(flushBadgeFrame);
      }
    }

    window.addEventListener('touchstart', (e) => {
      if (
        e.touches.length !== 1 ||
        window.__aetherZapperActive ||
        document.documentElement.hasAttribute('data-aether-reader')
      ) {
        pulling = false;
        return;
      }
      if (!isAtScrollTop(e.target)) {
        pulling = false;
        return;
      }
      startY = e.touches[0].clientY;
      startX = e.touches[0].clientX;
      pullDist = 0;
      pendingHide = false;
      pulling = true;
    }, { passive: true });

    window.addEventListener('touchmove', (e) => {
      if (!pulling || e.touches.length !== 1) return;
      const dy = e.touches[0].clientY - startY;
      const dx = Math.abs(e.touches[0].clientX - startX);
      if (dy <= 6 || dx > dy * 0.75) {
        if (pullDist > 0) {
          pullDist = 0;
          pendingHide = true;
          scheduleBadgeFrame();
        }
        if (dy < 0 || dx > 28) pulling = false;
        return;
      }
      pullDist = Math.min(140, dy);
      pendingHide = false;
      scheduleBadgeFrame();
    }, { passive: true });

    const cancelPull = () => {
      if (!pulling) return;
      pulling = false;
      pullDist = 0;
      pendingHide = true;
      scheduleBadgeFrame();
    };

    const finishPull = () => {
      if (!pulling) return;
      const triggered = pullDist >= THRESHOLD;
      pulling = false;
      pullDist = 0;
      pendingHide = true;
      scheduleBadgeFrame();
      if (triggered) {
        browser.runtime.sendMessage({ type: 'pullToRefresh' }).catch(() => {
          location.reload();
        });
      }
    };

    window.addEventListener('touchend', finishPull, { passive: true });
    window.addEventListener('touchcancel', cancelPull, { passive: true });
  }

  // Run at most once at DCL (meta-only, zero layout flush) + once post-load idle fallback if needed.
  const onReady = () => {
    applyAll('end');
    reportPageMeta(false);
    initPullToRefresh();
  };

  window.addEventListener('load', () => {
    reportPageMeta(true);
  }, { once: true });

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', onReady, { once: true });
  } else {
    onReady();
  }
})();
