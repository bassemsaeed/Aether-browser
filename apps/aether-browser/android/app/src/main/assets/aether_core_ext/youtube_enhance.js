'use strict';

/**
 * Aether YouTube Pro Mode (runs ONLY on youtube.com / m.youtube.com):
 * 1. Main-world visibility & event protection via Gecko wrappedJSObject + exportFunction/cloneInto
 *    (CSP & Trusted-Types safe, runs at document_start, dynamically delegates to real Document.prototype
 *    getters whenever idle/paused/background-play-off so idle tabs throttle normally).
 * 2. Resilient Android PiP & Background Play pause guard: distinguishes user gestures & MediaSession
 *    pause from YouTube's automatic resize/blur/visibilitychange/fullscreenchange pauses.
 * 3. Zero document-wide MutationObserver: observes ONLY #movie_player class attribute (no subtree),
 *    re-binding on YouTube SPA navigation, and handles "Are you still watching?" on video pause events.
 */
(function () {
  if (window.__aetherYoutubePro) return;
  window.__aetherYoutubePro = true;

  let cfg = {
    adBlockEnabled: true,
    allowlisted: false,
    allowlistedHosts: null,
    youtubeAppMode: true,
    youtubeBackgroundPlay: true
  };

  // Capture REAL native Document.prototype getters before any page-world override.
  const docProto = typeof Document !== 'undefined' ? Document.prototype : null;
  const hiddenDesc = docProto ? Object.getOwnPropertyDescriptor(docProto, 'hidden') : null;
  const visDesc = docProto ? Object.getOwnPropertyDescriptor(docProto, 'visibilityState') : null;
  const origHiddenGet = hiddenDesc && typeof hiddenDesc.get === 'function' ? hiddenDesc.get : null;
  const origVisGet = visDesc && typeof visDesc.get === 'function' ? visDesc.get : null;
  const origHasFocus = docProto && typeof docProto.hasFocus === 'function' ? docProto.hasFocus : null;

  let mainWorldHookInstalled = false;
  let wasMutedBeforeAd = null;
  let desiredLoop = false;
  let pipActive = false;
  let pipEnteredAt = 0;
  let pipPreparingUntil = 0;
  let userExplicitlyPaused = false;
  let lastPlayingAt = 0;
  let lastUserGestureAt = 0;
  let lastTransitionAt = 0;
  let lastAutoResumeAt = 0;
  let autoResumeRetries = 0;
  let autoResumeWindowTimestamps = [];
  let pendingResumeTimer = null;
  let activeVideoEl = null;

  let playerObserver = null;
  let observedPlayer = null;
  let adCheckTimer = null;

  function clearPendingResumeTimer() {
    if (pendingResumeTimer !== null) {
      clearTimeout(pendingResumeTimer);
      pendingResumeTimer = null;
    }
  }

  function isActuallyHidden() {
    try {
      return origHiddenGet ? Boolean(origHiddenGet.call(document)) : false;
    } catch (_) {
      return false;
    }
  }

  function getRealVisibilityState() {
    try {
      return origVisGet ? origVisGet.call(document) : 'visible';
    } catch (_) {
      return 'visible';
    }
  }

  function isSiteAllowlisted() {
    if (typeof cfg.allowlisted === 'boolean' && !Array.isArray(cfg.allowlistedHosts)) {
      return cfg.allowlisted;
    }
    if (Array.isArray(cfg.allowlistedHosts)) {
      const h = (location.hostname || '').toLowerCase().replace(/^www\./, '');
      return cfg.allowlistedHosts.some((a) => {
        const clean = String(a || '').toLowerCase().replace(/^www\./, '');
        return clean && (h === clean || h.endsWith('.' + clean));
      });
    }
    return Boolean(cfg.allowlisted);
  }

  function getActiveVideo() {
    if (activeVideoEl && activeVideoEl.isConnected) {
      if (!activeVideoEl.paused && activeVideoEl.readyState > 1) return activeVideoEl;
    }
    const videos = document.querySelectorAll('video');
    if (!videos.length) return activeVideoEl && activeVideoEl.isConnected ? activeVideoEl : null;
    for (let i = 0; i < videos.length; i++) {
      const v = videos[i];
      if (!v.paused && !v.ended && v.readyState > 1) {
        activeVideoEl = v;
        return v;
      }
    }
    if (activeVideoEl && activeVideoEl.isConnected) return activeVideoEl;
    activeVideoEl = videos[0];
    return videos[0];
  }

  function isVideoActivelyPlaying() {
    const v = activeVideoEl && activeVideoEl.isConnected ? activeVideoEl : document.querySelector('video');
    if (!v) return false;
    return !v.paused && !v.ended && v.readyState > 1;
  }

  function isAdCurrentlyShowing() {
    const player = observedPlayer && observedPlayer.isConnected
      ? observedPlayer
      : document.getElementById('movie_player');
    return Boolean(
      player && (player.classList.contains('ad-showing') || player.classList.contains('ad-interrupting'))
    );
  }

  /**
   * Returns true ONLY when visibility spoofing should be active:
   * - PiP is active or preparing, OR youtubeBackgroundPlay is enabled
   * - AND user has not explicitly paused
   * - AND a video is actively playing, was playing within the last 3s (transition grace window),
   *   or PiP is currently active with a live non-ended video.
   * Otherwise returns false so idle/home/paused YouTube tabs throttle normally and save battery.
   */
  function shouldProtectPlayback() {
    const now = Date.now();
    const inPip = pipActive || now < pipPreparingUntil;
    if (!inPip && !cfg.youtubeBackgroundPlay) return false;
    if (userExplicitlyPaused) return false;
    if (isVideoActivelyPlaying()) return true;
    if (lastPlayingAt > 0 && (now - lastPlayingAt) < 3000) return true;
    if (inPip) {
      const v = getActiveVideo();
      if (v && !v.ended && v.readyState > 0) return true;
    }
    return false;
  }

  // --- 1. Main-World CSP/Trusted-Types-Safe Visibility & Event Protection ---
  function defineMainWorldGetter(target, prop, getterFn, pageWin) {
    if (!target) return false;
    const scope = pageWin || window;
    try {
      if (typeof cloneInto === 'function' && pageWin && pageWin.Object && pageWin.Object.defineProperty) {
        const desc = cloneInto(
          { get: getterFn, enumerable: true, configurable: true },
          scope,
          { cloneFunctions: true }
        );
        pageWin.Object.defineProperty(target, prop, desc);
        return true;
      }
      const exported = typeof exportFunction === 'function'
        ? exportFunction(getterFn, scope)
        : getterFn;
      Object.defineProperty(target, prop, {
        get: exported,
        enumerable: true,
        configurable: true
      });
      return true;
    } catch (_) {
      try {
        const exported = typeof exportFunction === 'function'
          ? exportFunction(getterFn, scope)
          : getterFn;
        Object.defineProperty(target, prop, {
          get: exported,
          enumerable: true,
          configurable: true
        });
        return true;
      } catch (__) {
        return false;
      }
    }
  }

  function defineMainWorldMethod(target, prop, fn, pageWin) {
    if (!target) return false;
    const scope = pageWin || window;
    try {
      if (typeof cloneInto === 'function' && pageWin && pageWin.Object && pageWin.Object.defineProperty) {
        const desc = cloneInto(
          { value: fn, writable: true, enumerable: true, configurable: true },
          scope,
          { cloneFunctions: true }
        );
        pageWin.Object.defineProperty(target, prop, desc);
        return true;
      }
      const exported = typeof exportFunction === 'function'
        ? exportFunction(fn, scope)
        : fn;
      Object.defineProperty(target, prop, {
        value: exported,
        writable: true,
        enumerable: true,
        configurable: true
      });
      return true;
    } catch (_) {
      try {
        const exported = typeof exportFunction === 'function'
          ? exportFunction(fn, scope)
          : fn;
        Object.defineProperty(target, prop, {
          value: exported,
          writable: true,
          enumerable: true,
          configurable: true
        });
        return true;
      } catch (__) {
        return false;
      }
    }
  }

  function installMainWorldVisibilityHook() {
    if (mainWorldHookInstalled) return;
    mainWorldHookInstalled = true;

    const hiddenGetter = function () {
      if (shouldProtectPlayback()) return false;
      return isActuallyHidden();
    };
    const visStateGetter = function () {
      if (shouldProtectPlayback()) return 'visible';
      return getRealVisibilityState();
    };
    const hasFocusFn = function () {
      if (shouldProtectPlayback()) return true;
      try {
        return origHasFocus ? origHasFocus.call(document) : true;
      } catch (_) {
        return true;
      }
    };

    try {
      const pageWin = window.wrappedJSObject || window;
      const pageDoc = document.wrappedJSObject || document;
      const pageDocProto = pageWin && pageWin.Document ? pageWin.Document.prototype : null;

      // Override on BOTH main-world Document.prototype and document instance so YouTube's
      // page scripts (whether reading document.hidden or Document.prototype descriptor) see it.
      if (pageDocProto) {
        defineMainWorldGetter(pageDocProto, 'hidden', hiddenGetter, pageWin);
        defineMainWorldGetter(pageDocProto, 'webkitHidden', hiddenGetter, pageWin);
        defineMainWorldGetter(pageDocProto, 'visibilityState', visStateGetter, pageWin);
        defineMainWorldGetter(pageDocProto, 'webkitVisibilityState', visStateGetter, pageWin);
        defineMainWorldMethod(pageDocProto, 'hasFocus', hasFocusFn, pageWin);
      }
      if (pageDoc) {
        defineMainWorldGetter(pageDoc, 'hidden', hiddenGetter, pageWin);
        defineMainWorldGetter(pageDoc, 'webkitHidden', hiddenGetter, pageWin);
        defineMainWorldGetter(pageDoc, 'visibilityState', visStateGetter, pageWin);
        defineMainWorldGetter(pageDoc, 'webkitVisibilityState', visStateGetter, pageWin);
        defineMainWorldMethod(pageDoc, 'hasFocus', hasFocusFn, pageWin);
      }

      const stopVisibilityEvent = (e) => {
        if (shouldProtectPlayback()) {
          lastTransitionAt = Date.now();
          e.stopImmediatePropagation();
          e.stopPropagation();
        }
      };

      const stopWindowBlur = (e) => {
        // Never suppress element-level blur (e.g. search inputs); only window/document blur
        const t = e.target;
        if (t !== window && t !== document && t !== pageWin && t !== pageDoc) return;
        if (shouldProtectPlayback()) {
          lastTransitionAt = Date.now();
          e.stopImmediatePropagation();
          e.stopPropagation();
        }
      };

      // Capture in content-script compartment
      for (const evt of ['visibilitychange', 'webkitvisibilitychange', 'pagehide', 'freeze']) {
        window.addEventListener(evt, stopVisibilityEvent, true);
        document.addEventListener(evt, stopVisibilityEvent, true);
      }
      window.addEventListener('blur', stopWindowBlur, true);

      // Also attach capture listeners directly on main-world targets when wrappedJSObject exists
      if (window.wrappedJSObject && typeof exportFunction === 'function') {
        const exportedStopVis = exportFunction(stopVisibilityEvent, pageWin);
        const exportedStopBlur = exportFunction(stopWindowBlur, pageWin);
        for (const evt of ['visibilitychange', 'webkitvisibilitychange', 'pagehide', 'freeze']) {
          try { pageWin.addEventListener(evt, exportedStopVis, true); } catch (_) {}
          try { pageDoc.addEventListener(evt, exportedStopVis, true); } catch (_) {}
        }
        try { pageWin.addEventListener('blur', exportedStopBlur, true); } catch (_) {}
      }
    } catch (_) {}
  }

  // --- 2. Resilient PiP / Background Pause Guard & User-Gesture Tracking ---
  function ensureVideoPlaying() {
    const v = getActiveVideo();
    if (!v) return;
    if (v.paused && !v.ended && !userExplicitlyPaused) {
      v.play().catch(() => {});
    }
  }

  function dismissStillWatchingDialogIfPresent() {
    if (!cfg.youtubeAppMode) return;
    const confirmBtn = document.querySelector(
      'yt-confirm-dialog-renderer #confirm-button button, ytm-confirm-dialog-renderer #confirm-button button'
    );
    if (!confirmBtn) return;
    const hiddenAncestor = confirmBtn.closest('[hidden], [aria-hidden="true"]');
    if (hiddenAncestor) return;
    const dialog = confirmBtn.closest('tp-yt-paper-dialog');
    if (dialog && dialog.style && dialog.style.display === 'none') return;
    confirmBtn.click();
  }

  function installMediaAndGestureListeners() {
    const markUserGesture = (e) => {
      if (e && e.isTrusted) {
        lastUserGestureAt = Date.now();
      }
    };
    document.addEventListener('pointerdown', markUserGesture, { capture: true, passive: true });
    document.addEventListener('touchstart', markUserGesture, { capture: true, passive: true });
    document.addEventListener('click', markUserGesture, { capture: true, passive: true });
    document.addEventListener('keydown', markUserGesture, { capture: true, passive: true });

    const markTransition = () => {
      lastTransitionAt = Date.now();
    };
    window.addEventListener('resize', markTransition, { passive: true });
    document.addEventListener('fullscreenchange', markTransition, { passive: true });
    document.addEventListener('webkitfullscreenchange', markTransition, { passive: true });

    document.addEventListener('play', (e) => {
      const target = e.target;
      if (!target || target.tagName !== 'VIDEO') return;
      activeVideoEl = target;
      lastPlayingAt = Date.now();
      // Only clear userExplicitlyPaused on genuine play; NEVER reset autoResumeRetries here
      // (doing so immediately on play caused infinite pause<->play oscillation loops!).
      if (Date.now() - lastAutoResumeAt > 300) {
        userExplicitlyPaused = false;
      }
      if (desiredLoop && !target.loop) target.loop = true;
      syncPlayerObserver();
    }, true);

    document.addEventListener('playing', (e) => {
      const target = e.target;
      if (!target || target.tagName !== 'VIDEO') return;
      activeVideoEl = target;
      lastPlayingAt = Date.now();
      if (Date.now() - lastAutoResumeAt > 300) {
        userExplicitlyPaused = false;
      }
      if (desiredLoop && !target.loop) target.loop = true;
    }, true);

    document.addEventListener('timeupdate', (e) => {
      const target = e.target;
      if (!target || target.tagName !== 'VIDEO' || target.paused || target.ended) return;
      const now = Date.now();
      if (now - lastPlayingAt > 800) {
        activeVideoEl = target;
        lastPlayingAt = now;
      }
      // Reset auto-resume retry budget ONLY after >= 2.5s of stable continuous playback
      if (autoResumeRetries > 0 && lastAutoResumeAt > 0 && (now - lastAutoResumeAt) >= 2500) {
        autoResumeRetries = 0;
        autoResumeWindowTimestamps = [];
      }
    }, true);

    document.addEventListener('loadedmetadata', (e) => {
      const target = e.target;
      if (!target || target.tagName !== 'VIDEO') return;
      activeVideoEl = target;
      syncPlayerObserver();
    }, true);

    document.addEventListener('ended', (e) => {
      const target = e.target;
      if (!target || target.tagName !== 'VIDEO') return;
      clearPendingResumeTimer();
      autoResumeRetries = 0;
      autoResumeWindowTimestamps = [];
    }, true);

    document.addEventListener('pause', (e) => {
      const v = e.target;
      if (!v || v.tagName !== 'VIDEO') return;

      // Handle "Are you still watching?" dialogs on pause (replaces continuous DOM observer)
      dismissStillWatchingDialogIfPresent();

      if (v.ended || userExplicitlyPaused || isAdCurrentlyShowing()) return;

      const now = Date.now();
      // Respect explicit user pause taps/clicks/keyboard shortcuts
      if (now - lastUserGestureAt < 900) {
        userExplicitlyPaused = true;
        clearPendingResumeTimer();
        return;
      }

      // While Android PiP is active, Kotlin's GeckoEngineController is the single authoritative
      // PiP recovery owner — never race against native pause/play controls or fight audio focus!
      if (pipActive) {
        return;
      }

      const inPreparingWindow = now < pipPreparingUntil;
      const inProtectedTransition =
        inPreparingWindow ||
        (cfg.youtubeBackgroundPlay && (isActuallyHidden() || (now - lastTransitionAt < 2500)));
      const wasRecentlyPlaying = lastPlayingAt > 0 && (now - lastPlayingAt < 4000);

      // Sliding-window circuit breaker: if >= 2 auto-resumes already happened in 4s, stop fighting!
      autoResumeWindowTimestamps = autoResumeWindowTimestamps.filter((ts) => (now - ts) < 4000);
      if (autoResumeWindowTimestamps.length >= 2) {
        clearPendingResumeTimer();
        return;
      }

      if (inProtectedTransition && (inPreparingWindow || wasRecentlyPlaying) && autoResumeRetries < 2) {
        autoResumeRetries++;
        autoResumeWindowTimestamps.push(now);
        clearPendingResumeTimer();
        const attemptDelay = autoResumeRetries === 1 ? 140 : 320;
        pendingResumeTimer = setTimeout(() => {
          pendingResumeTimer = null;
          if (!userExplicitlyPaused && !pipActive && v.isConnected && v.paused && !v.ended && shouldProtectPlayback()) {
            lastAutoResumeAt = Date.now();
            v.play().catch(() => {});
          }
        }, attemptDelay);
      }
    }, true);
  }

  // --- 3. Native YouTube App Polish & Pure-Video PiP CSS (Guarded, Zero :has()) ---
  function applyYoutubeCss() {
    let style = document.getElementById('aether-yt-pro-css');
    if (!cfg.youtubeAppMode) {
      if (style) style.remove();
      return;
    }

    const adCss = (cfg.adBlockEnabled && !isSiteAllowlisted())
      ? `
        ytm-mealbar-promo-renderer,
        ytm-promoted-sparkles-web-renderer,
        ytm-promoted-video-renderer,
        ytm-companion-ad-renderer,
        ytm-in-feed-ad-layout-renderer,
        ytm-ad-slot-renderer,
        ytd-ad-slot-renderer,
        ytd-promoted-sparkles-web-renderer,
        #player-ads,
        .ytp-ad-overlay-container,
        .ytp-ad-message-container,
        .ytm-autonav-bar-upsell,
        .ad-interrupting .ytp-ad-player-overlay {
          display: none !important;
        }
      `
      : '';

    const css = `
      ${adCss}
      /* Remove "Open App" & "Try Premium" nags (no :has() ancestor invalidation) */
      .open-in-app-button,
      a[href^="intent://"],
      ytm-mobile-topbar-renderer .mobile-topbar-header-endpoint[href^="intent://"],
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

    if (!style) {
      style = document.createElement('style');
      style.id = 'aether-yt-pro-css';
      style.textContent = css;
      (document.head || document.documentElement).appendChild(style);
    } else if (style.textContent !== css) {
      style.textContent = css;
    }
  }

  // --- 4. Single-Node #movie_player Ad Observer (NO subtree, NO document-wide observer) ---
  function clearAdTimer() {
    if (adCheckTimer !== null) {
      clearTimeout(adCheckTimer);
      adCheckTimer = null;
    }
  }

  function disconnectPlayerObserver() {
    clearAdTimer();
    if (playerObserver) {
      playerObserver.disconnect();
      playerObserver = null;
    }
    observedPlayer = null;
  }

  function checkPlayerAd() {
    if (!cfg.adBlockEnabled || isSiteAllowlisted()) {
      clearAdTimer();
      return;
    }

    const player = observedPlayer && observedPlayer.isConnected
      ? observedPlayer
      : document.getElementById('movie_player');
    if (!player) {
      clearAdTimer();
      return;
    }

    const adActive =
      player.classList.contains('ad-showing') ||
      player.classList.contains('ad-interrupting');

    if (!adActive) {
      clearAdTimer();
      if (wasMutedBeforeAd !== null) {
        const v = player.querySelector('video') || getActiveVideo();
        if (v) v.muted = wasMutedBeforeAd;
        wasMutedBeforeAd = null;
      }
      return;
    }

    // Only query indexed skip-button selectors INSIDE playerEl while ad is active
    const skip = player.querySelector(
      '.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-ad-skip-button-slot button'
    );
    if (skip) skip.click();

    const adVideo = player.querySelector('video');
    if (adVideo && Number.isFinite(adVideo.duration) && adVideo.duration > 0) {
      if (wasMutedBeforeAd === null) {
        wasMutedBeforeAd = adVideo.muted;
      }
      adVideo.muted = true;
      try {
        adVideo.currentTime = adVideo.duration;
      } catch (_) {}
    }

    if (adCheckTimer === null) {
      adCheckTimer = setTimeout(() => {
        adCheckTimer = null;
        checkPlayerAd();
      }, 250);
    }
  }

  function syncPlayerObserver() {
    if (!cfg.adBlockEnabled || isSiteAllowlisted()) {
      disconnectPlayerObserver();
      return;
    }

    const player = document.getElementById('movie_player');
    if (!player) {
      if (observedPlayer && !observedPlayer.isConnected) {
        disconnectPlayerObserver();
      }
      return;
    }

    if (player === observedPlayer && playerObserver) {
      checkPlayerAd();
      return;
    }

    disconnectPlayerObserver();
    observedPlayer = player;
    try {
      playerObserver = new MutationObserver(checkPlayerAd);
      // Single-node class attribute observer only (NO subtree!)
      playerObserver.observe(player, {
        attributes: true,
        attributeFilter: ['class']
      });
    } catch (_) {}
    checkPlayerAd();
  }

  function installSpaNavigationHooks() {
    const onNav = () => {
      syncPlayerObserver();
    };
    window.addEventListener('yt-navigate-finish', onNav, { passive: true });
    window.addEventListener('state-navigateend', onNav, { passive: true });
    window.addEventListener('yt-page-data-updated', onNav, { passive: true });
    window.addEventListener('popstate', onNav, { passive: true });
  }

  function syncFromConfig(next) {
    if (!next || typeof next !== 'object') return;
    if (typeof next.adBlockEnabled === 'boolean') cfg.adBlockEnabled = next.adBlockEnabled;
    if (typeof next.allowlisted === 'boolean') {
      cfg.allowlisted = next.allowlisted;
      cfg.allowlistedHosts = null;
    } else if (Array.isArray(next.allowlistedHosts)) {
      cfg.allowlistedHosts = next.allowlistedHosts;
    }
    if (typeof next.youtubeAppMode === 'boolean') cfg.youtubeAppMode = next.youtubeAppMode;
    if (typeof next.youtubeBackgroundPlay === 'boolean') {
      cfg.youtubeBackgroundPlay = next.youtubeBackgroundPlay;
    }
    if (typeof next.pipActive === 'boolean' && next.pipActive !== pipActive) {
      applyPipState(next.pipActive, false);
    }
    applyYoutubeCss();
    syncPlayerObserver();
  }

  function applyPipState(active, preparing) {
    const now = Date.now();
    lastTransitionAt = now;
    if (active) {
      pipPreparingUntil = now + 4000;
      if (preparing) {
        // Pre-arm protection BEFORE Android's onPause/resize fires, without flashing PiP CSS yet
        return;
      }
      const wasAlreadyPip = pipActive;
      pipActive = true;
      pipEnteredAt = now;
      clearPendingResumeTimer();
      document.documentElement.classList.add('aether-yt-pip');
      if (!wasAlreadyPip) {
        userExplicitlyPaused = false;
        autoResumeRetries = 0;
        autoResumeWindowTimestamps = [];
        // Let Kotlin's GeckoEngineController own recovery; only nudge once if paused at entry
        pendingResumeTimer = setTimeout(() => {
          pendingResumeTimer = null;
          if (pipActive && !userExplicitlyPaused) ensureVideoPlaying();
        }, 180);
      }
    } else {
      pipActive = false;
      pipPreparingUntil = 0;
      userExplicitlyPaused = false;
      autoResumeRetries = 0;
      autoResumeWindowTimestamps = [];
      clearPendingResumeTimer();
      document.documentElement.classList.remove('aether-yt-pip');
    }
  }

  // --- 5. Handle Config Updates, PiP Mode & Native YouTube Commands ---
  browser.runtime.onMessage.addListener((msg, sender) => {
    if (sender && sender.id && browser.runtime && browser.runtime.id && sender.id !== browser.runtime.id) {
      return;
    }
    if (!msg || typeof msg !== 'object') return;

    if (msg.type === 'configUpdate' && msg.config) {
      syncFromConfig(msg.config);
      return;
    }

    if (msg.type === 'pipMode' || msg.type === 'pipState') {
      applyPipState(Boolean(msg.active), Boolean(msg.preparing));
      return;
    }

    if (msg.type === 'youtubeCmd') {
      const v = getActiveVideo();
      if (!v) return;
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
          if (!userExplicitlyPaused && v.paused && !v.ended) {
            lastAutoResumeAt = Date.now();
            v.play().catch(() => {});
          }
          break;
        case 'play':
          clearPendingResumeTimer();
          userExplicitlyPaused = false;
          autoResumeRetries = 0;
          autoResumeWindowTimestamps = [];
          lastPlayingAt = Date.now();
          v.play().catch(() => {});
          break;
        case 'pause':
          clearPendingResumeTimer();
          userExplicitlyPaused = true;
          v.pause();
          break;
        case 'playPause':
          clearPendingResumeTimer();
          if (v.paused) {
            userExplicitlyPaused = false;
            autoResumeRetries = 0;
            autoResumeWindowTimestamps = [];
            lastPlayingAt = Date.now();
            v.play().catch(() => {});
          } else {
            userExplicitlyPaused = true;
            v.pause();
          }
          break;
      }
    }
  });

  // Install dynamic main-world visibility & media hooks immediately at document_start.
  installMainWorldVisibilityHook();
  installMediaAndGestureListeners();
  installSpaNavigationHooks();

  browser.runtime.sendMessage({ type: 'getConfig', scope: 'youtube' }).then((res) => {
    if (res && res.config) syncFromConfig(res.config);
  }).catch(() => {});

  const onReady = () => {
    applyYoutubeCss();
    syncPlayerObserver();
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', onReady, { once: true });
  } else {
    onReady();
  }
})();
