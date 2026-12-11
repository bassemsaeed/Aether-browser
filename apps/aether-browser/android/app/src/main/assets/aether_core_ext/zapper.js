'use strict';

/**
 * Aether Element Zapper (lazy-injected on demand via browser.tabs.executeScript).
 */
(function () {
  if (window.__aetherZapperLoaded) return;
  window.__aetherZapperLoaded = true;

  let zapperActive = false;
  let zapperBar = null;

  function hostKey() {
    return (location.hostname || '').toLowerCase().replace(/^www\./, '');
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
    if (typeof window.__aetherAddZappedSelector === 'function') {
      window.__aetherAddZappedSelector(selector);
    } else {
      let styleEl = document.getElementById('aether-zapped-style');
      if (!styleEl) {
        styleEl = document.createElement('style');
        styleEl.id = 'aether-zapped-style';
        (document.head || document.documentElement).appendChild(styleEl);
      }
      const rule = `${selector} { display: none !important; }`;
      if (!styleEl.textContent.includes(rule)) {
        styleEl.textContent = styleEl.textContent ? `${styleEl.textContent}\n${rule}` : rule;
      }
    }

    browser.runtime.sendMessage({
      type: 'elementZapped',
      host: h,
      selector
    }).catch(() => {});
  }

  function toggleZapperMode() {
    zapperActive = !zapperActive;
    window.__aetherZapperActive = zapperActive;

    if (!zapperActive) {
      document.removeEventListener('click', onZapperTouch, true);
      document.documentElement.removeAttribute('data-aether-zapper');
      if (zapperBar) {
        zapperBar.remove();
        zapperBar = null;
      }
      browser.runtime.sendMessage({ type: 'zapperState', active: false }).catch(() => {});
      return;
    }

    document.documentElement.setAttribute('data-aether-zapper', '1');
    document.addEventListener('click', onZapperTouch, true);

    zapperBar = document.createElement('div');
    zapperBar.id = 'aether-zapper-bar';
    zapperBar.style.cssText = [
      'position:fixed',
      'top:12px',
      'left:16px',
      'right:16px',
      'z-index:2147483647',
      'background:#171923',
      'color:#F1F5F9',
      'border:1px solid #818CF8',
      'border-radius:16px',
      'padding:10px 14px',
      'display:flex',
      'align-items:center',
      'justify-content:space-between',
      'font-family:system-ui,sans-serif',
      'font-size:13px',
      'box-shadow:0 12px 32px rgba(0,0,0,0.45)'
    ].join(';');

    const label = document.createElement('span');
    const strong = document.createElement('strong');
    strong.textContent = 'Element Zapper: ';
    label.appendChild(strong);
    label.appendChild(document.createTextNode('Tap any element to hide it permanently'));
    zapperBar.appendChild(label);

    const doneBtn = document.createElement('button');
    doneBtn.textContent = 'Done';
    doneBtn.style.cssText = [
      'background:#818CF8',
      'color:#fff',
      'border:none',
      'border-radius:10px',
      'padding:6px 12px',
      'font-weight:700',
      'font-size:12px',
      'margin-left:10px'
    ].join(';');
    doneBtn.onclick = (ev) => {
      ev.stopPropagation();
      toggleZapperMode();
    };
    zapperBar.appendChild(doneBtn);
    document.documentElement.appendChild(zapperBar);
    browser.runtime.sendMessage({ type: 'zapperState', active: true }).catch(() => {});
  }

  browser.runtime.onMessage.addListener((message, _sender, sendResponse) => {
    if (!message || typeof message !== 'object') return false;
    if (message.type === 'toggleZapper') {
      toggleZapperMode();
      sendResponse({ handled: true });
      return false;
    }
    return false;
  });
})();
