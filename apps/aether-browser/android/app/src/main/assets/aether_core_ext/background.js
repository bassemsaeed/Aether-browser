'use strict';

let config = {
  adBlockEnabled: true,
  cosmeticAdBlock: true,
  allowlistedHosts: [],
  customFilterRules: [],
  forceDarkGlobal: false,
  forceDarkSites: {},
  zappedSelectors: {},
  boosts: {},
  userscripts: []
};

let allowlistedSet = new Set();
let customBlockedDomains = new Set();
let customUrlRegexes = [];
let customCosmeticRules = []; // { host: string | '*', selector: string }
const tabHosts = new Map(); // tabId -> main-frame hostname

let nativePort = null;

function rebuildFilterCache() {
  allowlistedSet = new Set(
    (config.allowlistedHosts || []).map((h) => String(h).toLowerCase().trim())
  );
  customBlockedDomains = new Set();
  customUrlRegexes = [];
  customCosmeticRules = [];

  for (const raw of (config.customFilterRules || [])) {
    const line = String(raw || '').trim();
    if (!line || line.startsWith('!') || line.startsWith('# ')) continue;
    // Cosmetic rule: example.com##.selector or ##.selector
    const cosIdx = line.indexOf('##');
    if (cosIdx >= 0) {
      const host = line.slice(0, cosIdx).trim().toLowerCase() || '*';
      const selector = line.slice(cosIdx + 2).trim();
      if (selector) {
        customCosmeticRules.push({ host, selector });
      }
      continue;
    }
    // Domain block rule: ||domain.com^
    if (line.startsWith('||')) {
      const dom = line.slice(2).replace(/[\^\/].*$/, '').trim().toLowerCase();
      if (dom) customBlockedDomains.add(dom);
      continue;
    }
    // Simple substring/wildcard URL rule
    try {
      const escaped = line
        .replace(/[.+?^${}()|[\]\\]/g, '\\$&')
        .replace(/\*/g, '.*');
      customUrlRegexes.push(new RegExp(escaped, 'i'));
    } catch (_) {}
  }
}

function isDomainInSet(hostname, domainSet) {
  let host = hostname.toLowerCase();
  if (domainSet.has(host)) return true;
  let dot = host.indexOf('.');
  while (dot >= 0) {
    host = host.slice(dot + 1);
    if (domainSet.has(host)) return true;
    dot = host.indexOf('.');
  }
  return false;
}

function isHostAllowlisted(host) {
  if (!host) return false;
  const h = host.toLowerCase();
  return allowlistedSet.has(h) || allowlistedSet.has(h.replace(/^www\./, ''));
}

// --- uBlock-class synchronous network request blocker ---
browser.webRequest.onBeforeRequest.addListener(
  (details) => {
    try {
      const urlObj = new URL(details.url);
      const reqHost = urlObj.hostname.toLowerCase();

      if (details.type === 'main_frame') {
        if (details.tabId >= 0) {
          tabHosts.set(details.tabId, reqHost);
        }
        return {};
      }

      if (!config.adBlockEnabled) return {};

      let pageHost = details.tabId >= 0 ? tabHosts.get(details.tabId) : '';
      if (!pageHost && (details.originUrl || details.documentUrl)) {
        try {
          pageHost = new URL(details.originUrl || details.documentUrl).hostname.toLowerCase();
        } catch (_) {}
      }

      if (isHostAllowlisted(pageHost)) return {};

      let blocked =
        isDomainInSet(reqHost, self.AETHER_BLOCKED_DOMAINS) ||
        isDomainInSet(reqHost, customBlockedDomains);

      if (!blocked) {
        const fullUrl = details.url;
        for (let i = 0; i < self.AETHER_BLOCKED_URL_PATTERNS.length; i++) {
          if (self.AETHER_BLOCKED_URL_PATTERNS[i].test(fullUrl)) {
            blocked = true;
            break;
          }
        }
      }

      if (!blocked && customUrlRegexes.length > 0) {
        for (let i = 0; i < customUrlRegexes.length; i++) {
          if (customUrlRegexes[i].test(details.url)) {
            blocked = true;
            break;
          }
        }
      }

      if (blocked) {
        if (nativePort) {
          try {
            nativePort.postMessage({
              type: 'adBlocked',
              host: reqHost,
              pageHost: pageHost || ''
            });
          } catch (_) {}
        }
        return { cancel: true };
      }
    } catch (_) {}
    return {};
  },
  { urls: ['<all_urls>'] },
  ['blocking']
);

browser.tabs.onRemoved.addListener((tabId) => {
  tabHosts.delete(tabId);
});

// --- Native Messaging Bridge to Kotlin ---

function connectNative() {
  try {
    nativePort = browser.runtime.connectNative('aetherCore');
    nativePort.onMessage.addListener((message) => {
      if (!message || typeof message !== 'object') return;
      handleNativeMessage(message);
    });
    nativePort.onDisconnect.addListener(() => {
      nativePort = null;
      setTimeout(connectNative, 1500);
    });
    nativePort.postMessage({ type: 'ready' });
  } catch (_) {
    setTimeout(connectNative, 2000);
  }
}

function buildContentConfig() {
  return {
    adBlockEnabled: config.adBlockEnabled,
    cosmeticAdBlock: config.cosmeticAdBlock,
    allowlistedHosts: config.allowlistedHosts,
    customCosmeticRules,
    forceDarkGlobal: config.forceDarkGlobal,
    forceDarkSites: config.forceDarkSites,
    zappedSelectors: config.zappedSelectors,
    boosts: config.boosts,
    userscripts: config.userscripts,
    youtubeAppMode: config.youtubeAppMode !== false,
    youtubeBackgroundPlay: config.youtubeBackgroundPlay !== false
  };
}

async function broadcastConfig() {
  const payload = { type: 'configUpdate', config: buildContentConfig() };
  try {
    const tabs = await browser.tabs.query({});
    for (const tab of tabs) {
      if (tab.id != null) {
        browser.tabs.sendMessage(tab.id, payload).catch(() => {});
      }
    }
  } catch (_) {}
}

async function sendToActiveTab(payload) {
  try {
    const tabs = await browser.tabs.query({ active: true });
    for (const tab of tabs) {
      if (tab.id != null) {
        browser.tabs.sendMessage(tab.id, payload).catch(() => {});
      }
    }
  } catch (_) {}
}

function handleNativeMessage(message) {
  switch (message.type) {
    case 'updateConfig':
      if (typeof message.adBlockEnabled === 'boolean') {
        config.adBlockEnabled = message.adBlockEnabled;
      }
      if (typeof message.cosmeticAdBlock === 'boolean') {
        config.cosmeticAdBlock = message.cosmeticAdBlock;
      }
      if (typeof message.youtubeAppMode === 'boolean') {
        config.youtubeAppMode = message.youtubeAppMode;
      }
      if (typeof message.youtubeBackgroundPlay === 'boolean') {
        config.youtubeBackgroundPlay = message.youtubeBackgroundPlay;
      }
      if (Array.isArray(message.allowlistedHosts)) {
        config.allowlistedHosts = message.allowlistedHosts;
      }
      if (Array.isArray(message.customFilterRules)) {
        config.customFilterRules = message.customFilterRules;
      }
      if (typeof message.forceDarkGlobal === 'boolean') {
        config.forceDarkGlobal = message.forceDarkGlobal;
      }
      if (message.forceDarkSites && typeof message.forceDarkSites === 'object') {
        config.forceDarkSites = message.forceDarkSites;
      }
      if (message.zappedSelectors && typeof message.zappedSelectors === 'object') {
        config.zappedSelectors = message.zappedSelectors;
      }
      if (message.boosts && typeof message.boosts === 'object') {
        config.boosts = message.boosts;
      }
      if (Array.isArray(message.userscripts)) {
        config.userscripts = message.userscripts;
      }
      rebuildFilterCache();
      broadcastConfig();
      break;

    case 'toggleReader':
      sendToActiveTab({
        type: 'toggleReader',
        theme: message.theme || 'dark',
        fontSize: message.fontSize || 18
      });
      break;

    case 'toggleZapper':
      sendToActiveTab({ type: 'toggleZapper' });
      break;

    case 'pipMode':
      sendToActiveTab({ type: 'pipMode', active: Boolean(message.active) });
      break;

    case 'youtubeCmd':
      sendToActiveTab({
        type: 'youtubeCmd',
        cmd: message.cmd,
        value: message.value,
        seconds: message.seconds
      });
      break;

    case 'evalJs':
      if (typeof message.code === 'string') {
        sendToActiveTab({ type: 'evalJs', code: message.code });
      }
      break;

    default:
      break;
  }
}

browser.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (!message || typeof message !== 'object') return false;

  if (message.type === 'getConfig') {
    sendResponse({ config: buildContentConfig() });
    return false;
  }

  if (message.type === 'pullToRefresh') {
    const tabId = sender && sender.tab ? sender.tab.id : null;
    if (tabId !== null && tabId !== undefined) {
      browser.tabs.reload(tabId).catch(() => {});
    }
    return false;
  }

  if (
    message.type === 'pageMeta' ||
    message.type === 'readerState' ||
    message.type === 'elementZapped' ||
    message.type === 'zapperState'
  ) {
    if (nativePort) {
      try {
        nativePort.postMessage(message);
      } catch (_) {}
    }
    return false;
  }

  return false;
});

rebuildFilterCache();
connectNative();
