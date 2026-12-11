'use strict';

/**
 * Aether Reader Mode (lazy-injected on demand via browser.tabs.executeScript).
 */
(function () {
  if (window.__aetherReaderLoaded) return;
  window.__aetherReaderLoaded = true;

  let readerTheme = 'dark';
  let readerFontSize = 18;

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
    if (bestRoot) {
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
    }

    return {
      title: title || location.hostname,
      byline,
      host: location.hostname,
      readMinutes: Math.max(1, Math.round(words / 220)),
      blocks
    };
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

  browser.runtime.onMessage.addListener((message, _sender, sendResponse) => {
    if (!message || typeof message !== 'object') return false;
    if (message.type === 'toggleReader') {
      toggleReaderMode(message.theme, message.fontSize);
      sendResponse({ handled: true });
      return false;
    }
    return false;
  });
})();
