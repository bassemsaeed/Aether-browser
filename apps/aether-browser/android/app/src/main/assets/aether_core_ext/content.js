'use strict';

(function () {
  if (window.__aetherCoreInjected) return;
  window.__aetherCoreInjected = true;

  let currentConfig = {
    adBlockEnabled: true,
    cosmeticAdBlock: true,
    allowlistedHosts: [],
    customCosmeticRules: [],
    forceDarkGlobal: false,
    forceDarkSites: {},
    zappedSelectors: {},
    boosts: {},
    userscripts: []
  };

  const executedScripts = new Set();
  let readerTheme = 'dark';
  let readerFontSize = 18;
  let zapperActive = false;
  let zapperHighlight = null;
  let zapperBar = null;

  function hostKey() {
    return (location.hostname || '').toLowerCase().replace(/^www\./, '');
  }

  function isAllowlisted() {
    const h = hostKey();
    const raw = (location.hostname || '').toLowerCase();
    return (currentConfig.allowlistedHosts || []).some((entry) => {
      const e = String(entry).toLowerCase().replace(/^www\./, '');
      return e === h || e === raw;
    });
  }

  function matchesPattern(pattern, url) {
    if (!pattern || !url) return false;
    const trimmed = pattern.trim();
    if (trimmed === '*' || trimmed === '<all_urls>' || trimmed === '*://*/*') {
      return true;
    }
    if (!trimmed.includes('*') && !trimmed.includes('://')) {
      try {
        const host = new URL(url).hostname.toLowerCase();
        const target = trimmed.toLowerCase();
        return host === target || host.endsWith('.' + target);
      } catch (_) {
        return url.toLowerCase().includes(trimmed.toLowerCase());
      }
    }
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

  // --- Smart Force Dark ---
  function isPageAlreadyDark() {
    try {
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
    } catch (_) {}
    return false;
  }

  function applyForceDark() {
    const rawHost = (location.hostname || '').toLowerCase();
    const cleanHost = rawHost.replace(/^www\./, '');
    const map = currentConfig.forceDarkSites || {};
    const siteOverride = Object.prototype.hasOwnProperty.call(map, cleanHost)
      ? map[cleanHost]
      : (Object.prototype.hasOwnProperty.call(map, rawHost) ? map[rawHost] : null);
    const enabled = siteOverride !== null ? Boolean(siteOverride) : Boolean(currentConfig.forceDarkGlobal);

    let styleEl = document.getElementById('aether-force-dark-style');
    if (!enabled || (document.body && siteOverride !== true && isPageAlreadyDark())) {
      if (styleEl) styleEl.remove();
      document.documentElement.removeAttribute('data-aether-dark');
      return;
    }

    document.documentElement.setAttribute('data-aether-dark', '1');
    if (!styleEl) {
      styleEl = document.createElement('style');
      styleEl.id = 'aether-force-dark-style';
      styleEl.textContent = `
        html[data-aether-dark="1"]:not([data-aether-reader="1"]) {
          filter: invert(0.92) hue-rotate(180deg) !important;
          background-color: #101216 !important;
        }
        html[data-aether-dark="1"]:not([data-aether-reader="1"]) img,
        html[data-aether-dark="1"]:not([data-aether-reader="1"]) picture,
        html[data-aether-dark="1"]:not([data-aether-reader="1"]) video,
        html[data-aether-dark="1"]:not([data-aether-reader="1"]) canvas,
        html[data-aether-dark="1"]:not([data-aether-reader="1"]) iframe,
        html[data-aether-dark="1"]:not([data-aether-reader="1"]) [style*="background-image"],
        html[data-aether-dark="1"]:not([data-aether-reader="1"]) #aether-zapper-bar {
          filter: invert(1) hue-rotate(180deg) !important;
        }
      `;
      (document.head || document.documentElement).appendChild(styleEl);
    }
  }

  // --- Cosmetic Ad Blocker + Custom Cosmetic Rules ---
  function applyCosmeticAdBlock() {
    let styleEl = document.getElementById('aether-cosmetic-adblock');
    if (!currentConfig.adBlockEnabled || !currentConfig.cosmeticAdBlock || isAllowlisted()) {
      if (styleEl) styleEl.remove();
      return;
    }

    const h = hostKey();
    const extraSelectors = [];
    for (const rule of (currentConfig.customCosmeticRules || [])) {
      if (rule.host === '*' || h === rule.host || h.endsWith('.' + rule.host)) {
        extraSelectors.push(rule.selector);
      }
    }

    const baseCss = `
      ins.adsbygoogle,
      iframe[src*="doubleclick.net"],
      iframe[src*="googlesyndication.com"],
      iframe[id^="google_ads_iframe"],
      div[id^="div-gpt-ad"],
      div[class*="ad-banner"],
      div[class*="ad-slot"],
      div[data-ad-unit],
      aside[class*="sponsored"],
      [data-testid="placementTracking"],
      .OUTBRAIN,
      #taboola-below-article-thumbnails,
      div[id^="taboola-"],
      ytm-promoted-sparkles-web-renderer,
      ytm-promoted-video-renderer,
      ytd-ad-slot-renderer,
      ytd-promoted-sparkles-web-renderer,
      #player-ads,
      .ytp-ad-overlay-container,
      .ytp-ad-message-container {
        display: none !important;
        visibility: hidden !important;
        height: 0 !important;
        min-height: 0 !important;
        pointer-events: none !important;
      }
    `;
    const customCss = extraSelectors.length > 0
      ? `\n${extraSelectors.join(',\n')} { display: none !important; }`
      : '';

    if (!styleEl) {
      styleEl = document.createElement('style');
      styleEl.id = 'aether-cosmetic-adblock';
      (document.head || document.documentElement).appendChild(styleEl);
    }
    styleEl.textContent = baseCss + customCss;
  }

  // YouTube ad guard is handled exclusively by youtube_enhance.js to avoid duplicate mute races.
  function initYoutubeAdGuard() {}

  // --- Zapped Elements (Zen Boosts Element Zapper) ---
  function applyZappedElements() {
    const h = hostKey();
    const selectors = (currentConfig.zappedSelectors && currentConfig.zappedSelectors[h]) || [];
    let styleEl = document.getElementById('aether-zapped-style');
    if (!selectors.length) {
      if (styleEl) styleEl.remove();
      return;
    }
    if (!styleEl) {
      styleEl = document.createElement('style');
      styleEl.id = 'aether-zapped-style';
      (document.head || document.documentElement).appendChild(styleEl);
    }
    styleEl.textContent = selectors.map((s) => `${s} { display: none !important; }`).join('\n');
  }

  function computeSelector(el) {
    if (!el || el.nodeType !== 1) return '';
    if (el.id && /^[A-Za-z_][\w-]*$/.test(el.id)) {
      return '#' + CSS.escape(el.id);
    }
    const parts = [];
    let cur = el;
    let depth = 0;
    while (cur && cur.nodeType === 1 && cur !== document.body && depth < 4) {
      let part = cur.tagName.toLowerCase();
      if (cur.classList && cur.classList.length > 0) {
        const cls = Array.from(cur.classList)
          .filter((c) => c.length < 36 && !/^\d/.test(c))
          .slice(0, 2);
        if (cls.length) part += '.' + cls.map((c) => CSS.escape(c)).join('.');
      }
      parts.unshift(part);
      cur = cur.parentElement;
      depth++;
    }
    return parts.join(' > ');
  }

  function onZapperTouch(e) {
    if (!zapperActive) return;
    if (zapperBar && zapperBar.contains(e.target)) return;
    e.preventDefault();
    e.stopPropagation();

    const target = e.target;
    if (!target || target === document.body || target === document.documentElement) return;
    const selector = computeSelector(target);
    if (!selector) return;

    const h = hostKey();
    if (!currentConfig.zappedSelectors[h]) currentConfig.zappedSelectors[h] = [];
    if (!currentConfig.zappedSelectors[h].includes(selector)) {
      currentConfig.zappedSelectors[h].push(selector);
      applyZappedElements();
      browser.runtime.sendMessage({
        type: 'elementZapped',
        host: h,
        selector
      }).catch(() => {});
    }
  }

  function toggleZapperMode() {
    zapperActive = !zapperActive;
    if (!zapperActive) {
      document.removeEventListener('click', onZapperTouch, true);
      if (zapperBar) {
        zapperBar.remove();
        zapperBar = null;
      }
      if (zapperHighlight) {
        zapperHighlight.remove();
        zapperHighlight = null;
      }
      browser.runtime.sendMessage({ type: 'zapperState', active: false }).catch(() => {});
      return;
    }

    document.addEventListener('click', onZapperTouch, true);
    zapperBar = document.createElement('div');
    zapperBar.id = 'aether-zapper-bar';
    zapperBar.style.cssText = `
      position: fixed; top: 12px; left: 16px; right: 16px; z-index: 2147483647;
      background: #171923; color: #F1F5F9; border: 1px solid #818CF8;
      border-radius: 16px; padding: 10px 14px; display: flex; align-items: center;
      justify-content: space-between; font-family: system-ui, sans-serif;
      font-size: 13px; box-shadow: 0 12px 32px rgba(0,0,0,0.45);
    `;
    zapperBar.innerHTML = '<span><strong>Element Zapper:</strong> Tap any element to hide it permanently</span>';
    const doneBtn = document.createElement('button');
    doneBtn.textContent = 'Done';
    doneBtn.style.cssText = `
      background: #818CF8; color: #fff; border: none; border-radius: 10px;
      padding: 6px 12px; font-weight: 700; font-size: 12px; margin-left: 10px;
    `;
    doneBtn.onclick = (ev) => {
      ev.stopPropagation();
      toggleZapperMode();
    };
    zapperBar.appendChild(doneBtn);
    document.documentElement.appendChild(zapperBar);
    browser.runtime.sendMessage({ type: 'zapperState', active: true }).catch(() => {});
  }

  // --- Zen Boosts (Per-Site Visual Customization) ---
  function applyBoost() {
    const h = hostKey();
    const boost = currentConfig.boosts && currentConfig.boosts[h];
    let styleEl = document.getElementById('aether-zen-boost');
    if (!boost || !boost.enabled) {
      if (styleEl) styleEl.remove();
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

    if (!styleEl) {
      styleEl = document.createElement('style');
      styleEl.id = 'aether-zen-boost';
      (document.head || document.documentElement).appendChild(styleEl);
    }
    styleEl.textContent = rules.join('\n');
  }

  // --- Userscripts & Per-Site CSS ---
  function applyUserscripts(phase) {
    const scripts = Array.isArray(currentConfig.userscripts) ? currentConfig.userscripts : [];
    const url = location.href;
    const activeIds = new Set();

    for (const s of scripts) {
      if (!s || !s.enabled) continue;
      if (!matchesPattern(s.matchPattern, url)) continue;
      activeIds.add(s.id);

      const cssId = 'aether-user-css-' + s.id;
      let cssEl = document.getElementById(cssId);
      if (s.css && s.css.trim().length > 0) {
        if (!cssEl) {
          cssEl = document.createElement('style');
          cssEl.id = cssId;
          cssEl.setAttribute('data-aether-user-css', s.id);
          (document.head || document.documentElement).appendChild(cssEl);
        }
        if (cssEl.textContent !== s.css) cssEl.textContent = s.css;
      } else if (cssEl) {
        cssEl.remove();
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

    document.querySelectorAll('style[data-aether-user-css]').forEach((el) => {
      if (!activeIds.has(el.getAttribute('data-aether-user-css'))) el.remove();
    });
  }

  // --- Page Metadata & Seamless Top Status Bar Color ---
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

  function extractTopBarColor() {
    if (document.documentElement.getAttribute('data-aether-dark') === '1') {
      return '#101216';
    }
    try {
      // 1. Prefer matching <meta name="theme-color">
      const metas = Array.from(document.querySelectorAll('meta[name="theme-color"]'));
      for (const meta of metas) {
        const media = meta.getAttribute('media');
        if (media && window.matchMedia && !window.matchMedia(media).matches) continue;
        const hex = parseColorToHex(meta.getAttribute('content'));
        if (hex) return hex;
      }
      // 2. Sample topmost visible element under the status bar edge
      const probeX = Math.max(8, Math.floor((window.innerWidth || 360) / 2));
      let el = document.elementFromPoint ? document.elementFromPoint(probeX, 4) : null;
      let steps = 0;
      while (el && steps < 10) {
        const bg = getComputedStyle(el).backgroundColor;
        const hex = parseColorToHex(bg);
        if (hex) return hex;
        el = el.parentElement;
        steps++;
      }
      // 3. Fallback to document.body / html computed background
      for (const root of [document.body, document.documentElement]) {
        if (!root) continue;
        const hex = parseColorToHex(getComputedStyle(root).backgroundColor);
        if (hex) return hex;
      }
    } catch (_) {}
    return '#ffffff';
  }

  function reportPageMeta() {
    try {
      let faviconUrl = '';
      for (const sel of [
        'link[rel="apple-touch-icon"]',
        'link[rel="icon"][sizes="192x192"]',
        'link[rel="icon"]',
        'link[rel="shortcut icon"]'
      ]) {
        const el = document.querySelector(sel);
        if (el && el.href) {
          faviconUrl = el.href;
          break;
        }
      }
      if (!faviconUrl && location.origin && location.origin.startsWith('http')) {
        faviconUrl = location.origin + '/favicon.ico';
      }
      const themeColor = extractTopBarColor();
      browser.runtime.sendMessage({
        type: 'pageMeta',
        url: location.href,
        faviconUrl,
        themeColor
      }).catch(() => {});
    } catch (_) {}
  }

  // --- Reader Mode ---
  function extractArticle() {
    const title = (document.querySelector('article h1, main h1, h1')?.textContent || document.title || '').trim();
    const byline = (
      document.querySelector('[rel="author"], .author, .byline')?.textContent ||
      document.querySelector('meta[name="author"]')?.getAttribute('content') || ''
    ).trim();

    const semanticCandidates = [
      document.querySelector('article'),
      document.querySelector('main'),
      document.querySelector('[role="main"]')
    ].filter(Boolean);

    let bestRoot = null;
    let bestScore = 0;
    for (const c of semanticCandidates) {
      const len = (c.textContent || '').trim().length;
      if (len >= 280 && len > bestScore) {
        bestScore = len;
        bestRoot = c;
      }
    }
    if (!bestRoot) bestRoot = document.body;

    const blocks = [];
    let words = 0;
    bestRoot.querySelectorAll('h1, h2, h3, h4, p, blockquote, pre, figure img').forEach((node) => {
      const tag = node.tagName.toLowerCase();
      if (node.closest('nav, header, footer, aside, .comments, #comments')) return;
      if (tag === 'img') {
        const src = node.currentSrc || node.src;
        if (src && (node.naturalWidth === 0 || node.naturalWidth > 180)) {
          blocks.push({ tag: 'img', src, alt: node.alt || '' });
        }
        return;
      }
      const text = (node.textContent || '').replace(/\s+/g, ' ').trim();
      if (text.length < 2 || (tag === 'p' && text.length < 25) || (tag === 'h1' && text === title)) return;
      words += text.split(/\s+/).length;
      blocks.push({ tag, text });
    });

    return { title: title || location.hostname, byline, host: location.hostname, readMinutes: Math.max(1, Math.round(words / 220)), blocks };
  }

  function applyReaderStyles(overlay) {
    const themes = {
      light: { bg: '#FAF9F6', fg: '#1D1E22', muted: '#60646C', border: '#E4E2DC', code: '#F0EFEA' },
      sepia: { bg: '#F4ECD8', fg: '#3B2F23', muted: '#7A6753', border: '#DFD2B7', code: '#EAE0C9' },
      dark: { bg: '#13151A', fg: '#E6E8EE', muted: '#98A0B0', border: '#262A34', code: '#1C2029' },
      oled: { bg: '#000000', fg: '#E6E8EE', muted: '#8E94A0', border: '#1E2028', code: '#121318' }
    };
    const t = themes[readerTheme] || themes.dark;
    overlay.style.background = t.bg;
    overlay.style.color = t.fg;
    overlay.style.setProperty('--r-fg', t.fg);
    overlay.style.setProperty('--r-muted', t.muted);
    overlay.style.setProperty('--r-border', t.border);
    overlay.style.setProperty('--r-code', t.code);
    overlay.style.setProperty('--r-size', readerFontSize + 'px');
  }

  function toggleReaderMode(theme, fontSize) {
    if (theme) readerTheme = theme;
    if (fontSize) readerFontSize = fontSize;

    const existing = document.getElementById('aether-reader-overlay');
    if (existing) {
      existing.remove();
      document.documentElement.removeAttribute('data-aether-reader');
      document.documentElement.style.overflow = '';
      browser.runtime.sendMessage({ type: 'readerState', active: false }).catch(() => {});
      return;
    }

    const article = extractArticle();
    const overlay = document.createElement('div');
    overlay.id = 'aether-reader-overlay';
    overlay.style.cssText = 'position:fixed;inset:0;z-index:2147483647;overflow-y:auto;-webkit-overflow-scrolling:touch;font-family:-apple-system,BlinkMacSystemFont,Georgia,serif;padding:24px 22px 110px 22px;box-sizing:border-box;';
    applyReaderStyles(overlay);

    const style = document.createElement('style');
    style.textContent = `
      #aether-reader-overlay .r-wrap{max-width:660px;margin:0 auto;}
      #aether-reader-overlay .r-bar{display:flex;align-items:center;justify-content:space-between;gap:6px;padding-bottom:14px;margin-bottom:20px;border-bottom:1px solid var(--r-border);flex-wrap:wrap;}
      #aether-reader-overlay .r-btn{background:var(--r-code);color:var(--r-fg);border:1px solid var(--r-border);border-radius:10px;padding:6px 10px;font-size:12.5px;font-weight:600;}
      #aether-reader-overlay h1{font-size:calc(var(--r-size)*1.45);line-height:1.24;margin:0 0 10px;font-weight:800;}
      #aether-reader-overlay .r-meta{font-size:13px;color:var(--r-muted);margin-bottom:24px;}
      #aether-reader-overlay .r-body{font-size:var(--r-size);line-height:1.75;}
      #aether-reader-overlay .r-body p{margin:0 0 1.05em;}
      #aether-reader-overlay .r-body blockquote{margin:1em 0;padding:10px 16px;border-left:3px solid #818CF8;background:var(--r-code);border-radius:0 10px 10px 0;}
      #aether-reader-overlay .r-body img{max-width:100%;height:auto;border-radius:12px;margin:14px 0;display:block;}
    `;
    overlay.appendChild(style);

    const wrap = document.createElement('div');
    wrap.className = 'r-wrap';
    const bar = document.createElement('div');
    bar.className = 'r-bar';
    const left = document.createElement('div');
    left.style.cssText = 'display:flex;gap:6px;flex-wrap:wrap;';

    const mkBtn = (txt, fn) => {
      const b = document.createElement('button');
      b.className = 'r-btn';
      b.textContent = txt;
      b.onclick = fn;
      return b;
    };
    left.appendChild(mkBtn('A-', () => { readerFontSize = Math.max(13, readerFontSize - 2); applyReaderStyles(overlay); }));
    left.appendChild(mkBtn('A+', () => { readerFontSize = Math.min(28, readerFontSize + 2); applyReaderStyles(overlay); }));
    ['light', 'sepia', 'dark', 'oled'].forEach((k) => {
      left.appendChild(mkBtn(k[0].toUpperCase() + k.slice(1), () => { readerTheme = k; applyReaderStyles(overlay); }));
    });
    bar.appendChild(left);
    bar.appendChild(mkBtn('Close', () => toggleReaderMode()));
    wrap.appendChild(bar);

    const h1 = document.createElement('h1');
    h1.textContent = article.title;
    wrap.appendChild(h1);
    const meta = document.createElement('div');
    meta.className = 'r-meta';
    meta.textContent = [article.host, article.byline, article.readMinutes + ' min read'].filter(Boolean).join(' · ');
    wrap.appendChild(meta);

    const body = document.createElement('div');
    body.className = 'r-body';
    for (const b of article.blocks) {
      if (b.tag === 'img') {
        const img = document.createElement('img');
        img.src = b.src;
        img.alt = b.alt;
        body.appendChild(img);
      } else {
        const el = document.createElement(b.tag);
        el.textContent = b.text;
        body.appendChild(el);
      }
    }
    wrap.appendChild(body);
    overlay.appendChild(wrap);
    document.documentElement.setAttribute('data-aether-reader', '1');
    document.documentElement.appendChild(overlay);
    document.documentElement.style.overflow = 'hidden';
    browser.runtime.sendMessage({ type: 'readerState', active: true }).catch(() => {});
  }

  function applyAll(phase) {
    applyForceDark();
    applyCosmeticAdBlock();
    applyZappedElements();
    applyBoost();
    applyUserscripts(phase);
  }

  browser.runtime.onMessage.addListener((message) => {
    if (!message || typeof message !== 'object') return;
    if (message.type === 'configUpdate' && message.config) {
      currentConfig = message.config;
      applyAll(document.readyState === 'loading' ? 'start' : 'end');
      setTimeout(reportPageMeta, 80);
    } else if (message.type === 'toggleReader') {
      toggleReaderMode(message.theme, message.fontSize);
    } else if (message.type === 'toggleZapper') {
      toggleZapperMode();
    } else if (message.type === 'evalJs' && typeof message.code === 'string') {
      try { new Function(message.code)(); } catch (_) {}
    }
  });

  browser.runtime.sendMessage({ type: 'getConfig' }).then((resp) => {
    if (resp && resp.config) {
      currentConfig = resp.config;
      applyAll('start');
    }
  }).catch(() => {});

  // --- Chrome-Style Pull-to-Refresh Gesture (triggers only at scroll top) ---
  function initPullToRefresh() {
    if (window.__aetherPtrInit || window.top !== window.self) return;
    window.__aetherPtrInit = true;

    let startY = 0;
    let startX = 0;
    let pulling = false;
    let pullDist = 0;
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
        'opacity:0',
        'transform:translateY(-56px) scale(0.75)',
        'transition:opacity 120ms ease'
      ].join(';');
      badge.textContent = '↻';
      (document.body || document.documentElement).appendChild(badge);
      return badge;
    }

    window.addEventListener('touchstart', (e) => {
      if (e.touches.length !== 1 || zapperActive) {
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
      pulling = true;
    }, { passive: true });

    window.addEventListener('touchmove', (e) => {
      if (!pulling || e.touches.length !== 1) return;
      const dy = e.touches[0].clientY - startY;
      const dx = Math.abs(e.touches[0].clientX - startX);
      if (dy <= 6 || dx > dy * 0.75 || (window.scrollY || 0) > 1) {
        if (pullDist > 0 && badge) {
          badge.style.opacity = '0';
          badge.style.transform = 'translateY(-56px) scale(0.75)';
        }
        pullDist = 0;
        if (dy < 0 || dx > 28) pulling = false;
        return;
      }
      pullDist = Math.min(140, dy);
      const b = ensureBadge();
      const progress = Math.min(1, pullDist / THRESHOLD);
      const ty = -46 + progress * 60;
      const rot = Math.round(progress * 270);
      b.style.opacity = String(Math.min(1, progress * 1.15));
      b.style.transform = `translateY(${ty.toFixed(1)}px) scale(${(0.78 + progress * 0.24).toFixed(2)}) rotate(${rot}deg)`;
      b.style.color = progress >= 1 ? '#8C9EFF' : '#FFFFFF';
    }, { passive: true });

    const finishPull = () => {
      if (!pulling) return;
      const triggered = pullDist >= THRESHOLD;
      pulling = false;
      pullDist = 0;
      if (badge) {
        badge.style.opacity = '0';
        badge.style.transform = 'translateY(-56px) scale(0.75)';
      }
      if (triggered) {
        browser.runtime.sendMessage({ type: 'pullToRefresh' }).catch(() => {
          location.reload();
        });
      }
    };

    window.addEventListener('touchend', finishPull, { passive: true });
    window.addEventListener('touchcancel', finishPull, { passive: true });
  }

  const onReady = () => {
    applyAll('end');
    reportPageMeta();
    setTimeout(reportPageMeta, 400);
    initPullToRefresh();
    initYoutubeAdGuard();
  };

  window.addEventListener('load', () => {
    reportPageMeta();
    setTimeout(reportPageMeta, 350);
  }, { once: true });

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', onReady, { once: true });
  } else {
    onReady();
  }
})();
