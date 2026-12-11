'use strict';

/**
 * Aether YouTube Pro Mode (runs ONLY on youtube.com / m.youtube.com):
 * 1. Respects user settings live (youtubeAppMode, youtubeBackgroundPlay, adBlockEnabled, allowlist).
 * 2. CSP-safe Background Playback using Firefox/Gecko wrappedJSObject (no inline script blocked by Trusted Types).
 * 3. Pure-Video PiP Mode: expands ONLY the <video> edge-to-edge in Android Picture-in-Picture.
 * 4. Native YouTube App Look & Feel + Ad Skipper that cleanly restores previous video mute state.
 */
(function () {
  if (window.__aetherYoutubePro) return;
  window.__aetherYoutubePro = true;

  let cfg = {
    adBlockEnabled: true,
    allowlistedHosts: [],
    youtubeAppMode: true,
    youtubeBackgroundPlay: true
  };

  let bgHookInstalled = false;
  let wasMutedBeforeAd = null;
  let desiredLoop = false;
  let pipActive = false;
  let pipEnteredAt = 0;
  let userPausedInPip = false;
  const hookedVideos = new WeakSet();

  function attachPipPauseGuard(v) {
    if (!v || hookedVideos.has(v)) return;
    hookedVideos.add(v);
    v.addEventListener('pause', () => {
      // YouTube's mobile web player often pauses automatically during window resize/blur
      // when entering Android PiP. Re-resume unless user explicitly paused.
      if (pipActive && !userPausedInPip && !v.ended && (Date.now() - pipEnteredAt < 2500)) {
        setTimeout(() => {
          if (pipActive && !userPausedInPip && v.paused && !v.ended) {
            v.play().catch(() => {});
          }
        }, 60);
      }
    });
  }

  function ensureVideoPlaying() {
    const v = getActiveVideo();
    if (!v) return;
    attachPipPauseGuard(v);
    if (v.paused && !v.ended && !userPausedInPip) {
      v.play().catch(() => {});
    }
  }

  function isSiteAllowlisted() {
    const h = (location.hostname || '').toLowerCase().replace(/^www\./, '');
    return (cfg.allowlistedHosts || []).some((a) => {
      const clean = String(a || '').toLowerCase().replace(/^www\./, '');
      return clean && (h === clean || h.endsWith('.' + clean));
    });
  }

  // --- 1. CSP-Safe Background Playback Hook (Gecko wrappedJSObject) ---
  function installBackgroundPlayHook() {
    if (bgHookInstalled || !cfg.youtubeBackgroundPlay) return;
    bgHookInstalled = true;
    try {
      const pageDoc = document.wrappedJSObject || document;
      const pageWin = window.wrappedJSObject || window;
      const exportFn = typeof exportFunction === 'function' ? exportFunction : (fn) => fn;

      Object.defineProperty(pageDoc, 'hidden', {
        get: exportFn(() => (cfg.youtubeBackgroundPlay ? false : false), pageWin),
        configurable: true
      });
      Object.defineProperty(pageDoc, 'webkitHidden', {
        get: exportFn(() => false, pageWin),
        configurable: true
      });
      Object.defineProperty(pageDoc, 'visibilityState', {
        get: exportFn(() => 'visible', pageWin),
        configurable: true
      });
      Object.defineProperty(pageDoc, 'webkitVisibilityState', {
        get: exportFn(() => 'visible', pageWin),
        configurable: true
      });

      const stopVis = (e) => {
        if (cfg.youtubeBackgroundPlay) {
          e.stopImmediatePropagation();
        }
      };
      window.addEventListener('visibilitychange', stopVis, true);
      document.addEventListener('visibilitychange', stopVis, true);
      window.addEventListener('webkitvisibilitychange', stopVis, true);
      window.addEventListener('pagehide', stopVis, true);
    } catch (_) {}
  }

  // --- 2. Native YouTube App Polish & Pure-Video PiP CSS ---
  function applyYoutubeCss() {
    let style = document.getElementById('aether-yt-pro-css');
    if (!cfg.youtubeAppMode) {
      if (style) style.remove();
      return;
    }
    if (!style) {
      style = document.createElement('style');
      style.id = 'aether-yt-pro-css';
      (document.head || document.documentElement).appendChild(style);
    }
    const adCss = (cfg.adBlockEnabled && !isSiteAllowlisted())
      ? `
        ytm-mealbar-promo-renderer,
        ytm-promoted-sparkles-web-renderer,
        ytm-promoted-video-renderer,
        ytm-companion-ad-renderer,
        ytm-in-feed-ad-layout-renderer,
        ytm-ad-slot-renderer,
        .ytm-autonav-bar-upsell,
        .ad-interrupting .ytp-ad-player-overlay {
          display: none !important;
        }
      `
      : '';

    style.textContent = `
      ${adCss}
      /* Remove "Open App" & "Try Premium" nags */
      .open-in-app-button,
      a[href*="intent://"],
      ytm-mobile-topbar-renderer .mobile-topbar-header-endpoint[aria-label*="Open App"],
      tp-yt-paper-dialog:has(ytm-upsell-dialog-renderer),
      ytm-upsell-dialog-renderer {
        display: none !important;
      }

      /* Smooth native-app sticky video player on watch pages */
      html:not(.aether-yt-pip) #player-container-id {
        position: sticky !important;
        top: 0 !important;
        z-index: 50 !important;
        background: #000 !important;
      }

      /* Clean bottom breathing space so Aether YouTube bar never covers tabs */
      body {
        padding-bottom: 68px !important;
      }

      /* === ANDROID PICTURE-IN-PICTURE PURE VIDEO MODE === */
      html.aether-yt-pip,
      html.aether-yt-pip body {
        overflow: hidden !important;
        background: #000 !important;
        margin: 0 !important;
        padding: 0 !important;
        width: 100vw !important;
        height: 100vh !important;
      }
      html.aether-yt-pip ytm-mobile-topbar-renderer,
      html.aether-yt-pip ytm-pivot-bar-renderer,
      html.aether-yt-pip ytm-watch-metadata,
      html.aether-yt-pip ytm-item-section-renderer,
      html.aether-yt-pip ytm-single-column-watch-next-results-renderer > :not(#player-container-id),
      html.aether-yt-pip .player-controls-content,
      html.aether-yt-pip .ytp-chrome-top,
      html.aether-yt-pip .ytp-chrome-bottom {
        display: none !important;
        opacity: 0 !important;
        pointer-events: none !important;
      }
      html.aether-yt-pip #player-container-id,
      html.aether-yt-pip #movie_player,
      html.aether-yt-pip .html5-video-player,
      html.aether-yt-pip .html5-video-container {
        position: fixed !important;
        inset: 0 !important;
        width: 100vw !important;
        height: 100vh !important;
        max-height: 100vh !important;
        z-index: 2147483646 !important;
        background: #000 !important;
        margin: 0 !important;
        padding: 0 !important;
      }
      html.aether-yt-pip video {
        position: fixed !important;
        inset: 0 !important;
        width: 100vw !important;
        height: 100vh !important;
        object-fit: contain !important;
        background: #000 !important;
        z-index: 2147483647 !important;
      }
    `;
  }

  function getActiveVideo() {
    const videos = Array.from(document.querySelectorAll('video'));
    if (!videos.length) return null;
    return videos.find((v) => !v.paused && v.readyState > 1) || videos[0];
  }

  // --- 3. Event-Driven Ad & Nag Guard (Zero Idle CPU Polling!) ---
  let sweepScheduled = false;
  let adCheckTimer = null;

  function runAdAndNagSweep() {
    sweepScheduled = false;
    let adActive = false;

    if (cfg.adBlockEnabled && !isSiteAllowlisted()) {
      const skip = document.querySelector(
        '.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern, button[class*="skip-ad"]'
      );
      if (skip) skip.click();

      const adVideo = document.querySelector('.ad-showing video, .ad-interrupting video');
      if (adVideo && Number.isFinite(adVideo.duration) && adVideo.duration > 0) {
        adActive = true;
        if (wasMutedBeforeAd === null) {
          wasMutedBeforeAd = adVideo.muted;
        }
        adVideo.muted = true;
        adVideo.currentTime = adVideo.duration;
      } else if (wasMutedBeforeAd !== null) {
        const v = getActiveVideo();
        if (v) v.muted = wasMutedBeforeAd;
        wasMutedBeforeAd = null;
      }
    }

    if (cfg.youtubeAppMode) {
      const confirmBtn = document.querySelector('yt-confirm-dialog-renderer #confirm-button button');
      if (confirmBtn) confirmBtn.click();
    }

    // Only poll rapidly while an ad is actively interrupting playback
    if (adActive) {
      if (!adCheckTimer) {
        adCheckTimer = setTimeout(() => {
          adCheckTimer = null;
          runAdAndNagSweep();
        }, 250);
      }
    }
  }

  function scheduleSweep() {
    if (sweepScheduled) return;
    sweepScheduled = true;
    setTimeout(runAdAndNagSweep, 180);
  }

  function startAdAndNagSweeper() {
    runAdAndNagSweep();
    try {
      const obs = new MutationObserver(scheduleSweep);
      obs.observe(document.documentElement, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ['class']
      });
    } catch (_) {
      setInterval(runAdAndNagSweep, 1200);
    }
  }

  function syncFromConfig(next) {
    if (!next || typeof next !== 'object') return;
    cfg = Object.assign({}, cfg, next);
    if (cfg.youtubeBackgroundPlay) {
      installBackgroundPlayHook();
    }
    applyYoutubeCss();
  }

  // --- 4. Handle Config Updates, PiP Mode & Native YouTube Commands ---
  browser.runtime.onMessage.addListener((msg) => {
    if (!msg || typeof msg !== 'object') return;

    if (msg.type === 'configUpdate' && msg.config) {
      syncFromConfig(msg.config);
      return;
    }

    if (msg.type === 'pipMode') {
      pipActive = Boolean(msg.active);
      if (pipActive) {
        pipEnteredAt = Date.now();
        userPausedInPip = false;
        document.documentElement.classList.add('aether-yt-pip');
        ensureVideoPlaying();
        setTimeout(ensureVideoPlaying, 160);
        setTimeout(ensureVideoPlaying, 520);
      } else {
        userPausedInPip = false;
        document.documentElement.classList.remove('aether-yt-pip');
      }
      return;
    }

    if (msg.type === 'youtubeCmd') {
      const v = getActiveVideo();
      if (!v) return;
      attachPipPauseGuard(v);
      switch (msg.cmd) {
        case 'setSpeed': {
          const rate = parseFloat(msg.value);
          if (Number.isFinite(rate) && rate >= 0.25 && rate <= 3.0) {
            v.playbackRate = rate;
          }
          break;
        }
        case 'setLoop':
          desiredLoop = Boolean(msg.value);
          v.loop = desiredLoop;
          break;
        case 'toggleLoop':
          desiredLoop = !v.loop;
          v.loop = desiredLoop;
          break;
        case 'seekBy': {
          const delta = Number(msg.seconds !== undefined ? msg.seconds : (msg.value || 0));
          if (Number.isFinite(delta)) {
            v.currentTime = Math.max(0, v.currentTime + delta);
          }
          break;
        }
        case 'ensurePlay':
          if (!userPausedInPip && v.paused && !v.ended) {
            v.play().catch(() => {});
          }
          break;
        case 'play':
          userPausedInPip = false;
          v.play().catch(() => {});
          break;
        case 'pause':
          userPausedInPip = true;
          v.pause();
          break;
        case 'playPause':
          if (v.paused) {
            userPausedInPip = false;
            v.play().catch(() => {});
          } else {
            userPausedInPip = true;
            v.pause();
          }
          break;
      }
    }
  });

  installBackgroundPlayHook();
  browser.runtime.sendMessage({ type: 'getConfig' }).then((res) => {
    if (res && res.config) syncFromConfig(res.config);
  }).catch(() => {});

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => {
      applyYoutubeCss();
      startAdAndNagSweeper();
    }, { once: true });
  } else {
    applyYoutubeCss();
    startAdAndNagSweeper();
  }
})();
