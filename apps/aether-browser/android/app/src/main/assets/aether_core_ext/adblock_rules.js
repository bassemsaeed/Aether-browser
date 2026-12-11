'use strict';

// High-efficiency uBlock-style host & URL filter list (EasyList / EasyPrivacy / Peter Lowe inspired).
// Kept compact with redundant subdomains pruned (suffix matching covers all subdomains).
// Primary network blocking runs in-process via Gecko's declarativeNetRequest (dnr_rules.json);
// this module serves the fallback webRequest path if DNR is unavailable.
self.AETHER_BLOCKED_DOMAINS = new Set([
  // Google Ads & AdSense / DoubleClick
  'doubleclick.net', 'googlesyndication.com', 'googleadservices.com',
  'adservice.google.com', 'google-analytics.com',
  'googletagmanager.com', 'googletagservices.com', '2mdn.net', 'imasdk.googleapis.com',
  'fundingchoicesmessages.google.com', 'crashlytics.com', 'app-measurement.com',
  // Meta / Social Trackers
  'connect.facebook.net', 'pixel.facebook.com', 'an.facebook.com',
  'ads-api.twitter.com', 'static.ads-twitter.com', 'analytics.twitter.com',
  'ads.linkedin.com', 'snap.licdn.com',
  'analytics.tiktok.com', 'ads.tiktok.com', 'log-va.tiktokv.com',
  'ads.pinterest.com', 'ct.pinterest.com', 'ads.reddit.com', 'events.redditmedia.com',
  'tr.snapchat.com', 'sc-static.net',
  // Major Ad Exchanges, SSPs & DSPs
  'adnxs.com', 'criteo.com', 'criteo.net', 'pubmatic.com', 'rubiconproject.com',
  'openx.net', 'casalemedia.com', 'indexww.com', 'adsrvr.org', 'rlcdn.com',
  'smartadserver.com', 'adform.net', 'advertising.com', 'adtechus.com',
  'amazon-adsystem.com', 'media.net',
  'yieldmo.com', 'triplelift.com', 'sharethrough.com', 'sovrn.com', 'lijit.com',
  'gumgum.com', 'teads.tv', 'kargo.com', 'spotxchange.com', 'springserve.com',
  'bidswitch.net', 'demdex.net', 'omtrdc.net', 'krxd.net', 'bluekai.com',
  'exelator.com', 'tapad.com', 'liveramp.com', 'pippio.com', 'crwdcntrl.net',
  'agkn.com', 'eyeota.net', 'quantserve.com', 'quantcount.com', 'scorecardresearch.com',
  'imrworldwide.com', 'moatads.com', 'doubleverify.com', 'adsafeprotected.com',
  'iasds01.com', '33across.com', 'contextweb.com', 'undertone.com', 'rhythmone.com',
  'sonobi.com', 'conversantmedia.com', 'fastclick.net', 'valueclick.com',
  'zedo.com', 'burstnet.com', 'tribalfusion.com', 'exponential.com', 'revcontent.com',
  'mgid.com', 'adblade.com', 'adroll.com', 'perfectaudience.com', 'steelhousemedia.com',
  'bidtellect.com', 'nativo.com', 'zemanta.com', 'dianomi.com', 'connatix.com',
  'primis.tech', 'vidazoo.com', 'aniview.com', 'ex.co', 'playbuzz.com',
  // Native Content-Spam Recommendations
  'taboola.com', 'outbrain.com',
  'log.outbrainimg.com', 'zergnet.com', 'lockerdome.com', 'content-ad.net',
  // Popunders, Malvertising & Aggressive Mobile Ad Networks
  'popads.net', 'popcash.net', 'propellerads.com', 'adsterra.com', 'adcash.com',
  'exoclick.com', 'trafficjunky.net', 'juicyads.com', 'hilltopads.net', 'clickadu.com',
  'onclickads.net', 'pushnami.com', 'onesignal.com', 'izooto.com', 'gravitec.net',
  'admaven.com', 'monetag.com', 'infolinks.com', 'skimresources.com', 'viglink.com',
  'linksynergy.com', 'ojrq.net', 'jdoqocy.com', 'tkqlhce.com', 'dpbolvw.net',
  'anrdoezrs.net', 'kqzyfj.com', 'awin1.com', 'shareasale.com',
  // Mobile Attribution & Telemetry
  'appsflyer.com', 'adjust.com', 'branch.io', 'app.link', 'kochava.com',
  'singular.net', 'tenjin.io', 'flurry.com', 'unityads.unity3d.com', 'applovin.com',
  'ironsrc.com', 'vungle.com', 'chartboost.com', 'inmobi.com', 'mopub.com',
  'tapjoy.com', 'fyber.com', 'startappservice.com', 'supersonicads.com',
  // Analytics, Session Replay & Fingerprinting
  'hotjar.com', 'hotjar.io', 'fullstory.com', 'mouseflow.com', 'crazyegg.com',
  'clarity.ms', 'luckyorange.com', 'inspectlet.com', 'logrocket.io', 'smartlook.com',
  'heap.io', 'heapanalytics.com', 'mixpanel.com', 'amplitude.com', 'segment.io',
  'segment.com', 'kissmetrics.com', 'chartbeat.com', 'chartbeat.net',
  'parsely.com', 'newrelic.com', 'nr-data.net', 'pingdom.net',
  'bugsnag.com', 'sentry-cdn.com', 'datadoghq.com', 'browser-intake-datadoghq.com',
  'optimizely.com', 'vwo.com', 'visualwebsiteoptimizer.com', 'abtasty.com',
  'bounceexchange.com', 'bouncex.net', 'klaviyo.com', 'braze.com', 'appboycdn.com',
  'intercom.io', 'drift.com', 'hubspot.com', 'hs-analytics.net', 'hs-banner.com',
  'hsadspixel.net', 'marketo.net', 'mktoresp.com', 'pardot.com', 'eloqua.com',
  'bat.bing.com', 'c.bing.com', 'mc.yandex.ru', 'an.yandex.ru', 'yandexadexchange.net',
  'hm.baidu.com', 'pos.baidu.com', 'cpro.baidu.com',
  // Cookie Consent / Annoyance Nag SDKs
  'cdn.cookielaw.org', 'geolocation.onetrust.com', 'consent.cookiebot.com',
  'consentcdn.cookiebot.com', 'cdn.privacy-mgmt.com', 'cmp.quantcast.com',
  'quantcast.mgr.consensu.org', 'sdk.privacy-center.org', 'consent.trustarc.com',
  'app.usercentrics.eu', 'api.usercentrics.eu', 'cdn.iubenda.com',
  // Cryptominers
  'coinhive.com', 'coin-hive.com', 'authedmine.com', 'crypto-loot.com',
  'cryptoloot.pro', 'minero.cc', 'webminepool.com', 'monerominer.rocks', 'jsecoin.com'
]);

// Fast substring pre-check matchers for the webRequest fallback path.
self.AETHER_BLOCKED_URL_MATCHERS = [
  { hint: '/pagead/', re: /\/pagead\/(?:adview|ads|interaction|lvz|conversion|js\/adsbygoogle)/i },
  { hint: 'youtube.com/', re: /youtube\.com\/(?:api\/stats\/ads|pagead\/|ptracking|get_midroll_info)/i },
  { hint: '/ad', re: /\/(?:adserver|adsystem|adnetwork|admanager|adservice|adbanner)\//i },
  { hint: '/popunder/', re: null },
  { hint: 'ad', re: /[?&](?:ad_type|ad_tag|adunit|ad_domain)=/i },
  { hint: '/prebid', re: /\/prebid(?:\.min)?\.js/i },
  { hint: '/gpt/pubads_impl', re: null },
  { hint: '/fbevents.js', re: null },
  { hint: '/gtag/js?id=aw-', re: null },
  { hint: '/collect?v=', re: /\/collect\?v=\d&[^#]*tid=G-/i }
];

self.AETHER_BLOCKED_URL_PATTERNS = [
  /\/pagead\/(?:adview|ads|interaction|lvz|conversion|js\/adsbygoogle)/i,
  /youtube\.com\/(?:api\/stats\/ads|pagead\/|ptracking|get_midroll_info)/i,
  /\/(?:adserver|adsystem|adnetwork|admanager|adservice|adbanner|popunder)\//i,
  /[?&](?:ad_type|ad_tag|adunit|ad_domain)=/i,
  /\/prebid(?:\.min)?\.js/i,
  /\/gpt\/pubads_impl/i,
  /\/fbevents\.js/i,
  /\/gtag\/js\?id=AW-/i,
  /\/collect\?v=\d&[^#]*tid=G-/i
];
