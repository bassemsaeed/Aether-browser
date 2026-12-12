'use strict';

const STATIC_DNR_RULESET_ID = 'aether_static_adblock';
const DNR_ALLOWLIST_FRAME_RULE_ID = 10001;
const DNR_ALLOWLIST_INITIATOR_RULE_ID = 10002;
const DNR_CUSTOM_DOMAINS_RULE_ID = 20001;
const DNR_CUSTOM_URL_RULE_BASE_ID = 20002;
const DNR_MAX_CUSTOM_URL_RULES = 2000;

const HAS_DNR = Boolean(
  browser.declarativeNetRequest &&
  typeof browser.declarativeNetRequest.updateEnabledRulesets === 'function' &&
  typeof browser.declarativeNetRequest.updateDynamicRules === 'function'
);

const HAS_CONTENT_SCRIPTS_REGISTER = Boolean(
  browser.contentScripts &&
  typeof browser.contentScripts.register === 'function'
);

const FALLBACK_RESOURCE_TYPES = [
  'sub_frame',
  'stylesheet',
  'script',
  'image',
  'imageset',
  'object',
  'xmlhttprequest',
  'ping',
  'beacon',
  'media',
  'websocket',
  'other'
];

let config = {
  adBlockEnabled: true,
  cosmeticAdBlock: true,
  youtubeAppMode: true,
  youtubeBackgroundPlay: true,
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
let customAllowedDomains = new Set();
let customUrlFilters = []; // ASCII urlFilter strings for DNR
let customAllowUrlFilters = []; // ASCII @@ exception urlFilter strings for DNR
let customUrlRegexes = []; // fallback RegExp[] for non-DNR
let customCosmeticRules = []; // { host: string | '*', selector: string }
const tabHosts = new Map(); // tabId -> main-frame hostname (fallback mode only)

let nativePort = null;
let currentPipActive = false;

// DNR & cosmetic CSS registration state
let dnrSyncChain = Promise.resolve();
let lastDnrSignature = '';
let cosmeticCssHandle = null;
let cosmeticCssRegistered = false;
let cosmeticSyncChain = Promise.resolve();
let lastCosmeticSignature = '';

// Fallback webRequest listener & 450ms batched adBlocked state
let fallbackListenerActive = false;
let blockedBatchCount = 0;
let blockedBatchHosts = new Set();
let blockedBatchTimer = null;

// --- Fast URL & Host Helpers (Zero `new URL()` on hot paths) ---

function extractHostFast(url) {
  if (!url || typeof url !== 'string') return '';
  const schemeIdx = url.indexOf('://');
  if (schemeIdx < 0) return '';
  let start = schemeIdx + 3;
  // Skip userinfo@ if present before first /
  let end = url.indexOf('/', start);
  if (end < 0) end = url.length;
  const qIdx = url.indexOf('?', start);
  if (qIdx >= 0 && qIdx < end) end = qIdx;
  const hIdx = url.indexOf('#', start);
  if (hIdx >= 0 && hIdx < end) end = hIdx;
  const atIdx = url.indexOf('@', start);
  if (atIdx >= 0 && atIdx < end) start = atIdx + 1;
  // IPv6 literal [::1]:port
  if (url.charCodeAt(start) === 91) {
    const closeBracket = url.indexOf(']', start);
    if (closeBracket > start && closeBracket < end) {
      return url.slice(start, closeBracket + 1).toLowerCase();
    }
  }
  const portIdx = url.indexOf(':', start);
  if (portIdx >= 0 && portIdx < end) end = portIdx;
  return url.slice(start, end).toLowerCase();
}

function normalizeHostKey(raw) {
  if (!raw) return '';
  let h = String(raw).trim().toLowerCase();
  if (h.includes('://')) {
    h = extractHostFast(h);
  } else {
    const slash = h.indexOf('/');
    if (slash >= 0) h = h.slice(0, slash);
    const colon = h.indexOf(':');
    if (colon >= 0) h = h.slice(0, colon);
  }
  return h.replace(/^\.+|\.+$/g, '').replace(/^www\./, '');
}

function isCanonicalAsciiDomain(dom) {
  if (!dom || dom.length > 253) return false;
  return /^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)*$/.test(dom);
}

function isAsciiString(str) {
  for (let i = 0; i < str.length; i++) {
    if (str.charCodeAt(i) > 127) return false;
  }
  return true;
}

function isYouTubeHost(host) {
  return host === 'youtube.com' || host.endsWith('.youtube.com');
}

function isDomainInSet(hostname, domainSet) {
  let host = hostname;
  if (domainSet.has(host)) return true;
  let dot = host.indexOf('.');
  while (dot >= 0) {
    host = host.slice(dot + 1);
    if (domainSet.has(host)) return true;
    dot = host.indexOf('.');
  }
  return false;
}

function isHostInAllowlistSet(host, set) {
  if (!host || !set || set.size === 0) return false;
  const h = host.toLowerCase();
  const clean = h.replace(/^www\./, '');
  if (set.has(h) || set.has(clean)) return true;
  let dot = clean.indexOf('.');
  while (dot >= 0) {
    const parent = clean.slice(dot + 1);
    if (set.has(parent)) return true;
    dot = clean.indexOf('.', dot + 1);
  }
  return false;
}

function isHostAllowlisted(host) {
  return isHostInAllowlistSet(host, allowlistedSet);
}

function compileSafeWildcardRegex(pattern, anchor) {
  if (!pattern || pattern.length > 256) return null;
  const collapsed = String(pattern).trim().replace(/\*+/g, '*');
  if (!collapsed) return null;
  const starCount = (collapsed.match(/\*/g) || []).length;
  if (starCount > 8) return null;
  const escaped = collapsed
    .replace(/[.+?^${}()|[\]\\]/g, '\\$&')
    .replace(/\\\*\\\./g, '(?:[^/]+\\.)?')
    .replace(/\*/g, '.*');
  try {
    return new RegExp(anchor ? '^' + escaped + '$' : escaped, 'i');
  } catch (_) {
    return null;
  }
}

function matchesUserScriptPattern(pattern, url, host) {
  if (!pattern || !url) return false;
  const trimmed = String(pattern).trim();
  if (trimmed === '*' || trimmed === '<all_urls>' || trimmed === '*://*/*') {
    return true;
  }
  if (!trimmed.includes('*') && !trimmed.includes('://')) {
    const target = trimmed.toLowerCase();
    return host === target || host.endsWith('.' + target);
  }
  const re = compileSafeWildcardRegex(trimmed, true);
  return re ? re.test(url) : false;
}

// --- Filter Cache Compilation ---

function rebuildAllowlistCache() {
  const next = new Set();
  for (const h of (config.allowlistedHosts || [])) {
    const clean = normalizeHostKey(h);
    if (clean) next.add(clean);
  }
  allowlistedSet = next;
}

function rebuildFilterRulesCache(forceRegexes = false) {
  customBlockedDomains = new Set();
  customAllowedDomains = new Set();
  customUrlFilters = [];
  customAllowUrlFilters = [];
  customUrlRegexes = [];
  customCosmeticRules = [];

  for (const raw of (config.customFilterRules || [])) {
    const line = String(raw || '').trim();
    if (!line || line.length > 512 || line.startsWith('!') || line.startsWith('# ')) continue;
    // Ignore cosmetic exception rules (#@#) so they don't become network block rules
    if (line.includes('#@#')) continue;
    // Cosmetic rule: example.com##.selector or ##.selector
    const cosIdx = line.indexOf('##');
    if (cosIdx >= 0) {
      const host = normalizeHostKey(line.slice(0, cosIdx)) || '*';
      const selector = line.slice(cosIdx + 2).trim();
      if (selector && !selector.toLowerCase().includes('</style')) {
        customCosmeticRules.push({ host, selector });
      }
      continue;
    }
    // Exception rule: @@||domain.com^ or @@pattern
    if (line.startsWith('@@')) {
      const rest = line.slice(2).split('$')[0].trim();
      if (!rest) continue;
      if (rest.startsWith('||')) {
        const dom = normalizeHostKey(rest.slice(2).replace(/[\^\/].*$/, ''));
        if (dom && isCanonicalAsciiDomain(dom)) {
          customAllowedDomains.add(dom);
        }
      } else if (isAsciiString(rest) && !rest.startsWith('||*')) {
        customAllowUrlFilters.push(rest);
      }
      continue;
    }
    // Strip unsupported ABP $option suffixes safely
    const cleanNet = line.split('$')[0].trim();
    if (!cleanNet) continue;
    // Domain block rule: ||domain.com^
    if (cleanNet.startsWith('||')) {
      const dom = normalizeHostKey(cleanNet.slice(2).replace(/[\^\/].*$/, ''));
      if (dom && isCanonicalAsciiDomain(dom)) {
        customBlockedDomains.add(dom);
      }
      continue;
    }
    // Simple substring/wildcard URL rule (skip raw /regex/ rules for DNR urlFilter)
    if (isAsciiString(cleanNet) && !cleanNet.startsWith('||*') && !(cleanNet.startsWith('/') && cleanNet.endsWith('/'))) {
      customUrlFilters.push(cleanNet);
    }
    if (!HAS_DNR || forceRegexes) {
      const re = compileSafeWildcardRegex(cleanNet, false);
      if (re) customUrlRegexes.push(re);
    }
  }
}

function rebuildAllFilterCaches(forceRegexes = false) {
  rebuildAllowlistCache();
  rebuildFilterRulesCache(forceRegexes);
}

// --- Primary Network Ad-Blocker: Gecko In-Process declarativeNetRequest (0 Extension IPC!) ---

function syncDnrRules() {
  if (!HAS_DNR) {
    syncFallbackWebRequestListener();
    return;
  }

  const cleanAllowlist = Array.from(allowlistedSet).filter(isCanonicalAsciiDomain).sort();
  const cleanCustomDomains = config.adBlockEnabled
    ? Array.from(customBlockedDomains).filter(isCanonicalAsciiDomain).sort()
    : [];
  const cleanCustomAllowedDomains = config.adBlockEnabled
    ? Array.from(customAllowedDomains).filter(isCanonicalAsciiDomain).sort()
    : [];
  const activeCustomUrlFilters = config.adBlockEnabled
    ? customUrlFilters.slice(0, DNR_MAX_CUSTOM_URL_RULES)
    : [];
  const activeCustomAllowFilters = config.adBlockEnabled
    ? customAllowUrlFilters.slice(0, 64)
    : [];

  const sig = JSON.stringify([
    config.adBlockEnabled,
    cleanAllowlist,
    cleanCustomDomains,
    cleanCustomAllowedDomains,
    activeCustomUrlFilters,
    activeCustomAllowFilters
  ]);
  if (sig === lastDnrSignature) return;
  lastDnrSignature = sig;

  dnrSyncChain = dnrSyncChain.then(async () => {
    try {
      // 1. Toggle static ruleset
      await browser.declarativeNetRequest.updateEnabledRulesets(
        config.adBlockEnabled
          ? { enableRulesetIds: [STATIC_DNR_RULESET_ID] }
          : { disableRulesetIds: [STATIC_DNR_RULESET_ID] }
      );

      // 2. Rebuild core dynamic rules first (allowlist + domain blocks/exceptions) so a bad urlFilter never breaks them
      const existing = await browser.declarativeNetRequest.getDynamicRules();
      const removeRuleIds = existing.map((r) => r.id);
      const coreRules = [];

      if (cleanAllowlist.length > 0) {
        coreRules.push({
          id: DNR_ALLOWLIST_FRAME_RULE_ID,
          priority: 100,
          action: { type: 'allowAllRequests' },
          condition: {
            requestDomains: cleanAllowlist,
            resourceTypes: ['main_frame', 'sub_frame']
          }
        });
        coreRules.push({
          id: DNR_ALLOWLIST_INITIATOR_RULE_ID,
          priority: 100,
          action: { type: 'allow' },
          condition: {
            initiatorDomains: cleanAllowlist,
            excludedResourceTypes: ['main_frame']
          }
        });
      }

      if (cleanCustomDomains.length > 0) {
        coreRules.push({
          id: DNR_CUSTOM_DOMAINS_RULE_ID,
          priority: 2,
          action: { type: 'block' },
          condition: {
            requestDomains: cleanCustomDomains,
            excludedResourceTypes: ['main_frame']
          }
        });
      }

      if (cleanCustomAllowedDomains.length > 0) {
        coreRules.push({
          id: DNR_CUSTOM_DOMAINS_RULE_ID + 1,
          priority: 50,
          action: { type: 'allow' },
          condition: {
            requestDomains: cleanCustomAllowedDomains,
            excludedResourceTypes: ['main_frame']
          }
        });
      }

      if (removeRuleIds.length > 0 || coreRules.length > 0) {
        await browser.declarativeNetRequest.updateDynamicRules({
          removeRuleIds,
          addRules: coreRules
        });
      }

      // 3. Apply custom urlFilter block/allow rules separately so 1 invalid rule cannot abort core rules
      const urlRules = [];
      let nextCustomId = DNR_CUSTOM_URL_RULE_BASE_ID;
      for (const uf of activeCustomUrlFilters) {
        if (!uf || uf.startsWith('||*')) continue;
        urlRules.push({
          id: nextCustomId++,
          priority: 2,
          action: { type: 'block' },
          condition: {
            urlFilter: uf,
            isUrlFilterCaseSensitive: false,
            excludedResourceTypes: ['main_frame']
          }
        });
      }
      for (const af of activeCustomAllowFilters) {
        if (!af || af.startsWith('||*')) continue;
        urlRules.push({
          id: nextCustomId++,
          priority: 50,
          action: { type: 'allow' },
          condition: {
            urlFilter: af,
            isUrlFilterCaseSensitive: false,
            excludedResourceTypes: ['main_frame']
          }
        });
      }
      if (urlRules.length > 0) {
        try {
          await browser.declarativeNetRequest.updateDynamicRules({ addRules: urlRules });
        } catch (_) {
          // Retry one by one so valid rules still apply if one user rule has invalid syntax
          for (const rule of urlRules) {
            try {
              await browser.declarativeNetRequest.updateDynamicRules({ addRules: [rule] });
            } catch (__) {}
          }
        }
      }
    } catch (_) {
      // If DNR ever rejects unexpectedly on an older runtime, rebuild fallback regexes & activate webRequest
      rebuildFilterRulesCache(true);
      syncFallbackWebRequestListener(true);
    }
  });
}

// --- Fallback Network Blocker (ONLY used if browser.declarativeNetRequest is unavailable) ---

function flushBlockedBatch() {
  blockedBatchTimer = null;
  if (blockedBatchCount <= 0) return;
  const count = blockedBatchCount;
  const hosts = Array.from(blockedBatchHosts);
  blockedBatchCount = 0;
  blockedBatchHosts.clear();

  if (nativePort) {
    try {
      nativePort.postMessage({
        type: 'adBlockedBatch',
        count,
        hosts
      });
    } catch (_) {}
  }
}

function queueFallbackAdBlocked(reqHost) {
  blockedBatchCount++;
  if (reqHost && blockedBatchHosts.size < 50) {
    blockedBatchHosts.add(reqHost);
  }
  if (!blockedBatchTimer) {
    blockedBatchTimer = setTimeout(flushBlockedBatch, 450);
  }
}

function fallbackOnBeforeRequest(details) {
  if (!config.adBlockEnabled) return {};
  try {
    const fullUrl = details.url;
    const reqHost = extractHostFast(fullUrl);
    if (!reqHost) return {};

    let pageHost = details.tabId >= 0 ? tabHosts.get(details.tabId) : '';
    if (!pageHost && (details.originUrl || details.documentUrl)) {
      pageHost = extractHostFast(details.originUrl || details.documentUrl);
    }
    if (pageHost && isHostAllowlisted(pageHost)) return {};

    let blocked =
      isDomainInSet(reqHost, self.AETHER_BLOCKED_DOMAINS) ||
      isDomainInSet(reqHost, customBlockedDomains);

    if (!blocked && Array.isArray(self.AETHER_BLOCKED_URL_MATCHERS)) {
      const lowerUrl = fullUrl.toLowerCase();
      for (let i = 0; i < self.AETHER_BLOCKED_URL_MATCHERS.length; i++) {
        const m = self.AETHER_BLOCKED_URL_MATCHERS[i];
        if (lowerUrl.indexOf(m.hint) >= 0) {
          if (!m.re || m.re.test(fullUrl)) {
            blocked = true;
            break;
          }
        }
      }
    }

    if (!blocked && customUrlRegexes.length > 0) {
      for (let i = 0; i < customUrlRegexes.length; i++) {
        if (customUrlRegexes[i].test(fullUrl)) {
          blocked = true;
          break;
        }
      }
    }

    if (blocked) {
      queueFallbackAdBlocked(reqHost);
      return { cancel: true };
    }
  } catch (_) {}
  return {};
}

function syncFallbackWebRequestListener(forceEnable) {
  if (HAS_DNR && !forceEnable) return;
  if (!browser.webRequest || !browser.webRequest.onBeforeRequest) return;

  const shouldListen = Boolean(config.adBlockEnabled);
  if (shouldListen && !fallbackListenerActive) {
    try {
      browser.webRequest.onBeforeRequest.addListener(
        fallbackOnBeforeRequest,
        { urls: ['<all_urls>'], types: FALLBACK_RESOURCE_TYPES },
        ['blocking']
      );
      fallbackListenerActive = true;
    } catch (_) {}
  } else if (!shouldListen && fallbackListenerActive) {
    try {
      browser.webRequest.onBeforeRequest.removeListener(fallbackOnBeforeRequest);
      fallbackListenerActive = false;
    } catch (_) {}
  }
}

if (!HAS_DNR) {
  browser.tabs.onUpdated.addListener((tabId, changeInfo) => {
    if (changeInfo && changeInfo.url) {
      const host = extractHostFast(changeInfo.url);
      if (host) tabHosts.set(tabId, host);
    }
  });
  browser.tabs.onRemoved.addListener((tabId) => {
    tabHosts.delete(tabId);
  });
}

// --- Static User-Origin Cosmetic CSS via browser.contentScripts.register() ---

function syncStaticCosmeticCss() {
  if (!HAS_CONTENT_SCRIPTS_REGISTER) {
    cosmeticCssRegistered = false;
    return;
  }

  const enabled = Boolean(config.adBlockEnabled && config.cosmeticAdBlock);
  const cleanAllowlist = Array.from(allowlistedSet).filter(isCanonicalAsciiDomain).sort();
  const sig = JSON.stringify([enabled, cleanAllowlist]);
  if (sig === lastCosmeticSignature) return;
  lastCosmeticSignature = sig;

  cosmeticSyncChain = cosmeticSyncChain.then(async () => {
    const prevHandle = cosmeticCssHandle;
    cosmeticCssHandle = null;

    if (!enabled) {
      cosmeticCssRegistered = false;
      if (prevHandle) {
        try { await prevHandle.unregister(); } catch (_) {}
      }
      return;
    }

    const excludeMatches = [];
    for (const h of cleanAllowlist) {
      excludeMatches.push(`*://${h}/*`, `*://*.${h}/*`);
    }

    const opts = {
      matches: ['<all_urls>'],
      css: [{ file: 'cosmetic.css' }],
      cssOrigin: 'user',
      runAt: 'document_start',
      allFrames: false
    };
    if (excludeMatches.length > 0) {
      opts.excludeMatches = excludeMatches;
    }

    try {
      const nextHandle = await browser.contentScripts.register(opts);
      cosmeticCssHandle = nextHandle;
      cosmeticCssRegistered = true;
    } catch (_) {
      cosmeticCssRegistered = false;
    }

    if (prevHandle) {
      try { await prevHandle.unregister(); } catch (_) {}
    }
  });
}

// --- Host-Scoped Config Builders ---

function buildYoutubeScopedConfig(url) {
  const host = extractHostFast(url);
  return {
    adBlockEnabled: config.adBlockEnabled,
    allowlisted: isHostAllowlisted(host),
    youtubeAppMode: config.youtubeAppMode !== false,
    youtubeBackgroundPlay: config.youtubeBackgroundPlay !== false,
    pipActive: currentPipActive
  };
}

function buildContentScopedConfig(url) {
  const rawHost = extractHostFast(url);
  const cleanHost = rawHost.replace(/^www\./, '');

  const fdMap = config.forceDarkSites || {};
  let forceDarkSite = null;
  if (cleanHost && Object.prototype.hasOwnProperty.call(fdMap, cleanHost)) {
    forceDarkSite = Boolean(fdMap[cleanHost]);
  } else if (rawHost && Object.prototype.hasOwnProperty.call(fdMap, rawHost)) {
    forceDarkSite = Boolean(fdMap[rawHost]);
  }

  const zMap = config.zappedSelectors || {};
  const zappedSelectors = (cleanHost && Array.isArray(zMap[cleanHost]))
    ? zMap[cleanHost]
    : ((rawHost && Array.isArray(zMap[rawHost])) ? zMap[rawHost] : []);

  const bMap = config.boosts || {};
  const boost = (cleanHost && bMap[cleanHost])
    ? bMap[cleanHost]
    : ((rawHost && bMap[rawHost]) ? bMap[rawHost] : null);

  const customCosmeticSelectors = [];
  if (cleanHost) {
    for (let i = 0; i < customCosmeticRules.length; i++) {
      const rule = customCosmeticRules[i];
      if (rule.host === '*' || cleanHost === rule.host || cleanHost.endsWith('.' + rule.host)) {
        customCosmeticSelectors.push(rule.selector);
      }
    }
  }

  const matchingScripts = [];
  if (url && Array.isArray(config.userscripts) && config.userscripts.length > 0) {
    for (let i = 0; i < config.userscripts.length; i++) {
      const s = config.userscripts[i];
      if (!s || !s.enabled) continue;
      if (matchesUserScriptPattern(s.matchPattern, url, rawHost)) {
        matchingScripts.push(s);
      }
    }
  }

  return {
    adBlockEnabled: config.adBlockEnabled,
    cosmeticAdBlock: config.cosmeticAdBlock,
    staticCosmeticRegistered: cosmeticCssRegistered,
    allowlisted: isHostAllowlisted(rawHost),
    customCosmeticSelectors,
    forceDarkGlobal: config.forceDarkGlobal,
    forceDarkSite,
    zappedSelectors,
    boost,
    userscripts: matchingScripts,
    youtubeAppMode: config.youtubeAppMode !== false,
    youtubeBackgroundPlay: config.youtubeBackgroundPlay !== false
  };
}

// --- Targeted Tab Messaging & Lazy Feature Injection ---

async function pushConfigToTabs(filterFn) {
  try {
    const tabs = await browser.tabs.query({});
    for (const tab of tabs) {
      if (tab.id == null) continue;
      const tabUrl = tab.url || '';
      const tabHost = normalizeHostKey(tabUrl);
      if (filterFn && !filterFn(tabUrl, tabHost, tab)) continue;
      const scoped = buildContentScopedConfig(tabUrl);
      browser.tabs.sendMessage(tab.id, { type: 'configUpdate', config: scoped }).catch(() => {});
    }
  } catch (_) {}
}

async function pushConfigToHost(targetHost) {
  const cleanTarget = normalizeHostKey(targetHost);
  if (!cleanTarget) return;
  await pushConfigToTabs((_url, tabHost) => {
    return tabHost === cleanTarget || tabHost.endsWith('.' + cleanTarget);
  });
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

async function sendPipModeToTabs(active, preparing) {
  const payload = {
    type: 'pipMode',
    active: Boolean(active),
    preparing: Boolean(preparing)
  };
  try {
    const [ytTabs, activeTabs] = await Promise.all([
      browser.tabs.query({ url: ['*://*.youtube.com/*', '*://youtube.com/*'] }).catch(() => []),
      browser.tabs.query({ active: true }).catch(() => [])
    ]);
    const sentIds = new Set();
    for (const tab of [...ytTabs, ...activeTabs]) {
      if (tab.id == null || sentIds.has(tab.id)) continue;
      sentIds.add(tab.id);
      browser.tabs.sendMessage(tab.id, payload).catch(() => {});
    }
  } catch (_) {}
}

async function sendYoutubeCmd(payload) {
  try {
    const activeTabs = await browser.tabs.query({ active: true }).catch(() => []);
    const activeYt = activeTabs.filter((t) => t.id != null && isYouTubeHost(extractHostFast(t.url)));
    if (activeYt.length > 0) {
      for (const tab of activeYt) {
        browser.tabs.sendMessage(tab.id, payload).catch(() => {});
      }
      return;
    }
    // Fallback for background YouTube playback controlled from notification / PiP
    const ytTabs = await browser.tabs.query({ url: ['*://*.youtube.com/*', '*://youtube.com/*'] }).catch(() => []);
    for (const tab of ytTabs) {
      if (tab.id != null) {
        browser.tabs.sendMessage(tab.id, payload).catch(() => {});
      }
    }
  } catch (_) {}
}

async function invokeLazyFeature(scriptFile, payload) {
  try {
    const tabs = await browser.tabs.query({ active: true });
    for (const tab of tabs) {
      if (tab.id == null) continue;
      let alreadyHandled = false;
      try {
        const resp = await browser.tabs.sendMessage(tab.id, payload);
        if (resp && resp.handled) alreadyHandled = true;
      } catch (_) {}
      if (!alreadyHandled) {
        try {
          await browser.tabs.executeScript(tab.id, { file: scriptFile, runAt: 'document_idle' });
        } catch (_) {}
        browser.tabs.sendMessage(tab.id, payload).catch(() => {});
      }
    }
  } catch (_) {}
}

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

function handleConfigDelta(message) {
  const op = message.op;
  const data = (message.data && typeof message.data === 'object') ? message.data : message;
  if (!op) return;

  switch (op) {
    case 'setForceDarkSite': {
      const host = normalizeHostKey(data.host);
      if (!host) return;
      delete config.forceDarkSites['www.' + host];
      if (data.enabled === null || data.enabled === undefined) {
        delete config.forceDarkSites[host];
      } else {
        config.forceDarkSites[host] = Boolean(data.enabled);
      }
      pushConfigToHost(host);
      break;
    }

    case 'setSiteBoost': {
      const host = normalizeHostKey(data.host);
      if (!host) return;
      delete config.boosts['www.' + host];
      if (!data.boost || typeof data.boost !== 'object') {
        delete config.boosts[host];
      } else {
        config.boosts[host] = data.boost;
      }
      pushConfigToHost(host);
      break;
    }

    case 'addZappedSelector': {
      const host = normalizeHostKey(data.host);
      const selector = typeof data.selector === 'string' ? data.selector.trim() : '';
      if (!host || !selector) return;
      if (!Array.isArray(config.zappedSelectors[host])) {
        config.zappedSelectors[host] = [];
      }
      if (!config.zappedSelectors[host].includes(selector)) {
        config.zappedSelectors[host].push(selector);
      }
      pushConfigToHost(host);
      break;
    }

    case 'clearZappedHost': {
      const host = normalizeHostKey(data.host);
      if (!host) return;
      delete config.zappedSelectors[host];
      delete config.zappedSelectors['www.' + host];
      pushConfigToHost(host);
      break;
    }

    case 'setAllowlistedHosts': {
      if (!Array.isArray(data.allowlistedHosts)) return;
      const prevSet = allowlistedSet;
      config.allowlistedHosts = data.allowlistedHosts;
      rebuildAllowlistCache();
      syncDnrRules();
      syncStaticCosmeticCss();
      // Only update tabs whose effective allowlist status changed (including subdomains)
      pushConfigToTabs((_url, tabHost) => {
        if (!tabHost) return false;
        return isHostInAllowlistSet(tabHost, prevSet) !== isHostInAllowlistSet(tabHost, allowlistedSet);
      });
      break;
    }

    case 'setFilterRules': {
      if (!Array.isArray(data.customFilterRules)) return;
      const prevCosmeticSig = JSON.stringify(customCosmeticRules);
      config.customFilterRules = data.customFilterRules;
      rebuildFilterRulesCache();
      syncDnrRules();
      if (JSON.stringify(customCosmeticRules) !== prevCosmeticSig) {
        pushConfigToTabs();
      }
      break;
    }

    case 'setUserscripts': {
      if (!Array.isArray(data.userscripts)) return;
      config.userscripts = data.userscripts;
      pushConfigToTabs();
      break;
    }

    case 'pipState': {
      const active = Boolean(data.active);
      const preparing = Boolean(data.preparing);
      if (!preparing) currentPipActive = active;
      sendPipModeToTabs(active, preparing);
      break;
    }

    default:
      break;
  }
}

function handleFullConfigUpdate(message) {
  const prevAdBlock = config.adBlockEnabled;
  const prevCosmetic = config.cosmeticAdBlock;
  const prevAllowlistSig = JSON.stringify(config.allowlistedHosts || []);
  const prevFilterSig = JSON.stringify(config.customFilterRules || []);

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

  const allowlistChanged = JSON.stringify(config.allowlistedHosts || []) !== prevAllowlistSig;
  const filtersChanged = JSON.stringify(config.customFilterRules || []) !== prevFilterSig;
  const adBlockChanged = config.adBlockEnabled !== prevAdBlock;
  const cosmeticChanged = config.cosmeticAdBlock !== prevCosmetic;

  if (allowlistChanged) rebuildAllowlistCache();
  if (filtersChanged) rebuildFilterRulesCache();
  if (adBlockChanged || allowlistChanged || filtersChanged) {
    syncDnrRules();
  }
  if (adBlockChanged || cosmeticChanged || allowlistChanged) {
    syncStaticCosmeticCss();
  }

  pushConfigToTabs();
}

function handleNativeMessage(message) {
  switch (message.type) {
    case 'updateConfig':
      handleFullConfigUpdate(message);
      break;

    case 'configDelta':
      handleConfigDelta(message);
      break;

    case 'toggleReader':
      invokeLazyFeature('reader.js', {
        type: 'toggleReader',
        theme: message.theme || 'dark',
        fontSize: message.fontSize || 18
      });
      break;

    case 'toggleZapper':
      invokeLazyFeature('zapper.js', { type: 'toggleZapper' });
      break;

    case 'pipMode':
    case 'pipState': {
      const active = Boolean(message.active);
      const preparing = Boolean(message.preparing);
      if (!preparing) currentPipActive = active;
      sendPipModeToTabs(active, preparing);
      break;
    }

    case 'youtubeCmd':
      sendYoutubeCmd({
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
    const senderUrl = (sender && sender.url) || (sender && sender.tab && sender.tab.url) || '';
    if (message.scope === 'youtube') {
      sendResponse({ config: buildYoutubeScopedConfig(senderUrl) });
    } else {
      sendResponse({ config: buildContentScopedConfig(senderUrl) });
    }
    return false;
  }

  if (message.type === 'pullToRefresh') {
    const tabId = sender && sender.tab ? sender.tab.id : null;
    if (tabId !== null && tabId !== undefined) {
      browser.tabs.reload(tabId).catch(() => {});
    }
    return false;
  }

  if (message.type === 'elementZapped') {
    const host = normalizeHostKey(message.host);
    const selector = typeof message.selector === 'string' ? message.selector.trim() : '';
    if (host && selector) {
      if (!Array.isArray(config.zappedSelectors[host])) {
        config.zappedSelectors[host] = [];
      }
      if (!config.zappedSelectors[host].includes(selector)) {
        config.zappedSelectors[host].push(selector);
      }
    }
    if (nativePort) {
      try {
        nativePort.postMessage(message);
      } catch (_) {}
    }
    return false;
  }

  if (
    message.type === 'pageMeta' ||
    message.type === 'readerState' ||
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

rebuildAllFilterCaches();
syncDnrRules();
syncStaticCosmeticCss();
connectNative();
