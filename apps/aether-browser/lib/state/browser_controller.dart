import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/browser_models.dart';
import '../services/gecko_bridge.dart';

export '../models/browser_models.dart'
    show
        ActiveTabChromeState,
        BackgroundMediaState,
        GlanceOverlayState,
        LayoutModeState;

// Top-level isolate helpers (never capture controller state).
String _encodeJsonTopLevel(Map<String, dynamic> payload) => jsonEncode(payload);

Map<String, dynamic>? _decodeJsonTopLevel(String raw) {
  final decoded = jsonDecode(raw);
  return decoded is Map<String, dynamic> ? decoded : null;
}

Future<void> _atomicWriteJsonFileTopLevel(
  ({String path, Map<String, dynamic> payload}) args,
) async {
  final file = File(args.path);
  final parent = file.parent;
  if (!parent.existsSync()) {
    parent.createSync(recursive: true);
  }
  final tmp = File('${args.path}.tmp');
  final encoded = jsonEncode(args.payload);
  await tmp.writeAsString(encoded, flush: true);
  await tmp.rename(args.path);
}

Future<Map<String, dynamic>?> _readJsonFileTopLevel(String path) async {
  final file = File(path);
  if (!file.existsSync()) return null;
  final raw = await file.readAsString();
  if (raw.isEmpty) return null;
  final decoded = jsonDecode(raw);
  return decoded is Map<String, dynamic> ? decoded : null;
}

class OmniboxSuggestion {
  const OmniboxSuggestion({
    required this.type,
    required this.title,
    required this.subtitle,
    required this.url,
    this.tabId,
    this.commandId,
  });

  final String type; // tab | bookmark | history | url | search | command
  final String title;
  final String subtitle;
  final String url;
  final String? tabId;
  final String? commandId;
}

class PendingExtensionInstall {
  const PendingExtensionInstall({
    required this.requestId,
    required this.name,
    required this.version,
    required this.permissions,
  });

  final String requestId;
  final String name;
  final String version;
  final List<String> permissions;
}

class PendingJsPrompt {
  const PendingJsPrompt({
    required this.promptId,
    required this.type,
    required this.title,
    required this.message,
    this.defaultValue = '',
    this.choices = const [],
  });

  final String promptId;
  final String type;
  final String title;
  final String message;
  final String defaultValue;
  final List<String> choices;
}

class PageContextMenuEvent {
  const PageContextMenuEvent({
    required this.tabId,
    this.linkUrl = '',
    this.title = '',
    this.imageUrl = '',
  });

  final String tabId;
  final String linkUrl;
  final String title;
  final String imageUrl;
}

class BrowserController extends ChangeNotifier with WidgetsBindingObserver {
  BrowserController({
    GeckoBridge? bridge,
    Directory? storageDirectory,
    this.observeLifecycle = true,
  })  : _bridge = bridge ?? GeckoBridge.instance,
        _storageDirOverride = storageDirectory;

  final GeckoBridge _bridge;
  final Directory? _storageDirOverride;
  final bool observeLifecycle;
  final Random _rng = Random();

  static const _kLegacyStorageKey = 'aether_zen_state_v2';
  static const _kSliceBootKey = 'aether_slice_boot_v3';
  static const _kSliceHistoryKey = 'aether_slice_history_v3';
  static const _kSliceLibraryKey = 'aether_slice_library_v3';
  static const _kSliceExtensionsKey = 'aether_slice_extensions_v3';

  static const int _kHistoryCap = 500;
  static const int _kDownloadsCap = 100;
  static const int _kBlockedDomainsCap = 50;

  // Hoisted static RegExp constants (zero per-keystroke RegExp recompilation).
  static final RegExp _ipv4RegExp =
      RegExp(r'^\d{1,3}(\.\d{1,3}){3}(:\d+)?(/.*)?$');
  static final RegExp _domainRegExp =
      RegExp(r'^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+([/:?#].*)?$');

  static const Set<String> _trackingParams = {
    'utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content',
    'utm_id', 'fbclid', 'gclid', 'dclid', 'msclkid', 'yclid', 'igshid',
    'mc_cid', 'mc_eid', 'si', 'ref_src', 'ref_url', 'spm', '_hsenc',
    '_hsmi', 'mkt_tok', 'vero_id', 'oly_anon_id', 'oly_enc_id',
  };

  bool _initialized = false;
  bool get initialized => _initialized;

  List<BrowserSpace> _spaces = [];
  List<TabFolder> _folders = [];
  List<BrowserTab> _tabs = [];
  final List<BrowserTab> _closedTabs = [];
  List<SpeedDialItem> _speedDials = [];
  List<BookmarkItem> _bookmarks = [];
  List<HistoryEntry> _history = [];
  List<DownloadItem> _downloads = [];
  List<UserscriptRule> _userscripts = [];
  List<InstalledExtension> _extensions = [];

  // Built-in uBlock-class Ad Blocker & Zen Boosts/Zapper state
  List<String> _allowlistedHosts = [];
  List<String> _customFilterRules = [];
  Map<String, bool> _forceDarkSites = {};
  Map<String, List<String>> _zappedSelectors = {};
  Map<String, SiteBoost> _boosts = {};
  BrowserSettings _settings = const BrowserSettings();

  // O(1) derived indices & caches (invalidated ONLY on structural mutations)
  final Map<String, BrowserTab> _tabsById = {};
  final Map<String, int> _tabIndexById = {};
  final Map<String, BrowserSpace> _spacesById = {};
  final Set<String> _bookmarkedUrls = {};
  final Set<String> _allowlistedHostSet = {};
  final Map<String, List<BrowserTab>> _tabsBySpaceCache = {};
  List<BrowserTab>? _essentialTabsCache;
  int _warmTabCount = 0;
  int _sleepingTabCount = 0;
  final Map<String, RegExp?> _routingRegExpCache = {};

  String _activeSpaceId = '';
  String _activeTabId = '';
  int _totalTrackersBlocked = 0;
  bool _bottomBarHidden = false;
  bool _findBarOpen = false;
  bool _isFullScreen = false;
  int _overlayHideCount = 0;
  bool _zapperActive = false;

  // Scoped ValueNotifiers prevent unrelated rebuild storms across BrowserShell & chrome
  final ValueNotifier<({String themeMode, int accent})> themeNotifier =
      ValueNotifier((themeMode: 'dark', accent: 0xFF8C9EFF));
  final ValueNotifier<int> progressNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> blockedCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<String?> bannerNotifier = ValueNotifier<String?>(null);

  final ValueNotifier<ActiveTabChromeState> activeTabChromeNotifier =
      ValueNotifier<ActiveTabChromeState>(const ActiveTabChromeState());
  final ValueNotifier<LayoutModeState> layoutModeNotifier =
      ValueNotifier<LayoutModeState>(const LayoutModeState());
  final ValueNotifier<double> splitRatioNotifier = ValueNotifier<double>(0.5);
  final ValueNotifier<bool> bottomBarHiddenNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<GlanceOverlayState> glanceNotifier =
      ValueNotifier<GlanceOverlayState>(const GlanceOverlayState());
  final ValueNotifier<BackgroundMediaState> mediaNotifier =
      ValueNotifier<BackgroundMediaState>(const BackgroundMediaState());
  final ValueNotifier<int> downloadsVersionNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> tabsVersionNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> activeSpaceTabCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> alertsVersionNotifier = ValueNotifier<int>(0);

  // PiP & YouTube Pro / Global Media playback state
  bool _isInPipMode = false;
  bool _isMediaPlaying = false;
  bool _isMediaMuted = false;
  String _mediaTitle = '';
  String _mediaArtist = '';
  String _mediaTabId = '';
  double _youtubeSpeed = 1.0;
  bool _youtubeLoop = false;

  // Zen Split View state
  String? _splitTabId;
  bool _splitSideBySide = false;
  double _splitRatio = 0.5;

  // Zen Glance floating link preview state
  String? _glanceUrl;
  String _glanceTitle = '';
  bool _glanceLoading = false;
  int _glanceProgress = 0;
  bool _glanceCanGoBack = false;
  bool _extensionPopupOpen = false;

  // Zen Locked Spaces session unlock state (auto-relocks after 5m inactivity)
  final Set<String> _unlockedSpaceIds = {};
  Timer? _spaceRelockTimer;

  PendingExtensionInstall? _pendingExtensionInstall;
  final List<PendingJsPrompt> _jsPromptQueue = [];
  PageContextMenuEvent? _pendingContextMenu;

  // Persistence state: per-slice dirty flags, atomic file storage, coalescing lock
  Directory? _storageDir;
  bool _migratedFromLegacy = false;
  bool _dirtyBoot = false;
  bool _dirtyHistory = false;
  bool _dirtyLibrary = false;
  bool _dirtyExtensions = false;
  bool _hydratedHistory = false;
  bool _hydratedLibrary = false;
  bool _hydratedExtensions = false;
  bool _isSaving = false;
  bool _savePending = false;
  Future<void>? _hydrationFuture;
  bool _observingLifecycle = false;

  StreamSubscription<Map<Object?, Object?>>? _eventSub;
  Timer? _persistTimer;
  Timer? _statsPersistTimer;
  Timer? _sleepTimer;
  Timer? _bannerTimer;
  Timer? _findDebounceTimer;
  String _lastFindQuery = '';
  bool _disposed = false;

  // --- Diagnostics for tests ---
  @visibleForTesting
  bool get hasDirtyBoot => _dirtyBoot;
  @visibleForTesting
  bool get hasDirtyHistory => _dirtyHistory;
  @visibleForTesting
  bool get hasDirtyLibrary => _dirtyLibrary;
  @visibleForTesting
  bool get hasDirtyExtensions => _dirtyExtensions;

  // --- Getters (Zero-copy UnmodifiableListView / UnmodifiableMapView) ---
  bool get isInPipMode => _isInPipMode;
  bool get isMediaPlaying => _isMediaPlaying;
  bool get isMediaMuted => _isMediaMuted;
  String get mediaTitle => _mediaTitle;
  String get mediaArtist => _mediaArtist;
  String get mediaTabId => _mediaTabId;
  bool get isMediaPlayingInBackground =>
      _isMediaPlaying &&
      _mediaTabId.isNotEmpty &&
      _mediaTabId != _activeTabId &&
      _tabsById.containsKey(_mediaTabId);
  double get youtubeSpeed => _youtubeSpeed;
  bool get youtubeLoop => _youtubeLoop;

  List<BrowserSpace> get spaces => UnmodifiableListView(_spaces);
  List<TabFolder> get folders => UnmodifiableListView(_folders);
  List<BrowserTab> get allTabs => UnmodifiableListView(_tabs);
  List<BrowserTab> get closedTabs => UnmodifiableListView(_closedTabs);
  List<SpeedDialItem> get speedDials => UnmodifiableListView(_speedDials);
  List<BookmarkItem> get bookmarks => UnmodifiableListView(_bookmarks);
  List<HistoryEntry> get history => UnmodifiableListView(_history);
  List<DownloadItem> get downloads => UnmodifiableListView(_downloads);
  List<UserscriptRule> get userscripts => UnmodifiableListView(_userscripts);
  List<InstalledExtension> get extensions => UnmodifiableListView(_extensions);
  List<String> get allowlistedHosts => UnmodifiableListView(_allowlistedHosts);
  List<String> get customFilterRules =>
      UnmodifiableListView(_customFilterRules);
  Map<String, bool> get forceDarkSites => UnmodifiableMapView(_forceDarkSites);
  Map<String, List<String>> get zappedSelectors =>
      UnmodifiableMapView(_zappedSelectors);
  Map<String, SiteBoost> get boosts => UnmodifiableMapView(_boosts);
  BrowserSettings get settings => _settings;

  String get activeSpaceId => _activeSpaceId;
  String get activeTabId => _activeTabId;
  int get totalTrackersBlocked => _totalTrackersBlocked;
  bool get bottomBarHidden => _bottomBarHidden;
  bool get findBarOpen => _findBarOpen;
  bool get isFullScreen => _isFullScreen;
  bool get engineOverlayHidden => _overlayHideCount > 0;
  bool get zapperActive => _zapperActive;
  String? get statusBanner => bannerNotifier.value;

  String? get splitTabId => _splitTabId;
  bool get isSplitViewActive =>
      _splitTabId != null && _tabsById.containsKey(_splitTabId!);
  bool get splitSideBySide => _splitSideBySide;
  double get splitRatio => _splitRatio;
  BrowserTab? get splitTab =>
      _splitTabId == null ? null : _tabsById[_splitTabId!];

  String? get glanceUrl => _glanceUrl;
  bool get isGlanceOpen => _glanceUrl != null && _glanceUrl!.isNotEmpty;
  String get glanceTitle => _glanceTitle;
  bool get glanceLoading => _glanceLoading;
  int get glanceProgress => _glanceProgress;

  PendingExtensionInstall? get pendingExtensionInstall =>
      _pendingExtensionInstall;
  PendingJsPrompt? get pendingJsPrompt =>
      _jsPromptQueue.isEmpty ? null : _jsPromptQueue.first;
  PageContextMenuEvent? get pendingContextMenu => _pendingContextMenu;
  bool get glanceCanGoBack => _glanceCanGoBack;
  bool get isExtensionPopupOpen => _extensionPopupOpen;
  bool hasTab(String tabId) => _tabsById.containsKey(tabId);

  BrowserSpace get activeSpace => _spacesById[_activeSpaceId] ?? _spaces.first;

  BrowserTab get activeTab => _tabsById[_activeTabId] ?? _tabs.first;

  /// Zen Essentials: global super-pinned tiles shared across all normal spaces.
  List<BrowserTab> get essentialTabs {
    final cached = _essentialTabsCache;
    if (cached != null) return UnmodifiableListView(cached);
    final list = _tabs.where((t) => t.isEssential && !t.isPrivate).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _essentialTabsCache = list;
    return UnmodifiableListView(list);
  }

  List<BrowserTab> tabsInSpace(String spaceId) {
    final cached = _tabsBySpaceCache[spaceId];
    if (cached != null) return UnmodifiableListView(cached);
    final list =
        _tabs.where((t) => t.spaceId == spaceId && !t.isEssential).toList()
          ..sort((a, b) {
            if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
            return a.sortOrder.compareTo(b.sortOrder);
          });
    _tabsBySpaceCache[spaceId] = list;
    return UnmodifiableListView(list);
  }

  List<BrowserTab> get activeSpaceTabs => tabsInSpace(_activeSpaceId);

  int tabCountInSpace(String spaceId) => tabsInSpace(spaceId).length;

  int get activeSpaceTabCount => tabCountInSpace(_activeSpaceId);

  List<TabFolder> foldersInSpace(String spaceId, {String? parentFolderId}) {
    final list = _folders
        .where((f) =>
            f.spaceId == spaceId && f.parentFolderId == parentFolderId)
        .toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  List<TabFolder> allFoldersInSpace(String spaceId) {
    final list = _folders.where((f) => f.spaceId == spaceId).toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  bool isSpaceCurrentlyLocked(BrowserSpace space) =>
      space.isLocked && !_unlockedSpaceIds.contains(space.id);

  int get warmTabCount => _warmTabCount;

  int get sleepingTabCount => _sleepingTabCount;

  bool isBookmarked(String url) =>
      !url.startsWith('aether://') && _bookmarkedUrls.contains(url);

  String hostOf(String url) {
    if (url.isEmpty || url == kHomeUrl || url == 'about:blank') return '';
    final h = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return h.startsWith('www.') ? h.substring(4) : h;
  }

  bool isSiteAllowlisted(String url) {
    final h = hostOf(url);
    if (h.isEmpty) return false;
    if (_allowlistedHostSet.contains(h)) return true;
    int dot = h.indexOf('.');
    while (dot >= 0 && dot + 1 < h.length) {
      final parent = h.substring(dot + 1);
      if (_allowlistedHostSet.contains(parent)) return true;
      dot = h.indexOf('.', dot + 1);
    }
    return false;
  }

  bool isForceDarkForUrl(String url) {
    final cleanHost = hostOf(url);
    final rawHost = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (cleanHost.isNotEmpty && _forceDarkSites.containsKey(cleanHost)) {
      return _forceDarkSites[cleanHost]!;
    }
    if (rawHost.isNotEmpty && _forceDarkSites.containsKey(rawHost)) {
      return _forceDarkSites[rawHost]!;
    }
    return _settings.forceDarkGlobal;
  }

  SiteBoost boostForHost(String host) =>
      _boosts[host] ?? const SiteBoost(enabled: false);

  int _nextSortOrderForSpace(String spaceId) {
    int maxOrder = -1;
    for (final t in _tabs) {
      if (t.spaceId == spaceId && t.sortOrder > maxOrder) {
        maxOrder = t.sortOrder;
      }
    }
    return maxOrder + 1;
  }

  String _genId(String prefix) {
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _rng.nextInt(999999).toRadixString(36);
    return '${prefix}_${ts}_$rand';
  }

  // --- O(1) Cache Management ---

  void _rebuildTabIndices() {
    _tabsById.clear();
    _tabIndexById.clear();
    _tabsBySpaceCache.clear();
    _essentialTabsCache = null;
    int warm = 0;
    int sleeping = 0;
    for (int i = 0; i < _tabs.length; i++) {
      final t = _tabs[i];
      _tabsById[t.id] = t;
      _tabIndexById[t.id] = i;
      if (t.isSleeping) {
        sleeping++;
      } else if (!t.isHomePage) {
        warm++;
      }
    }
    _warmTabCount = warm;
    _sleepingTabCount = sleeping;
  }

  void _invalidateTabListsCache() {
    _tabsBySpaceCache.clear();
    _essentialTabsCache = null;
  }

  void _rebuildSpaceIndices() {
    _spacesById.clear();
    _routingRegExpCache.clear();
    for (final s in _spaces) {
      _spacesById[s.id] = s;
    }
  }

  void _rebuildBookmarkIndex() {
    _bookmarkedUrls.clear();
    for (final b in _bookmarks) {
      _bookmarkedUrls.add(b.url);
    }
  }

  void _rebuildAllowlistIndex() {
    _allowlistedHostSet
      ..clear()
      ..addAll(_allowlistedHosts);
  }

  // --- Scoped ValueNotifier Sync Helpers ---

  void _syncActiveTabChrome() {
    if (_disposed || !_initialized || _tabs.isEmpty || _spaces.isEmpty) return;
    final tab = activeTab;
    final space = activeSpace;
    final host = tab.displayHost;
    final url = tab.url;
    activeTabChromeNotifier.value = ActiveTabChromeState(
      tabId: tab.id,
      url: url,
      title: tab.displayTitle,
      host: host,
      faviconUrl: tab.faviconUrl,
      themeColorHex: tab.themeColorHex,
      monogram: tab.monogram,
      isLoading: tab.isLoading,
      isSecure: tab.isSecure,
      canGoBack: tab.canGoBack,
      canGoForward: tab.canGoForward,
      isYouTube: tab.isYouTube,
      isReaderMode: tab.isReaderMode,
      isHomePage: tab.isHomePage,
      isPrivate: tab.isPrivate,
      isSiteAllowlisted: isSiteAllowlisted(url),
      isForceDark: isForceDarkForUrl(url),
      zoomLevel: currentSiteZoom,
      adBlockEnabled: _settings.adBlockEnabled,
      youtubeAppMode: _settings.youtubeAppMode,
      youtubeSpeed: _youtubeSpeed,
      youtubeLoop: _youtubeLoop,
      searchEngineName: _settings.activeSearchEngine.name,
      spaceColorValue: space.colorValue,
      spaceIsPrivate: space.isPrivate,
    );
  }

  void _syncLayoutMode() {
    if (_disposed) return;
    if (!_initialized || _tabs.isEmpty || _spaces.isEmpty) {
      layoutModeNotifier.value = LayoutModeState(
        initialized: _initialized,
        isPipMode: _isInPipMode,
        isFullscreen: _isFullScreen,
      );
      return;
    }
    final tab = activeTab;
    final space = activeSpace;
    final spaceLocked = isSpaceCurrentlyLocked(space);
    final showStatusStrip = !_isInPipMode &&
        !_isFullScreen &&
        !_findBarOpen &&
        !tab.isHomePage &&
        !spaceLocked;
    layoutModeNotifier.value = LayoutModeState(
      initialized: _initialized,
      isPipMode: _isInPipMode,
      isFullscreen: _isFullScreen,
      isSplitView: isSplitViewActive,
      splitHorizontal: _splitSideBySide,
      isSpaceLocked: spaceLocked,
      isFindBarOpen: _findBarOpen,
      isHomePage: tab.isHomePage,
      isCompactMode: _settings.compactMode,
      autoHideBottomBar: _settings.autoHideBottomBar,
      activeTabId: _activeTabId,
      secondaryTabId: isSplitViewActive ? _splitTabId : null,
      activeSpaceId: _activeSpaceId,
      activeSpaceColorValue: space.colorValue,
      showStatusStrip: showStatusStrip,
      sidebarOnRight: _settings.sidebarOnRight,
      engineOverlayHidden: engineOverlayHidden,
      zapperActive: _zapperActive,
      isPrivateSpace: space.isPrivate,
    );
  }

  void _syncGlance() {
    if (_disposed) return;
    glanceNotifier.value = GlanceOverlayState(
      isOpen: isGlanceOpen,
      url: _glanceUrl ?? '',
      title: _glanceTitle,
      isLoading: _glanceLoading,
      progress: _glanceProgress,
    );
  }

  void _syncMedia() {
    if (_disposed) return;
    mediaNotifier.value = BackgroundMediaState(
      isPlaying: _isMediaPlaying,
      tabId: _mediaTabId,
      title: _mediaTitle,
      artist: _mediaArtist,
      isBackground: isMediaPlayingInBackground,
      isMuted: _isMediaMuted,
    );
  }

  void _syncBottomBarHidden() {
    if (_disposed) return;
    bottomBarHiddenNotifier.value = _bottomBarHidden;
  }

  void _bumpTabsVersion() {
    if (_disposed) return;
    tabsVersionNotifier.value += 1;
    if (_spaces.isNotEmpty) {
      activeSpaceTabCountNotifier.value = activeSpaceTabCount;
    }
  }

  void _bumpDownloadsVersion() {
    if (_disposed) return;
    downloadsVersionNotifier.value += 1;
  }

  void _bumpAlertsVersion() {
    if (_disposed) return;
    alertsVersionNotifier.value += 1;
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  void _syncAllScopedNotifiers({bool bumpTabs = false}) {
    if (_disposed) return;
    _syncActiveTabChrome();
    _syncLayoutMode();
    _syncBottomBarHidden();
    _syncGlance();
    _syncMedia();
    if (bumpTabs) {
      _bumpTabsVersion();
    } else if (_spaces.isNotEmpty) {
      activeSpaceTabCountNotifier.value = activeSpaceTabCount;
    }
  }

  // --- App Lifecycle Observer (Flush on Pause/Inactive) ---

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      flushPersistence();
    }
  }

  // --- Initialization (Cold-Start Waterfall Eliminated) ---

  Future<void> init() async {
    if (_initialized || _disposed) return;

    if (observeLifecycle) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observingLifecycle = true;
      } catch (_) {}
    }

    await _resolveStorageDirectory();
    if (_disposed) return;

    // Critical path: load ONLY tiny boot slice (or migrate legacy blob) first!
    await _loadBootFromStorage();
    if (_disposed) return;
    _ensureBootDefaults();

    // Wake restored active tab immediately so it doesn't display a stale sleeping icon
    final activeIdx = _tabIndexById[_activeTabId] ?? -1;
    if (activeIdx != -1 &&
        !_tabs[activeIdx].isHomePage &&
        _tabs[activeIdx].isSleeping) {
      _tabs[activeIdx] = _tabs[activeIdx].copyWith(isSleeping: false);
      _rebuildTabIndices();
    }

    _eventSub = _bridge.events.listen(_handleNativeEvent);
    _sleepTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _runAutoSleepSweep(),
    );

    themeNotifier.value = (
      themeMode: _settings.themeMode,
      accent: _settings.accentColorValue,
    );
    blockedCountNotifier.value = activeTab.trackersBlocked;

    _initialized = true;
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();

    // Kick off deferred hydration of history, library, and extensions in background
    if (!_migratedFromLegacy) {
      _hydrationFuture = _hydrateDeferredSlices();
    } else {
      // Migration populated all slices; persist new per-slice files asynchronously
      _schedulePersist(boot: true, history: true, library: true, extensions: true);
      _hydrationFuture = Future<void>.value();
    }

    // Fire 1 batched bootstrapEngineConfig IN PARALLEL with initial intent + active tab attach!
    // NOTE: refreshExtensions() is removed from init() — ExtensionsScreen loads lazily.
    await Future.wait([
      _bootstrapEngineConfig(),
      _handleInitialIntentOrAttach(),
    ]);
  }

  /// Waits for deferred slices (`history`, `library`, `extensions`) to finish loading.
  Future<void> ensureHydrated() async {
    await (_hydrationFuture ?? Future<void>.value());
  }

  Future<void> _bootstrapEngineConfig() async {
    final bgColor = _resolveViewportBackgroundColor();
    final coreConfig = _bridge.buildCoreExtensionConfigPayload(
      adBlockEnabled: _settings.adBlockEnabled,
      cosmeticAdBlock: _settings.cosmeticAdBlock,
      allowlistedHosts: _allowlistedHosts,
      customFilterRules: _customFilterRules,
      forceDarkGlobal: _settings.forceDarkGlobal,
      forceDarkSites: _forceDarkSites,
      zappedSelectors: _zappedSelectors,
      boosts: _boosts,
      userscripts: _userscripts,
      youtubeAppMode: _settings.youtubeAppMode,
      youtubeBackgroundPlay: _settings.youtubeBackgroundPlay,
    );
    await _bridge.bootstrapEngineConfig(
      etpLevel: _settings.etpLevel,
      httpsOnly: _settings.httpsOnly,
      colorScheme: _settings.themeMode,
      dohMode: _settings.dohProvider,
      viewportBgColor: bgColor,
      backgroundPlay: _settings.youtubeBackgroundPlay,
      autoPip: _settings.youtubeAutoPip,
      autoHideChromeEnabled:
          _settings.autoHideBottomBar || _settings.compactMode,
      coreConfig: coreConfig,
    );
  }

  Future<void> _handleInitialIntentOrAttach() async {
    final intentUrl = await _bridge.getInitialIntentUrl();
    if (_disposed) return;
    if (intentUrl != null && intentUrl.isNotEmpty) {
      await openUrlWithSpaceRouting(intentUrl, activate: true);
    } else if (!activeTab.isHomePage && !isSpaceCurrentlyLocked(activeSpace)) {
      await _attachTabToEngine(activeTab);
    }
  }

  void _ensureBootDefaults() {
    if (_spaces.isEmpty) {
      _spaces = [
        const BrowserSpace(
          id: 'space_personal',
          name: 'Personal',
          iconKey: 'compass',
          colorValue: 0xFF8C9EFF,
          secondaryColorValue: 0xFF232842,
          sortOrder: 0,
        ),
        const BrowserSpace(
          id: 'space_work',
          name: 'Work',
          iconKey: 'briefcase',
          colorValue: 0xFF34D399,
          secondaryColorValue: 0xFF172C2A,
          routingPattern: 'github.com|gitlab.com|linear.app|figma.com',
          sortOrder: 1,
        ),
        const BrowserSpace(
          id: 'space_study',
          name: 'Research',
          iconKey: 'book',
          colorValue: 0xFFFBBF24,
          secondaryColorValue: 0xFF2D2518,
          routingPattern: 'wikipedia.org|arxiv.org|developer.mozilla.org',
          sortOrder: 2,
        ),
        const BrowserSpace(
          id: 'space_private',
          name: 'Private',
          iconKey: 'shield',
          colorValue: 0xFFC084FC,
          secondaryColorValue: 0xFF281B38,
          isPrivate: true,
          useContainerIsolation: false,
          sortOrder: 3,
        ),
      ];
    }
    _rebuildSpaceIndices();

    if (!_spacesById.containsKey(_activeSpaceId)) {
      _activeSpaceId = _spaces.first.id;
    }

    _rebuildTabIndices();

    if (_tabs.isEmpty || tabsInSpace(_activeSpaceId).isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final homeTab = BrowserTab(
        id: _genId('tab'),
        spaceId: _activeSpaceId,
        isPrivate: activeSpace.isPrivate,
        lastActiveAt: now,
      );
      _tabs.add(homeTab);
      _activeTabId = homeTab.id;
      _rebuildTabIndices();
    }

    if (!_tabsById.containsKey(_activeTabId)) {
      _activeTabId = activeSpaceTabs.isNotEmpty
          ? activeSpaceTabs.first.id
          : _tabs.first.id;
    }

    if (_speedDials.isEmpty) {
      _speedDials = [
        const SpeedDialItem(
          id: 'sd_google',
          title: 'Google',
          url: 'https://www.google.com',
          colorValue: 0xFF4285F4,
          iconText: 'G',
        ),
        const SpeedDialItem(
          id: 'sd_yt',
          title: 'YouTube',
          url: 'https://m.youtube.com',
          colorValue: 0xFFEF4444,
          iconText: 'YT',
        ),
        const SpeedDialItem(
          id: 'sd_gh',
          title: 'GitHub',
          url: 'https://github.com',
          colorValue: 0xFF94A3B8,
          iconText: 'GH',
        ),
        const SpeedDialItem(
          id: 'sd_wiki',
          title: 'Wikipedia',
          url: 'https://en.wikipedia.org',
          colorValue: 0xFF64748B,
          iconText: 'W',
        ),
        const SpeedDialItem(
          id: 'sd_hn',
          title: 'Hacker News',
          url: 'https://news.ycombinator.com',
          colorValue: 0xFFFF6600,
          iconText: 'Y',
        ),
        const SpeedDialItem(
          id: 'sd_amo',
          title: 'Add-ons',
          url: 'https://addons.mozilla.org/android/',
          colorValue: 0xFF38BDF8,
          iconText: 'AMO',
        ),
      ];
    }

    _ensureDefaultUserscripts();
    _rebuildBookmarkIndex();
    _rebuildAllowlistIndex();
  }

  void _ensureDefaultUserscripts() {
    if (_userscripts.isEmpty) {
      _userscripts = [
        const UserscriptRule(
          id: 'us_reading_font',
          name: 'Zen Wikipedia Typography',
          description: 'Clean airy reading typography on Wikipedia.',
          matchPattern: '*://*.wikipedia.org/*',
          css:
              'body, .mw-body-content p { line-height: 1.78 !important; font-size: 16.5px !important; }',
          enabled: false,
        ),
        const UserscriptRule(
          id: 'us_yt_shorts_hide',
          name: 'Hide YouTube Shorts Shelf',
          description: 'Removes distracting Shorts shelves on YouTube.',
          matchPattern: '*://*.youtube.com/*',
          css:
              'ytm-reel-shelf-renderer, ytd-reel-shelf-renderer { display: none !important; }',
          enabled: false,
        ),
      ];
    }
  }

  // --- Per-Slice Atomic Persistence + Auto-Migration + Isolate.run ---

  Future<void> _resolveStorageDirectory() async {
    if (_storageDirOverride != null) {
      _storageDir = _storageDirOverride;
      return;
    }
    try {
      final path = await _bridge.getStorageDirectory();
      if (path != null && path.isNotEmpty) {
        _storageDir = Directory('$path/aether_state');
      }
    } catch (e) {
      debugPrint('[BrowserController] storage dir resolution failed: $e');
    }
  }

  String _sliceFilePath(String filename) => '${_storageDir!.path}/$filename';

  Future<Map<String, dynamic>?> _readSlice(
    String filename,
    String prefsKey,
  ) async {
    try {
      if (_storageDir != null) {
        final path = _sliceFilePath(filename);
        final file = File(path);
        if (file.existsSync()) {
          return await Isolate.run(() => _readJsonFileTopLevel(path));
        }
        return null;
      }
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.isEmpty) return null;
      if (raw.length > 8192) {
        return await Isolate.run(() => _decodeJsonTopLevel(raw));
      }
      return _decodeJsonTopLevel(raw);
    } catch (e) {
      debugPrint('[BrowserController] read slice $filename error: $e');
      return null;
    }
  }

  Future<void> _writeSlice(
    String filename,
    String prefsKey,
    Map<String, dynamic> payload,
  ) async {
    try {
      if (_storageDir != null) {
        final path = _sliceFilePath(filename);
        await Isolate.run(
          () => _atomicWriteJsonFileTopLevel((path: path, payload: payload)),
        );
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final encoded = await Isolate.run(() => _encodeJsonTopLevel(payload));
      await prefs.setString(prefsKey, encoded);
    } catch (e) {
      debugPrint('[BrowserController] write slice $filename error: $e');
    }
  }

  Future<void> _loadBootFromStorage() async {
    try {
      final bootData = await _readSlice('boot.json', _kSliceBootKey);
      if (bootData != null) {
        _applyBootData(bootData);
        return;
      }

      // Automatic one-time migration from legacy monolithic SharedPreferences blob
      final prefs = await SharedPreferences.getInstance();
      final legacyRaw = prefs.getString(_kLegacyStorageKey);
      if (legacyRaw == null || legacyRaw.isEmpty) return;

      final data = legacyRaw.length > 8192
          ? await Isolate.run(() => _decodeJsonTopLevel(legacyRaw))
          : _decodeJsonTopLevel(legacyRaw);
      if (data == null) return;

      _applyBootData(data);
      _applyHistoryData(data);
      _applyLibraryData(data);
      _applyExtensionsData(data);
      _hydratedHistory = true;
      _hydratedLibrary = true;
      _hydratedExtensions = true;
      _migratedFromLegacy = true;
    } catch (e) {
      debugPrint('[BrowserController] boot load error: $e');
    }
  }

  Future<void> _hydrateDeferredSlices() async {
    try {
      final results = await Future.wait([
        _readSlice('extensions.json', _kSliceExtensionsKey),
        _readSlice('library.json', _kSliceLibraryKey),
        _readSlice('history.json', _kSliceHistoryKey),
      ]);
      if (_disposed) return;

      final extData = results[0];
      final libData = results[1];
      final histData = results[2];

      bool extUpdated = false;
      bool libUpdated = false;
      bool histUpdated = false;

      if (extData != null) {
        final preBoosts = Map<String, SiteBoost>.from(_boosts);
        final preForceDark = Map<String, bool>.from(_forceDarkSites);
        final preAllowlist = List<String>.from(_allowlistedHosts);
        final preZapped = Map<String, List<String>>.from(_zappedSelectors);
        _applyExtensionsData(extData);
        if (_dirtyExtensions) {
          _boosts.addAll(preBoosts);
          _forceDarkSites.addAll(preForceDark);
          for (final h in preAllowlist) {
            if (!_allowlistedHosts.contains(h)) _allowlistedHosts.add(h);
          }
          preZapped.forEach((k, v) {
            final merged = List<String>.from(_zappedSelectors[k] ?? const []);
            for (final s in v) {
              if (!merged.contains(s)) merged.add(s);
            }
            _zappedSelectors[k] = merged;
          });
        }
        _ensureDefaultUserscripts();
        _rebuildAllowlistIndex();
        extUpdated = true;
      }
      _hydratedExtensions = true;

      if (libData != null) {
        final preBookmarks = List<BookmarkItem>.from(_bookmarks);
        final preDownloads = List<DownloadItem>.from(_downloads);
        _applyLibraryData(libData);
        if (_dirtyLibrary) {
          final bmUrls = _bookmarks.map((b) => b.url).toSet();
          for (final b in preBookmarks) {
            if (bmUrls.add(b.url)) _bookmarks.insert(0, b);
          }
          final dlIds = _downloads.map((d) => d.id).toSet();
          for (final d in preDownloads) {
            if (dlIds.add(d.id)) _downloads.insert(0, d);
          }
        }
        _rebuildBookmarkIndex();
        libUpdated = true;
      }
      _hydratedLibrary = true;

      if (histData != null) {
        final preHistory = List<HistoryEntry>.from(_history);
        _applyHistoryData(histData);
        if (_dirtyHistory) {
          final seen = _history.map((h) => h.url).toSet();
          for (final h in preHistory) {
            if (seen.add(h.url)) _history.insert(0, h);
          }
        }
        histUpdated = true;
      }
      _hydratedHistory = true;

      if (extUpdated) {
        _syncActiveTabChrome();
        unawaited(_syncCoreExtensionConfig());
      }
      if (libUpdated) {
        _bumpDownloadsVersion();
      }
      if (extUpdated || libUpdated || histUpdated) {
        notifyListeners();
      }
      if (_dirtyHistory || _dirtyLibrary || _dirtyExtensions) {
        _schedulePersist();
      }
    } catch (e) {
      _hydratedHistory = true;
      _hydratedLibrary = true;
      _hydratedExtensions = true;
      debugPrint('[BrowserController] deferred hydration error: $e');
    }
  }

  void _applyBootData(Map<String, dynamic> data) {
    if (data['spaces'] is List) {
      _spaces = (data['spaces'] as List)
          .whereType<Map<String, dynamic>>()
          .map(BrowserSpace.fromJson)
          .toList();
    }
    if (data['folders'] is List) {
      _folders = (data['folders'] as List)
          .whereType<Map<String, dynamic>>()
          .map(TabFolder.fromJson)
          .toList();
    }
    if (data['tabs'] is List) {
      _tabs = (data['tabs'] as List)
          .whereType<Map<String, dynamic>>()
          .map(BrowserTab.fromJson)
          .where((t) => !t.isPrivate)
          .toList();
    }
    if (data['speedDials'] is List) {
      _speedDials = (data['speedDials'] as List)
          .whereType<Map<String, dynamic>>()
          .map(SpeedDialItem.fromJson)
          .toList();
    }
    if (data['settings'] is Map<String, dynamic>) {
      _settings =
          BrowserSettings.fromJson(data['settings'] as Map<String, dynamic>);
    }
    _activeSpaceId = (data['activeSpaceId'] as String?) ?? '';
    _activeTabId = (data['activeTabId'] as String?) ?? '';
    _totalTrackersBlocked = (data['totalTrackersBlocked'] as int?) ?? 0;
  }

  void _applyHistoryData(Map<String, dynamic> data) {
    if (data['history'] is List) {
      final loaded = (data['history'] as List)
          .whereType<Map<String, dynamic>>()
          .map(HistoryEntry.fromJson)
          .take(_kHistoryCap)
          .toList();
      if (_history.isEmpty) {
        _history = loaded;
      } else {
        final seen = _history.map((h) => h.url).toSet();
        for (final entry in loaded) {
          if (_history.length >= _kHistoryCap) break;
          if (seen.add(entry.url)) _history.add(entry);
        }
      }
    }
  }

  void _applyLibraryData(Map<String, dynamic> data) {
    if (data['bookmarks'] is List) {
      final loaded = (data['bookmarks'] as List)
          .whereType<Map<String, dynamic>>()
          .map(BookmarkItem.fromJson)
          .toList();
      if (_bookmarks.isEmpty) {
        _bookmarks = loaded;
      } else {
        final seen = _bookmarks.map((b) => b.url).toSet();
        for (final bm in loaded) {
          if (seen.add(bm.url)) _bookmarks.add(bm);
        }
      }
    }
    if (data['downloads'] is List) {
      final loaded = (data['downloads'] as List)
          .whereType<Map<String, dynamic>>()
          .map(DownloadItem.fromJson)
          .take(_kDownloadsCap)
          .toList();
      // Reconcile any downloads left in "downloading" state from a prior process kill
      for (int i = 0; i < loaded.length; i++) {
        if (loaded[i].status == 'downloading') {
          loaded[i] = loaded[i].copyWith(status: 'failed');
        }
      }
      if (_downloads.isEmpty) {
        _downloads = loaded;
      } else {
        final seen = _downloads.map((d) => d.id).toSet();
        for (final dl in loaded) {
          if (_downloads.length >= _kDownloadsCap) break;
          if (seen.add(dl.id)) _downloads.add(dl);
        }
      }
    }
  }

  void _applyExtensionsData(Map<String, dynamic> data) {
    if (data['userscripts'] is List) {
      _userscripts = (data['userscripts'] as List)
          .whereType<Map<String, dynamic>>()
          .map(UserscriptRule.fromJson)
          .toList();
    }
    if (data['allowlistedHosts'] is List) {
      _allowlistedHosts =
          (data['allowlistedHosts'] as List).map((e) => e.toString()).toList();
    }
    if (data['customFilterRules'] is List) {
      _customFilterRules =
          (data['customFilterRules'] as List).map((e) => e.toString()).toList();
    }
    if (data['forceDarkSites'] is Map) {
      _forceDarkSites = (data['forceDarkSites'] as Map)
          .map((k, v) => MapEntry(k.toString(), v == true));
    }
    if (data['zappedSelectors'] is Map) {
      _zappedSelectors = (data['zappedSelectors'] as Map).map(
        (k, v) => MapEntry(
          k.toString(),
          (v is List) ? v.map((e) => e.toString()).toList() : <String>[],
        ),
      );
    }
    if (data['boosts'] is Map) {
      _boosts = (data['boosts'] as Map).map(
        (k, v) => MapEntry(
          k.toString(),
          v is Map<String, dynamic>
              ? SiteBoost.fromJson(v)
              : const SiteBoost(enabled: false),
        ),
      );
    }
  }

  void _schedulePersist({
    bool boot = false,
    bool history = false,
    bool library = false,
    bool extensions = false,
  }) {
    if (boot) _dirtyBoot = true;
    if (history) _dirtyHistory = true;
    if (library) _dirtyLibrary = true;
    if (extensions) _dirtyExtensions = true;
    if (!_dirtyBoot && !_dirtyHistory && !_dirtyLibrary && !_dirtyExtensions) {
      return;
    }
    if (_disposed) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 450), _saveDirtySlices);
  }

  /// Flushes tracker-blocked totals lazily on a 20s window (or on AppLifecycleState.paused)
  /// instead of rewriting disk storage on every blocked ad/tracker.
  void _scheduleStatsPersist() {
    _dirtyBoot = true;
    if (_disposed) return;
    if (_statsPersistTimer?.isActive == true) return;
    _statsPersistTimer = Timer(const Duration(seconds: 20), _saveDirtySlices);
  }

  /// Flushes all dirty persistence slices immediately (safe to call on lifecycle pause).
  Future<void> flushPersistence() async {
    _persistTimer?.cancel();
    _statsPersistTimer?.cancel();
    await _saveDirtySlices();
  }

  Future<void> _saveDirtySlices() async {
    if (!_dirtyBoot && !_dirtyHistory && !_dirtyLibrary && !_dirtyExtensions) {
      return;
    }
    if (_isSaving) {
      _savePending = true;
      return;
    }
    _isSaving = true;
    try {
      do {
        _savePending = false;
        final writeBoot = _dirtyBoot;
        final writeHistory = _dirtyHistory && _hydratedHistory;
        final writeLibrary = _dirtyLibrary && _hydratedLibrary;
        final writeExtensions = _dirtyExtensions && _hydratedExtensions;

        if (writeBoot) _dirtyBoot = false;
        if (writeHistory) _dirtyHistory = false;
        if (writeLibrary) _dirtyLibrary = false;
        if (writeExtensions) _dirtyExtensions = false;

        final writes = <Future<void>>[];

        if (writeBoot && _spaces.isNotEmpty && _tabs.isNotEmpty) {
          final bootPayload = <String, dynamic>{
            'spaces': _spaces.map((s) => s.toJson()).toList(),
            'folders': _folders.map((f) => f.toJson()).toList(),
            'tabs':
                _tabs.where((t) => !t.isPrivate).map((t) => t.toJson()).toList(),
            'speedDials': _speedDials.map((s) => s.toJson()).toList(),
            'settings': _settings.toJson(),
            'activeSpaceId': activeSpace.isPrivate
                ? _spaces
                    .firstWhere((s) => !s.isPrivate, orElse: () => _spaces.first)
                    .id
                : _activeSpaceId,
            'activeTabId': activeTab.isPrivate ? '' : _activeTabId,
            'totalTrackersBlocked': _totalTrackersBlocked,
          };
          writes.add(_writeSlice('boot.json', _kSliceBootKey, bootPayload));
        }

        if (writeHistory) {
          final historyPayload = <String, dynamic>{
            'history':
                _history.take(_kHistoryCap).map((h) => h.toJson()).toList(),
          };
          writes.add(
            _writeSlice('history.json', _kSliceHistoryKey, historyPayload),
          );
        }

        if (writeLibrary) {
          final libraryPayload = <String, dynamic>{
            'bookmarks': _bookmarks.map((b) => b.toJson()).toList(),
            'downloads':
                _downloads.take(_kDownloadsCap).map((d) => d.toJson()).toList(),
          };
          writes.add(
            _writeSlice('library.json', _kSliceLibraryKey, libraryPayload),
          );
        }

        if (writeExtensions) {
          final extPayload = <String, dynamic>{
            'userscripts': _userscripts.map((u) => u.toJson()).toList(),
            'allowlistedHosts': List<String>.from(_allowlistedHosts),
            'customFilterRules': List<String>.from(_customFilterRules),
            'forceDarkSites': Map<String, bool>.from(_forceDarkSites),
            'zappedSelectors': _zappedSelectors.map(
              (k, v) => MapEntry(k, List<String>.from(v)),
            ),
            'boosts': _boosts.map((k, v) => MapEntry(k, v.toJson())),
          };
          writes.add(
            _writeSlice('extensions.json', _kSliceExtensionsKey, extPayload),
          );
        }

        if (writes.isNotEmpty) {
          await Future.wait(writes);
        }

        if (_migratedFromLegacy) {
          _migratedFromLegacy = false;
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.remove(_kLegacyStorageKey);
          } catch (_) {}
        }
      } while (_savePending ||
          _dirtyBoot ||
          (_dirtyHistory && _hydratedHistory) ||
          (_dirtyLibrary && _hydratedLibrary) ||
          (_dirtyExtensions && _hydratedExtensions));
    } catch (e) {
      debugPrint('[BrowserController] save error: $e');
    } finally {
      _isSaving = false;
    }
  }

  // --- Native Engine Events (Zero-copy Map<Object?, Object?>) ---

  @visibleForTesting
  void handleNativeEventForTest(Map<Object?, Object?> event) =>
      _handleNativeEvent(event);

  void _handleNativeEvent(Map<Object?, Object?> event) {
    if (_disposed) return;
    final type = event['type'] as String? ?? '';
    final tabId = event['tabId'] as String? ?? '';

    if (tabId == '__glance__') {
      if (type == 'locationChange') {
        final nextUrl = event['url'] as String? ?? _glanceUrl;
        if (nextUrl != _glanceUrl) {
          _glanceUrl = nextUrl;
          _syncGlance();
        }
      } else if (type == 'titleChange') {
        final nextTitle = event['title'] as String? ?? _glanceTitle;
        if (nextTitle != _glanceTitle) {
          _glanceTitle = nextTitle;
          _syncGlance();
        }
      } else if (type == 'navigationState') {
        final nextBack = event['canGoBack'] as bool?;
        if (nextBack != null) {
          _glanceCanGoBack = nextBack;
        }
      } else if (type == 'pageStart') {
        _glanceLoading = true;
        _glanceProgress = 12;
        _syncGlance();
      } else if (type == 'progressChange') {
        final nextProgress = (event['progress'] as num?)?.toInt() ?? 0;
        if (nextProgress != _glanceProgress) {
          _glanceProgress = nextProgress;
          _syncGlance();
        }
      } else if (type == 'pageStop') {
        _glanceLoading = false;
        _glanceProgress = 100;
        _syncGlance();
      }
      return;
    }

    switch (type) {
      case 'locationChange':
        final url = event['url'] as String? ?? '';
        if (url.isEmpty || url == 'about:blank') return;
        bool resetBlocked = false;
        final newHost = hostOf(url);
        if (tabId == _activeTabId) {
          if (_zapperActive) {
            _zapperActive = false;
            _syncLayoutMode();
          }
          if (_isFullScreen) {
            _setFullScreenState(false);
          }
        }
        _updateTab(
          tabId,
          (t) {
            final isNewOrigin = t.displayHost != newHost;
            if (isNewOrigin && tabId == _activeTabId) resetBlocked = true;
            return t.copyWith(
              url: url,
              isSleeping: false,
              isReaderMode: false,
              faviconUrl: isNewOrigin ? '' : t.faviconUrl,
              themeColorHex: isNewOrigin ? '' : t.themeColorHex,
              trackersBlocked: isNewOrigin ? 0 : t.trackersBlocked,
              blockedDomains: isNewOrigin ? const [] : t.blockedDomains,
              lastActiveAt: tabId == _activeTabId
                  ? DateTime.now().millisecondsSinceEpoch
                  : t.lastActiveAt,
            );
          },
          persist: true,
        );
        if (resetBlocked) blockedCountNotifier.value = 0;
        final tab = _findTab(tabId);
        if (tab != null && !tab.isPrivate) {
          _recordHistory(url, tab.title, incrementCount: true);
        }
        break;

      case 'titleChange':
        final title = (event['title'] as String? ?? '').trim();
        if (title.isEmpty) return;
        _updateTab(tabId, (t) => t.copyWith(title: title), persist: true);
        final tab = _findTab(tabId);
        if (tab != null && !tab.isPrivate && !tab.isHomePage) {
          _recordHistory(tab.url, title, incrementCount: false);
        }
        break;

      case 'progressChange':
        final progress = (event['progress'] as num?)?.toInt() ?? 0;
        if (tabId == _activeTabId && progressNotifier.value != progress) {
          progressNotifier.value = progress;
        }
        break;

      case 'pageStart':
        if (tabId == _activeTabId) {
          progressNotifier.value = 12;
          if (_zapperActive) {
            _zapperActive = false;
            _syncLayoutMode();
          }
        }
        _updateTab(
          tabId,
          (t) => t.copyWith(isLoading: true, progress: 12),
          persist: false,
          notifyGlobal: false,
        );
        break;

      case 'pageStop':
        if (tabId == _activeTabId) progressNotifier.value = 100;
        _updateTab(
          tabId,
          (t) => t.copyWith(isLoading: false, progress: 100),
          persist: false,
          notifyGlobal: false,
        );
        break;

      case 'pipChanged':
        final nextPip = event['active'] as bool? ?? false;
        if (_isInPipMode != nextPip) {
          _isInPipMode = nextPip;
          _syncLayoutMode();
          notifyListeners();
        }
        break;

      case 'extensionPopupState':
        _extensionPopupOpen = event['open'] as bool? ?? false;
        break;

      case 'closeTabRequest':
        if (tabId.isNotEmpty && _tabsById.containsKey(tabId)) {
          closeTab(tabId);
        }
        break;

      case 'mediaState':
        final nextPlaying = event['playing'] as bool? ?? false;
        final nextTitle = event['title'] as String? ?? '';
        final nextArtist = event['artist'] as String? ?? '';
        final nextMuted = event.containsKey('muted')
            ? (event['muted'] as bool? ?? false)
            : _isMediaMuted;
        final incomingTabId = event['tabId'] as String? ?? '';
        final nextTabId = incomingTabId.isNotEmpty
            ? incomingTabId
            : (nextPlaying ? _mediaTabId : '');

        _isMediaPlaying = nextPlaying;
        if (nextTitle.isNotEmpty) _mediaTitle = nextTitle;
        if (nextArtist.isNotEmpty || !nextPlaying) _mediaArtist = nextArtist;
        _isMediaMuted = nextMuted;
        _mediaTabId = nextTabId;
        _syncMedia();
        break;

      case 'navigationState':
        _updateTab(
          tabId,
          (t) => t.copyWith(
            canGoBack: (event['canGoBack'] as bool?) ?? t.canGoBack,
            canGoForward: (event['canGoForward'] as bool?) ?? t.canGoForward,
          ),
          persist: false,
          notifyGlobal: false,
        );
        break;

      case 'securityChange':
        _updateTab(
          tabId,
          (t) => t.copyWith(isSecure: event['isSecure'] as bool? ?? false),
          persist: false,
          notifyGlobal: false,
        );
        break;

      case 'contentBlockedBatch':
        final count = (event['count'] as num?)?.toInt() ?? 0;
        if (count <= 0) return;
        final rawHosts = event['hosts'];
        _applyBlockedContent(
          tabId: tabId.isNotEmpty ? tabId : _activeTabId,
          count: count,
          hosts: rawHosts is List
              ? rawHosts.map((e) => e?.toString() ?? '').toList()
              : const <String>[],
        );
        break;

      case 'contentBlocked':
        final blockedUri = event['uri'] as String? ?? '';
        final host = Uri.tryParse(blockedUri)?.host ?? blockedUri;
        _applyBlockedContent(
          tabId: tabId.isNotEmpty ? tabId : _activeTabId,
          count: 1,
          hosts: host.isNotEmpty ? [host] : const <String>[],
        );
        break;

      case 'elementZapped':
        final host = (event['host'] as String? ?? '').toLowerCase();
        final selector = event['selector'] as String? ?? '';
        if (host.isNotEmpty && selector.isNotEmpty) {
          final existing = _zappedSelectors[host];
          if (existing == null || !existing.contains(selector)) {
            final list = List<String>.from(existing ?? const []);
            list.add(selector);
            _zappedSelectors[host] = list;
            _bridge.updateCoreExtensionDelta('addZappedSelector', {
              'host': host,
              'selector': selector,
            });
            if (!activeTab.isPrivate) {
              _schedulePersist(extensions: true);
            }
            showBanner('Zapped element on $host');
          }
        }
        break;

      case 'zapperState':
        final nextZapper = event['active'] as bool? ?? false;
        if (_zapperActive != nextZapper) {
          _zapperActive = nextZapper;
          _syncLayoutMode();
          notifyListeners();
        }
        break;

      case 'pageMeta':
        final url = event['url'] as String? ?? '';
        final faviconUrl = event['faviconUrl'] as String? ?? '';
        final themeColor = event['themeColor'] as String? ?? '';
        BrowserTab? target = tabId.isNotEmpty ? _findTab(tabId) : null;
        if (target == null && url.isNotEmpty) {
          for (final t in _tabs) {
            if (t.url == url) {
              target = t;
              break;
            }
          }
        }
        // Fallback by host match ONLY on the active tab (never let a different background host overwrite activeTab!)
        if (target == null && url.isNotEmpty) {
          final active = _findTab(_activeTabId);
          if (active != null && !active.isHomePage && active.displayHost == hostOf(url)) {
            target = active;
          }
        }
        if (target != null && !target.isHomePage) {
          _updateTab(
            target.id,
            (t) => t.copyWith(
              faviconUrl: faviconUrl.isNotEmpty ? faviconUrl : t.faviconUrl,
              themeColorHex: themeColor,
            ),
            persist: true,
          );
        }
        break;

      case 'readerState':
        _updateTab(
          tabId.isNotEmpty ? tabId : _activeTabId,
          (t) => t.copyWith(isReaderMode: event['active'] as bool? ?? false),
          persist: false,
          notifyGlobal: false,
        );
        break;

      case 'newTabRequest':
        final url = event['url'] as String? ?? '';
        final openerId = event['openerTabId'] as String?;
        final adopted = event['adopted'] as bool? ?? false;
        if (adopted && tabId.isNotEmpty) {
          adoptPopupTab(
            tabId: tabId,
            url: url,
            openerTabId: openerId,
          );
        } else if (url.isNotEmpty) {
          openUrlInNewTab(url, activate: true, openerTabId: openerId);
        }
        break;

      case 'chromeVisibility':
        if (!_settings.autoHideBottomBar && !_settings.compactMode) return;
        final hidden = event['hidden'] as bool? ?? false;
        if (_settings.compactMode) {
          setBottomBarHidden(true);
        } else {
          setBottomBarHidden(hidden);
        }
        break;

      case 'scrollChanged':
        if (!_settings.autoHideBottomBar && !_settings.compactMode) return;
        final dy = (event['dy'] as num?)?.toInt() ?? 0;
        if (dy > 28 && !_bottomBarHidden) {
          setBottomBarHidden(true);
        } else if (dy < -18 && _bottomBarHidden && !_settings.compactMode) {
          setBottomBarHidden(false);
        }
        break;

      case 'fullScreen':
        final nextFs = event['fullScreen'] as bool? ?? false;
        _setFullScreenState(nextFs);
        break;

      case 'contextMenu':
        _pendingContextMenu = PageContextMenuEvent(
          tabId: tabId,
          linkUrl: event['linkUrl'] as String? ?? '',
          title: event['title'] as String? ?? '',
          imageUrl: event['imageUrl'] as String? ?? '',
        );
        _bumpAlertsVersion();
        break;

      case 'downloadStarted':
        final id = event['id'] as String? ?? _genId('dl');
        final isPrivateDl = (event['isPrivate'] as bool?) ?? activeTab.isPrivate;
        final item = DownloadItem(
          id: id,
          filename: event['filename'] as String? ?? 'file',
          url: event['url'] as String? ?? '',
          mimeType: event['mimeType'] as String? ?? 'application/octet-stream',
          status: 'downloading',
          progress: 0,
          totalBytes: (event['totalBytes'] as num?)?.toInt() ?? -1,
          startedAt: DateTime.now().millisecondsSinceEpoch,
        );
        _downloads.insert(0, item);
        if (_downloads.length > _kDownloadsCap) {
          _downloads.removeRange(_kDownloadsCap, _downloads.length);
        }
        showBanner('Downloading ${item.filename}');
        if (!isPrivateDl) {
          _schedulePersist(library: true);
        }
        _bumpDownloadsVersion();
        notifyListeners();
        break;

      case 'downloadUpdated':
      case 'downloadProgress':
        final id = event['id'] as String? ?? '';
        final idx = _downloads.indexWhere((d) => d.id == id);
        if (idx >= 0) {
          final prev = _downloads[idx];
          final total = (event['totalBytes'] as num?)?.toInt() ?? prev.totalBytes;
          final downloaded = (event['downloadedBytes'] as num?)?.toInt() ?? prev.downloadedBytes;
          final rawProg = (event['progress'] as num?)?.toInt();
          final computedProg = rawProg ??
              (total > 0 ? ((downloaded * 100) ~/ total).clamp(0, 100) : prev.progress);
          final next = prev.copyWith(
            status: event['status'] as String?,
            progress: (event['status'] == 'completed') ? 100 : computedProg,
            downloadedBytes: downloaded,
            totalBytes: total,
            filePath: event['filePath'] as String?,
          );
          _downloads[idx] = next;
          final statusChanged = prev.status != next.status;
          if (statusChanged && next.status == 'completed') {
            showBanner('Downloaded ${next.filename}');
          }
          _bumpDownloadsVersion();
          // Persist & notify global listeners ONLY on status transitions, never on 700ms progress ticks!
          if (statusChanged) {
            if (!activeTab.isPrivate) {
              _schedulePersist(library: true);
            }
            notifyListeners();
          }
        }
        break;

      case 'extensionInstallPrompt':
        _pendingExtensionInstall = PendingExtensionInstall(
          requestId: event['requestId'] as String? ?? '',
          name: event['name'] as String? ?? 'Firefox Extension',
          version: event['version'] as String? ?? '',
          permissions: (event['permissions'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const [],
        );
        _bumpAlertsVersion();
        break;

      case 'extensionsChanged':
        refreshExtensions();
        break;

      case 'jsPrompt':
        _jsPromptQueue.add(
          PendingJsPrompt(
            promptId: event['promptId'] as String? ?? '',
            type: event['promptType'] as String? ?? 'alert',
            title: event['title'] as String? ?? '',
            message: event['message'] as String? ?? '',
            defaultValue: event['defaultValue'] as String? ?? '',
            choices: (event['choices'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const [],
          ),
        );
        _bumpAlertsVersion();
        break;

      case 'externalIntentUrl':
        final url = event['url'] as String? ?? '';
        if (url.isNotEmpty) {
          openUrlWithSpaceRouting(url, activate: true);
        }
        break;

      case 'xpiDetected':
        final xpiUrl = event['url'] as String? ?? '';
        if (xpiUrl.isNotEmpty) {
          installExtensionFromUrl(xpiUrl);
        }
        break;

      default:
        break;
    }
  }

  void _applyBlockedContent({
    required String tabId,
    required int count,
    required List<String> hosts,
  }) {
    _totalTrackersBlocked += count;
    final idx = _tabIndexById[tabId];
    if (idx != null && idx >= 0 && idx < _tabs.length) {
      final current = _tabs[idx];
      List<String> domains = current.blockedDomains;
      List<String>? cloned;
      if (domains.length < _kBlockedDomainsCap && hosts.isNotEmpty) {
        for (final rawHost in hosts) {
          final host = rawHost.trim();
          if (host.isEmpty) continue;
          final activeList = cloned ?? domains;
          if (activeList.length >= _kBlockedDomainsCap) break;
          if (!activeList.contains(host)) {
            cloned ??= List<String>.from(domains);
            cloned.add(host);
          }
        }
      }
      final nextCount = current.trackersBlocked + count;
      final updated = current.copyWith(
        trackersBlocked: nextCount,
        blockedDomains: cloned ?? domains,
      );
      _tabs[idx] = updated;
      _tabsById[tabId] = updated;
      _invalidateTabListsCache();
      if (tabId == _activeTabId) {
        blockedCountNotifier.value = nextCount;
      }
    }
    _scheduleStatsPersist();
  }

  BrowserTab? _findTab(String tabId) => _tabsById[tabId];

  BrowserSpace _spaceForId(String spaceId) =>
      _spacesById[spaceId] ?? _spaces.first;

  void _updateTab(
    String tabId,
    BrowserTab Function(BrowserTab) transform, {
    bool persist = true,
    bool notifyGlobal = true,
  }) {
    final idx = _tabIndexById[tabId];
    if (idx == null || idx < 0 || idx >= _tabs.length) return;
    final old = _tabs[idx];
    final next = transform(old);
    if (old.structuralEquals(next)) return;

    _tabs[idx] = next;
    _tabsById[tabId] = next;

    // Maintain O(1) warm/sleeping counters incrementally
    final wasSleeping = old.isSleeping;
    final isSleepingNow = next.isSleeping;
    final wasWarm = !old.isSleeping && !old.isHomePage;
    final isWarmNow = !next.isSleeping && !next.isHomePage;
    if (wasSleeping != isSleepingNow) {
      _sleepingTabCount += isSleepingNow ? 1 : -1;
    }
    if (wasWarm != isWarmNow) {
      _warmTabCount += isWarmNow ? 1 : -1;
    }

    final structuralChanged = old.spaceId != next.spaceId ||
        old.isEssential != next.isEssential ||
        old.isPinned != next.isPinned ||
        old.sortOrder != next.sortOrder ||
        old.folderId != next.folderId;
    if (structuralChanged ||
        old.url != next.url ||
        old.title != next.title ||
        old.customTitle != next.customTitle ||
        old.faviconUrl != next.faviconUrl ||
        old.isSleeping != next.isSleeping) {
      _invalidateTabListsCache();
    }

    if (persist && !next.isPrivate) {
      _schedulePersist(boot: true);
    }

    if (tabId == _activeTabId) {
      _syncActiveTabChrome();
      if (old.isHomePage != next.isHomePage || old.spaceId != next.spaceId) {
        _syncLayoutMode();
      }
    }

    if (notifyGlobal) {
      _bumpTabsVersion();
      notifyListeners();
    }
  }

  void showBanner(String message) {
    if (_disposed) return;
    bannerNotifier.value = message;
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed && bannerNotifier.value == message) {
        bannerNotifier.value = null;
      }
    });
  }

  void setEngineOverlayHidden(bool hidden) {
    final prevHidden = _overlayHideCount > 0;
    if (hidden) {
      _overlayHideCount += 1;
    } else if (_overlayHideCount > 0) {
      _overlayHideCount -= 1;
    }
    final nextHidden = _overlayHideCount > 0;
    if (prevHidden == nextHidden) return;
    _bridge.setViewportVisible(!nextHidden);
    _syncLayoutMode();
    notifyListeners();
  }

  void setBottomBarHidden(bool hidden, {bool syncEngine = false}) {
    if (syncEngine) {
      _bridge.setChromeHidden(hidden);
    }
    if (_bottomBarHidden == hidden) return;
    _bottomBarHidden = hidden;
    _syncBottomBarHidden();
  }

  void _setFullScreenState(bool nextFs) {
    if (_isFullScreen == nextFs) return;
    _isFullScreen = nextFs;
    try {
      SystemChrome.setEnabledSystemUIMode(
        nextFs ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    } catch (_) {}
    _syncLayoutMode();
    notifyListeners();
  }

  Future<void> exitFullScreen() async {
    if (!_isFullScreen) return;
    await _bridge.exitFullScreen(_activeTabId);
    _setFullScreenState(false);
  }

  Future<void> closeExtensionPopup() async {
    if (!_extensionPopupOpen) return;
    _extensionPopupOpen = false;
    await _bridge.closeExtensionPopup();
  }

  Future<void> goBackInGlance() async {
    if (_glanceUrl == null) return;
    await _bridge.goBack('__glance__');
  }

  Future<void> toggleCompactMode() async {
    final next = !_settings.compactMode;
    _bottomBarHidden = next;
    _syncBottomBarHidden();
    _bridge.setChromeHidden(next);
    await updateSettings(_settings.copyWith(compactMode: next));
    showBanner(next ? 'Compact Mode enabled' : 'Compact Mode off');
  }

  void toggleFindBar([bool? value]) {
    final next = value ?? !_findBarOpen;
    if (_findBarOpen == next) return;
    _findBarOpen = next;
    if (!_findBarOpen) {
      _findDebounceTimer?.cancel();
      _lastFindQuery = '';
      _bridge.clearFind(_activeTabId);
    }
    _syncLayoutMode();
    notifyListeners();
  }

  Future<void> findInPage(String query, {bool backwards = false}) async {
    _findDebounceTimer?.cancel();
    if (query.trim().isEmpty) {
      _lastFindQuery = '';
      await _bridge.clearFind(_activeTabId);
      return;
    }
    // Pressing Next/Prev on the same query executes immediately without debounce
    if (query == _lastFindQuery) {
      await _bridge.findInPage(_activeTabId, query, backwards: backwards);
      return;
    }
    _lastFindQuery = query;
    final targetTabId = _activeTabId;
    _findDebounceTimer = Timer(const Duration(milliseconds: 150), () {
      if (_disposed) return;
      _bridge.findInPage(targetTabId, query, backwards: backwards);
    });
  }

  // --- Zen Copy Clean URL (Tracking Parameter Stripper) ---

  String cleanUrl(String rawUrl) {
    if (!_settings.stripTrackingParams) return rawUrl;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.queryParameters.isEmpty) return rawUrl;
    final cleaned = <String, String>{};
    uri.queryParameters.forEach((k, v) {
      final lk = k.toLowerCase();
      if (!_trackingParams.contains(lk) && !lk.startsWith('utm_')) {
        cleaned[k] = v;
      }
    });
    if (cleaned.length == uri.queryParameters.length) return rawUrl;
    return uri
        .replace(queryParameters: cleaned.isEmpty ? null : cleaned)
        .toString();
  }

  // --- Zen Spaces, Container Isolation, Locked Spaces & Space Routing ---

  BrowserSpace? matchSpaceRoute(String url) {
    for (final space in _spaces) {
      final pattern = space.routingPattern.trim();
      if (pattern.isEmpty || pattern.length > 256) continue;
      final regExp = _routingRegExpCache.putIfAbsent(pattern, () {
        try {
          return RegExp(pattern, caseSensitive: false);
        } catch (_) {
          return null;
        }
      });
      if (regExp != null && regExp.hasMatch(url)) {
        return space;
      }
    }
    return null;
  }

  Future<BrowserTab> openUrlWithSpaceRouting(
    String rawInput, {
    bool activate = true,
  }) async {
    final url = resolveInputToUrl(rawInput);
    final routedSpace = matchSpaceRoute(url);
    if (routedSpace != null &&
        routedSpace.id != _activeSpaceId &&
        !isSpaceCurrentlyLocked(routedSpace)) {
      showBanner('Routed to ${routedSpace.name} space');
      return createTab(
        spaceId: routedSpace.id,
        url: url,
        activate: activate,
      );
    }
    return openUrlInNewTab(url, activate: activate);
  }

  bool unlockSpacesWithPin(String pin) {
    if (SpacePinHasher.verify(pin, _settings.spaceLockPin)) {
      if (!SpacePinHasher.isHashed(_settings.spaceLockPin)) {
        _settings = _settings.copyWith(
          spaceLockPin: SpacePinHasher.hashPin(pin),
        );
        _schedulePersist(boot: true);
      }
      for (final s in _spaces) {
        if (s.isLocked) _unlockedSpaceIds.add(s.id);
      }
      _scheduleSpaceRelock();
      final spaceTabs = tabsInSpace(_activeSpaceId);
      if (spaceTabs.isEmpty) {
        createTab(spaceId: _activeSpaceId, activate: true);
      } else {
        final cur = _findTab(_activeTabId);
        if (cur == null || (!cur.isEssential && cur.spaceId != _activeSpaceId)) {
          final latest = spaceTabs.reduce(
            (a, b) => a.lastActiveAt >= b.lastActiveAt ? a : b,
          );
          activateTab(latest.id);
        } else if (!cur.isHomePage) {
          _attachTabToEngine(cur);
        }
      }
      _syncLayoutMode();
      notifyListeners();
      showBanner('Locked spaces unlocked');
      return true;
    }
    return false;
  }

  void lockSpacesNow() {
    _unlockedSpaceIds.clear();
    _spaceRelockTimer?.cancel();
    if (isSpaceCurrentlyLocked(activeSpace)) {
      _bridge.deactivatePrimary();
    }
    _syncLayoutMode();
    notifyListeners();
    showBanner('Locked spaces sealed');
  }

  void _scheduleSpaceRelock() {
    _spaceRelockTimer?.cancel();
    _spaceRelockTimer = Timer(const Duration(minutes: 5), () {
      if (!_disposed && _unlockedSpaceIds.isNotEmpty) {
        _unlockedSpaceIds.clear();
        if (isSpaceCurrentlyLocked(activeSpace)) {
          _bridge.deactivatePrimary();
        }
        _syncLayoutMode();
        notifyListeners();
      }
    });
  }

  Future<void> switchSpace(String spaceId) async {
    if (!_spacesById.containsKey(spaceId)) return;
    _activeSpaceId = spaceId;
    _bottomBarHidden = _settings.compactMode;
    _syncBottomBarHidden();
    final space = _spaceForId(spaceId);
    final spaceTabs = tabsInSpace(spaceId);
    if (isSpaceCurrentlyLocked(space)) {
      if (spaceTabs.isNotEmpty) {
        _activeTabId = spaceTabs.first.id;
      }
      await _bridge.deactivatePrimary();
      _schedulePersist(boot: true);
      _syncAllScopedNotifiers(bumpTabs: true);
      notifyListeners();
      return;
    }
    if (spaceTabs.isEmpty) {
      await createTab(spaceId: spaceId, activate: true);
      return;
    }
    final latest = spaceTabs.reduce(
      (a, b) => a.lastActiveAt >= b.lastActiveAt ? a : b,
    );
    await activateTab(latest.id);
  }

  void createSpace({
    required String name,
    required String iconKey,
    required int colorValue,
    int secondaryColorValue = 0xFF1F2436,
    bool isPrivate = false,
    bool useContainerIsolation = true,
    bool isLocked = false,
    String routingPattern = '',
  }) {
    final space = BrowserSpace(
      id: _genId('space'),
      name: name.trim().isEmpty ? 'Workspace' : name.trim(),
      iconKey: iconKey,
      colorValue: colorValue,
      secondaryColorValue: secondaryColorValue,
      isPrivate: isPrivate,
      useContainerIsolation: !isPrivate && useContainerIsolation,
      isLocked: isLocked,
      routingPattern: routingPattern.trim(),
      sortOrder: _spaces.length,
    );
    _spaces.add(space);
    _rebuildSpaceIndices();
    if (isLocked) {
      _unlockedSpaceIds.add(space.id);
      _scheduleSpaceRelock();
    }
    _schedulePersist(boot: true);
    switchSpace(space.id);
  }

  void updateSpace(
    String spaceId, {
    String? name,
    String? iconKey,
    int? colorValue,
    int? secondaryColorValue,
    bool? useContainerIsolation,
    bool? isLocked,
    String? routingPattern,
  }) {
    final idx = _spaces.indexWhere((s) => s.id == spaceId);
    if (idx < 0) return;
    final prev = _spaces[idx];
    final next = prev.copyWith(
      name: name,
      iconKey: iconKey,
      colorValue: colorValue,
      secondaryColorValue: secondaryColorValue,
      useContainerIsolation: useContainerIsolation,
      isLocked: isLocked,
      routingPattern: routingPattern,
    );
    _spaces[idx] = next;
    _rebuildSpaceIndices();
    if (!next.isPrivate && prev.useContainerIsolation != next.useContainerIsolation) {
      final affected = _tabs
          .where((t) => t.spaceId == spaceId && !t.isEssential && !t.isHomePage)
          .toList();
      if (affected.isNotEmpty) {
        final ids = affected.map((t) => t.id).toList();
        unawaited(_bridge.closeTabs(ids).then((_) {
          if (_disposed) return;
          final cur = _findTab(_activeTabId);
          if (cur != null && ids.contains(cur.id) && !isSpaceCurrentlyLocked(activeSpace)) {
            _attachTabToEngine(cur);
          }
        }));
      }
    }
    _schedulePersist(boot: true);
    _syncActiveTabChrome();
    _syncLayoutMode();
    notifyListeners();
  }

  Future<void> deleteSpace(String spaceId) async {
    if (_spaces.length <= 1) return;
    final toCloseIds = _tabs
        .where((t) => t.spaceId == spaceId && !t.isEssential)
        .map((t) => t.id)
        .toList();
    final deletingActiveSpace = _activeSpaceId == spaceId;
    final hadSplitInSpace =
        _splitTabId != null && toCloseIds.contains(_splitTabId);
    if (hadSplitInSpace) {
      _splitTabId = null;
    }
    if (toCloseIds.contains(_mediaTabId)) {
      _isMediaPlaying = false;
      _isMediaMuted = false;
      _mediaTabId = '';
      _syncMedia();
    }

    _tabs.removeWhere((t) => t.spaceId == spaceId && !t.isEssential);
    _folders.removeWhere((f) => f.spaceId == spaceId);
    _spaces.removeWhere((s) => s.id == spaceId);
    _unlockedSpaceIds.remove(spaceId);
    _rebuildSpaceIndices();

    // Reassign any Essential tabs that originated in the deleted space
    final fallbackSpaceId = _spaces.first.id;
    for (int i = 0; i < _tabs.length; i++) {
      if (_tabs[i].spaceId == spaceId && _tabs[i].isEssential) {
        _tabs[i] = _tabs[i].copyWith(spaceId: fallbackSpaceId);
      }
    }

    // Synchronously ensure `_tabs` is never empty before any await
    if (_tabs.isEmpty) {
      final fallbackSpace = _spaceForId(fallbackSpaceId);
      final replacement = BrowserTab(
        id: _genId('tab'),
        spaceId: fallbackSpaceId,
        url: kHomeUrl,
        title: 'New Tab',
        isPrivate: fallbackSpace.isPrivate,
        lastActiveAt: DateTime.now().millisecondsSinceEpoch,
        sortOrder: 0,
      );
      _tabs.add(replacement);
      _activeSpaceId = fallbackSpaceId;
      _activeTabId = replacement.id;
    } else if (deletingActiveSpace || !_tabs.any((t) => t.id == _activeTabId)) {
      _activeSpaceId = fallbackSpaceId;
      final fallbackTabs = _tabs
          .where((t) => !t.isEssential && t.spaceId == fallbackSpaceId)
          .toList();
      _activeTabId =
          fallbackTabs.isNotEmpty ? fallbackTabs.first.id : _tabs.first.id;
    }
    _rebuildTabIndices();

    if (hadSplitInSpace) {
      await _bridge.detachSplit();
    }
    if (toCloseIds.isNotEmpty) {
      await _bridge.closeTabs(toCloseIds);
    }
    if (_disposed) return;

    if (deletingActiveSpace) {
      await switchSpace(fallbackSpaceId);
      return;
    }
    _schedulePersist(boot: true);
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();
  }

  // --- Zen Nested Tab Folders ---

  TabFolder createFolder({
    required String name,
    required int colorValue,
    String? spaceId,
    String? parentFolderId,
  }) {
    final targetSpace = spaceId ?? _activeSpaceId;
    final folder = TabFolder(
      id: _genId('folder'),
      spaceId: targetSpace,
      parentFolderId: parentFolderId,
      name: name.trim().isEmpty ? 'Folder' : name.trim(),
      colorValue: colorValue,
      sortOrder: _folders
          .where((f) =>
              f.spaceId == targetSpace && f.parentFolderId == parentFolderId)
          .length,
    );
    _folders.add(folder);
    _schedulePersist(boot: true);
    _bumpTabsVersion();
    notifyListeners();
    return folder;
  }

  void updateFolder(
    String folderId, {
    String? name,
    int? colorValue,
    bool? isCollapsed,
  }) {
    final idx = _folders.indexWhere((f) => f.id == folderId);
    if (idx < 0) return;
    _folders[idx] = _folders[idx].copyWith(
      name: name,
      colorValue: colorValue,
      isCollapsed: isCollapsed,
    );
    _schedulePersist(boot: true);
    _bumpTabsVersion();
    notifyListeners();
  }

  void toggleFolderCollapsed(String folderId) {
    final idx = _folders.indexWhere((f) => f.id == folderId);
    if (idx < 0) return;
    _folders[idx] =
        _folders[idx].copyWith(isCollapsed: !_folders[idx].isCollapsed);
    _schedulePersist(boot: true);
    _bumpTabsVersion();
    notifyListeners();
  }

  Future<void> deleteFolder(String folderId, {bool closeTabs = false}) async {
    final toRemove = _collectFolderSubtree(folderId);
    bool switchedActive = false;
    if (closeTabs) {
      final targetIds = <String>[];
      final targetIdSet = <String>{};
      for (final t in _tabs) {
        if (t.folderId != null && toRemove.contains(t.folderId)) {
          targetIds.add(t.id);
          targetIdSet.add(t.id);
          if (!t.isPrivate && !t.isHomePage) {
            _closedTabs.insert(0, t);
            if (_closedTabs.length > 30) _closedTabs.removeLast();
          }
        }
      }
      if (targetIds.isNotEmpty) {
        final closedActive = targetIdSet.contains(_activeTabId);
        final closedSplit =
            _splitTabId != null && targetIdSet.contains(_splitTabId);
        _tabs.removeWhere((t) => targetIdSet.contains(t.id));
        for (int i = 0; i < _tabs.length; i++) {
          if (_tabs[i].parentTabId != null &&
              targetIdSet.contains(_tabs[i].parentTabId)) {
            _tabs[i] = _tabs[i].copyWith(clearParentTab: true);
          }
        }
        if (closedSplit) {
          _splitTabId = null;
        }
        if (targetIdSet.contains(_mediaTabId)) {
          _isMediaPlaying = false;
          _isMediaMuted = false;
          _mediaTabId = '';
          _syncMedia();
        }

        // Synchronously pick or create replacement before any await so `_tabs` is never empty
        String? nextActiveId;
        BrowserTab? createdReplacement;
        if (closedActive || _tabs.isEmpty) {
          if (_isFullScreen) _setFullScreenState(false);
          progressNotifier.value = 0;
          blockedCountNotifier.value = 0;
          _zapperActive = false;
          final remaining = _tabs
              .where((t) => !t.isEssential && t.spaceId == _activeSpaceId)
              .toList();
          if (remaining.isNotEmpty) {
            final next = remaining.reduce(
              (a, b) => a.lastActiveAt >= b.lastActiveAt ? a : b,
            );
            nextActiveId = next.id;
            _activeTabId = next.id;
          } else {
            final space = _spaceForId(_activeSpaceId);
            final replacement = BrowserTab(
              id: _genId('tab'),
              spaceId: _activeSpaceId,
              url: kHomeUrl,
              title: 'New Tab',
              isPrivate: space.isPrivate,
              lastActiveAt: DateTime.now().millisecondsSinceEpoch,
              sortOrder: 0,
            );
            _tabs.add(replacement);
            _activeTabId = replacement.id;
            createdReplacement = replacement;
          }
        }
        _rebuildTabIndices();
        _folders.removeWhere((f) => toRemove.contains(f.id));

        if (closedSplit) {
          await _bridge.detachSplit();
        }
        await _bridge.closeTabs(targetIds);
        if (_disposed) return;

        if (closedActive) {
          switchedActive = true;
          if (nextActiveId != null) {
            await activateTab(nextActiveId);
          } else if (createdReplacement != null) {
            await _bridge.deactivatePrimary();
            if (_disposed) return;
            _schedulePersist(boot: true);
            _syncAllScopedNotifiers(bumpTabs: true);
            notifyListeners();
          }
        }
      } else {
        _folders.removeWhere((f) => toRemove.contains(f.id));
      }
    } else {
      final parentId = _folders
          .firstWhere(
            (f) => f.id == folderId,
            orElse: () => const TabFolder(
              id: '',
              spaceId: '',
              name: '',
              colorValue: 0,
            ),
          )
          .parentFolderId;
      for (int i = 0; i < _tabs.length; i++) {
        if (_tabs[i].folderId != null && toRemove.contains(_tabs[i].folderId)) {
          _tabs[i] = parentId == null
              ? _tabs[i].copyWith(clearFolder: true)
              : _tabs[i].copyWith(folderId: parentId);
        }
      }
      _rebuildTabIndices();
      _folders.removeWhere((f) => toRemove.contains(f.id));
    }
    _schedulePersist(boot: true);
    if (!switchedActive) {
      _syncAllScopedNotifiers(bumpTabs: true);
      notifyListeners();
    }
  }

  Future<void> sleepFolderTabs(String folderId) async {
    final ids = _collectFolderSubtree(folderId);
    final toSleepIds = <String>[];
    for (int i = 0; i < _tabs.length; i++) {
      final t = _tabs[i];
      if (t.folderId != null &&
          ids.contains(t.folderId) &&
          t.id != _activeTabId &&
          t.id != _splitTabId &&
          !(t.id == _mediaTabId && _isMediaPlaying) &&
          !t.isPinned &&
          !t.isEssential &&
          !t.isSleeping &&
          !t.isHomePage) {
        _tabs[i] = t.copyWith(isSleeping: true, isLoading: false);
        toSleepIds.add(t.id);
      }
    }
    if (toSleepIds.isNotEmpty) {
      _rebuildTabIndices();
      _bumpTabsVersion();
      notifyListeners();
      await _bridge.sleepTabs(toSleepIds);
      showBanner('Unloaded ${toSleepIds.length} folder tabs');
    }
  }

  Set<String> _collectFolderSubtree(String rootId) {
    final set = <String>{rootId};
    bool changed = true;
    while (changed) {
      changed = false;
      for (final f in _folders) {
        if (f.parentFolderId != null &&
            set.contains(f.parentFolderId) &&
            set.add(f.id)) {
          changed = true;
        }
      }
    }
    return set;
  }

  // --- Tabs, Essentials, Pinned URL Reset, Rename & Sweep ---

  Future<BrowserTab> createTab({
    String? spaceId,
    String? folderId,
    String? parentTabId,
    String url = kHomeUrl,
    bool activate = true,
  }) async {
    final targetSpaceId = spaceId ?? _activeSpaceId;
    final space = _spaceForId(targetSpaceId);
    final now = DateTime.now().millisecondsSinceEpoch;
    final tab = BrowserTab(
      id: _genId('tab'),
      spaceId: targetSpaceId,
      folderId: folderId,
      parentTabId: parentTabId,
      url: url,
      title: url == kHomeUrl ? 'New Tab' : url,
      isPrivate: space.isPrivate,
      isSleeping: !activate && url != kHomeUrl,
      // Background tabs start with lastActiveAt = 0 so closing a foreground tab never jumps to an unvisited tab
      lastActiveAt: activate ? now : 0,
      sortOrder: _nextSortOrderForSpace(targetSpaceId),
    );
    _tabs.add(tab);
    _rebuildTabIndices();
    if (activate) {
      if (_isFullScreen) _setFullScreenState(false);
      _activeSpaceId = targetSpaceId;
      _activeTabId = tab.id;
      _bottomBarHidden = _settings.compactMode;
      _zapperActive = false;
      progressNotifier.value = tab.isHomePage ? 0 : 10;
      blockedCountNotifier.value = 0;
      if (tab.isHomePage) {
        await _bridge.deactivatePrimary();
      } else {
        await _attachTabToEngine(tab);
      }
      if (_disposed) return tab;
    }
    _enforceMaxWarmTabs(emitNotify: false);
    if (!tab.isPrivate) {
      _schedulePersist(boot: true);
    }
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();
    return tab;
  }

  /// Adopts a child GeckoSession created natively in GeckoSession.NavigationDelegate.onNewSession
  /// (preserves window.opener, OAuth/payment popups, and about:blank initial navigations without
  /// converting them to aether://home or double-loading).
  Future<BrowserTab> adoptPopupTab({
    required String tabId,
    required String url,
    String? openerTabId,
  }) async {
    final existing = _findTab(tabId);
    if (existing != null) {
      await activateTab(tabId);
      return existing;
    }
    final opener = openerTabId != null ? _findTab(openerTabId) : null;
    final targetSpaceId = opener?.spaceId ?? _activeSpaceId;
    final space = _spaceForId(targetSpaceId);
    final now = DateTime.now().millisecondsSinceEpoch;
    final initialUrl = url.trim().isEmpty ? 'about:blank' : url.trim();
    final tab = BrowserTab(
      id: tabId,
      spaceId: targetSpaceId,
      folderId: opener?.folderId,
      parentTabId: openerTabId,
      url: initialUrl,
      title: initialUrl == 'about:blank' ? 'Loading…' : hostOf(initialUrl),
      isPrivate: opener?.isPrivate ?? space.isPrivate,
      isDesktopMode: opener?.isDesktopMode ?? false,
      isSleeping: false,
      isLoading: true,
      progress: 12,
      lastActiveAt: now,
      sortOrder: _nextSortOrderForSpace(targetSpaceId),
    );
    _tabs.add(tab);
    if (_isFullScreen) _setFullScreenState(false);
    _activeSpaceId = targetSpaceId;
    _activeTabId = tab.id;
    _bottomBarHidden = _settings.compactMode;
    _zapperActive = false;
    _rebuildTabIndices();
    progressNotifier.value = 12;
    blockedCountNotifier.value = 0;

    // Update UI onstage first, then attach the already-open GeckoSession without calling loadUri
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();

    await _bridge.switchTab(
      tabId: tab.id,
      url: initialUrl,
      isPrivate: tab.isPrivate,
      desktopMode: tab.isDesktopMode,
      contextId: tab.isEssential ? 'aether_essentials' : space.containerContextId,
      loadIfNew: false,
      forceLoad: false,
    );
    if (_disposed) return tab;
    _enforceMaxWarmTabs(emitNotify: false);
    if (!tab.isPrivate) {
      _schedulePersist(boot: true);
    }
    return tab;
  }

  Future<BrowserTab> openUrlInNewTab(
    String rawInput, {
    bool activate = true,
    String? openerTabId,
    String? folderId,
  }) async {
    final url = resolveInputToUrl(rawInput);
    final opener = openerTabId != null ? _findTab(openerTabId) : null;
    return createTab(
      spaceId: opener?.spaceId ?? _activeSpaceId,
      folderId: folderId ?? opener?.folderId,
      parentTabId: openerTabId,
      url: url,
      activate: activate,
    );
  }

  Future<void> activateTab(String tabId) async {
    if (tabId == _splitTabId && tabId != _activeTabId) {
      await swapSplitPanes();
      return;
    }
    final idx = _tabIndexById[tabId];
    if (idx == null || idx < 0 || idx >= _tabs.length) return;
    final tab = _tabs[idx];

    if (_isFullScreen) _setFullScreenState(false);
    if (!tab.isEssential) {
      _activeSpaceId = tab.spaceId;
    }
    _activeTabId = tab.id;
    _bottomBarHidden = _settings.compactMode;
    _findBarOpen = false;
    _zapperActive = false;
    final now = DateTime.now().millisecondsSinceEpoch;

    final updated = tab.copyWith(lastActiveAt: now, isSleeping: false);
    _tabs[idx] = updated;
    _rebuildTabIndices();

    progressNotifier.value =
        updated.isHomePage ? 0 : (updated.isLoading ? updated.progress : 100);
    blockedCountNotifier.value = updated.trackersBlocked;

    if (updated.isHomePage) {
      await _bridge.deactivatePrimary();
    } else if (!isSpaceCurrentlyLocked(activeSpace)) {
      await _attachTabToEngine(updated);
    }
    _enforceMaxWarmTabs(emitNotify: false);
    if (!updated.isPrivate) {
      _schedulePersist(boot: true);
    }
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();
  }

  Future<void> _attachTabToEngine(BrowserTab tab) async {
    final space = _spaceForId(tab.spaceId);
    await _bridge.switchTab(
      tabId: tab.id,
      url: tab.url,
      isPrivate: tab.isPrivate,
      desktopMode: tab.isDesktopMode,
      contextId: tab.isEssential ? 'aether_essentials' : space.containerContextId,
      loadIfNew: true,
    );
  }

  Future<void> switchAdjacentTab(int delta) async {
    final list = activeSpaceTabs;
    if (list.length <= 1) return;
    final idx = list.indexWhere((t) => t.id == _activeTabId);
    if (idx < 0) return;
    final nextIdx = (idx + delta) % list.length;
    final wrapped = nextIdx < 0 ? list.length - 1 : nextIdx;
    await activateTab(list[wrapped].id);
  }

  void toggleEssentialTab(String tabId) {
    final tab = _findTab(tabId);
    if (tab == null || tab.isPrivate || tab.isHomePage) return;
    final next = !tab.isEssential;
    _updateTab(
      tabId,
      (t) => t.copyWith(
        isEssential: next,
        isPinned: next ? true : t.isPinned,
        pinnedUrl: next ? (t.pinnedUrl ?? t.url) : t.pinnedUrl,
        clearFolder: next,
        isSleeping: false,
      ),
    );
    // Re-open session under the new container context (aether_essentials vs space container)
    final updated = _findTab(tabId);
    if (updated != null && !updated.isHomePage) {
      unawaited(_bridge.closeTab(tabId).then((_) {
        if (!_disposed && _activeTabId == tabId) {
          _attachTabToEngine(updated);
        }
      }));
    }
    showBanner(next ? 'Added to Zen Essentials' : 'Removed from Essentials');
  }

  void togglePinTab(String tabId) {
    final tab = _findTab(tabId);
    if (tab == null) return;
    final next = !tab.isPinned;
    _updateTab(
      tabId,
      (t) => t.copyWith(
        isPinned: next,
        isEssential: next ? t.isEssential : false,
        pinnedUrl: next ? (t.pinnedUrl ?? (t.isHomePage ? null : t.url)) : null,
        clearPinnedUrl: !next,
        clearFolder: next,
        isSleeping: false,
      ),
    );
  }

  Future<void> resetPinnedTabUrl(String tabId) async {
    final tab = _findTab(tabId);
    if (tab == null || tab.pinnedUrl == null || tab.pinnedUrl!.isEmpty) return;
    await activateTab(tabId);
    await navigateCurrentTab(tab.pinnedUrl!);
    showBanner('Reset to pinned URL');
  }

  void renameTab(String tabId, String customTitle) {
    _updateTab(tabId, (t) => t.copyWith(customTitle: customTitle.trim()));
  }

  /// Zen "Sweep": closes all unpinned, non-essential, non-active tabs in active space in 1 batch!
  Future<int> sweepUnpinnedTabs() async {
    final targetIds = <String>[];
    final targetSet = <String>{};
    for (final t in activeSpaceTabs) {
      if (!t.isPinned &&
          !t.isEssential &&
          t.id != _activeTabId &&
          t.id != _splitTabId) {
        targetIds.add(t.id);
        targetSet.add(t.id);
        if (!t.isPrivate && !t.isHomePage) {
          _closedTabs.insert(0, t);
          if (_closedTabs.length > 30) _closedTabs.removeLast();
        }
      }
    }
    if (targetIds.isEmpty) {
      showBanner('Workspace is already tidy');
      return 0;
    }

    _tabs.removeWhere((t) => targetSet.contains(t.id));
    for (int i = 0; i < _tabs.length; i++) {
      if (_tabs[i].parentTabId != null &&
          targetSet.contains(_tabs[i].parentTabId)) {
        _tabs[i] = _tabs[i].copyWith(clearParentTab: true);
      }
    }
    if (targetSet.contains(_mediaTabId)) {
      _isMediaPlaying = false;
      _isMediaMuted = false;
      _mediaTabId = '';
      _syncMedia();
    }
    _rebuildTabIndices();
    await _bridge.closeTabs(targetIds);
    _schedulePersist(boot: true);
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();
    showBanner('Swept ${targetIds.length} unpinned tabs');
    return targetIds.length;
  }

  Future<void> closeTab(String tabId) async {
    final tab = _findTab(tabId);
    if (tab == null) return;

    final wasActive = _activeTabId == tabId;
    final openerId = tab.parentTabId;
    final fallbackSpaceId = tab.isEssential ? _activeSpaceId : tab.spaceId;

    // Remove synchronously FIRST so rapid double-taps can never close the same tab twice.
    _tabs.removeWhere((t) => t.id == tabId);
    for (int i = 0; i < _tabs.length; i++) {
      if (_tabs[i].parentTabId == tabId) {
        _tabs[i] = _tabs[i].copyWith(clearParentTab: true);
      }
    }

    // Choose the next active tab synchronously BEFORE any await so `_tabs` is NEVER empty during an await!
    String? nextTabIdToActivate;
    BrowserTab? createdReplacement;
    if (wasActive) {
      if (_isFullScreen) _setFullScreenState(false);
      progressNotifier.value = 0;
      blockedCountNotifier.value = 0;
      _zapperActive = false;

      // 1. Always return to the opener/parent tab first when closing a popup or child tab!
      if (openerId != null && _tabs.any((t) => t.id == openerId)) {
        nextTabIdToActivate = openerId;
      } else {
        final remaining = _tabs
            .where((t) => !t.isEssential && t.spaceId == fallbackSpaceId)
            .toList();
        if (remaining.isNotEmpty) {
          final next = remaining.reduce((a, b) {
            if (a.lastActiveAt != b.lastActiveAt) {
              return a.lastActiveAt > b.lastActiveAt ? a : b;
            }
            // Tie-breaker: prefer a real webpage over a blank Start Page
            if (a.isHomePage != b.isHomePage) {
              return a.isHomePage ? b : a;
            }
            return b;
          });
          nextTabIdToActivate = next.id;
        } else {
          final essentials = _tabs.where((t) => t.isEssential).toList();
          if (essentials.isNotEmpty) {
            final nextEss = essentials.reduce(
              (a, b) => a.lastActiveAt >= b.lastActiveAt ? a : b,
            );
            nextTabIdToActivate = nextEss.id;
          } else {
            final space = _spaceForId(fallbackSpaceId);
            final replacement = BrowserTab(
              id: _genId('tab'),
              spaceId: fallbackSpaceId,
              url: kHomeUrl,
              title: 'New Tab',
              isPrivate: space.isPrivate,
              lastActiveAt: DateTime.now().millisecondsSinceEpoch,
              sortOrder: 0,
            );
            _tabs.add(replacement);
            _activeSpaceId = fallbackSpaceId;
            _activeTabId = replacement.id;
            createdReplacement = replacement;
          }
        }
      }
      if (nextTabIdToActivate != null) {
        _activeTabId = nextTabIdToActivate;
      }
    }
    _rebuildTabIndices();

    if (!tab.isPrivate && !tab.isHomePage) {
      _closedTabs.insert(0, tab);
      if (_closedTabs.length > 30) _closedTabs.removeLast();
    }

    if (_splitTabId == tabId) {
      _splitTabId = null;
      await _bridge.detachSplit();
    }
    if (_mediaTabId == tabId) {
      _isMediaPlaying = false;
      _isMediaMuted = false;
      _mediaTabId = '';
      _syncMedia();
    }

    await _bridge.closeTab(tabId);
    if (_disposed) return;

    if (wasActive) {
      if (nextTabIdToActivate != null) {
        await activateTab(nextTabIdToActivate);
        return;
      }
      if (createdReplacement != null) {
        await _bridge.deactivatePrimary();
        if (_disposed) return;
        if (!createdReplacement.isPrivate) {
          _schedulePersist(boot: true);
        }
        _syncAllScopedNotifiers(bumpTabs: true);
        notifyListeners();
        return;
      }
    }
    if (!tab.isPrivate) {
      _schedulePersist(boot: true);
    }
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();
  }

  Future<void> reopenClosedTab(BrowserTab tab) async {
    _closedTabs.removeWhere((t) => t.id == tab.id);
    final spaceExists = _spacesById.containsKey(tab.spaceId);
    await createTab(
      spaceId: spaceExists ? tab.spaceId : _activeSpaceId,
      folderId:
          _folders.any((f) => f.id == tab.folderId) ? tab.folderId : null,
      url: tab.url,
      activate: true,
    );
  }

  Future<void> undoCloseTab() async {
    if (_closedTabs.isEmpty) return;
    await reopenClosedTab(_closedTabs.first);
  }

  Future<void> duplicateTab(String tabId) async {
    final tab = _findTab(tabId);
    if (tab == null) return;
    await createTab(
      spaceId: tab.spaceId,
      folderId: tab.folderId,
      parentTabId: tab.id,
      url: tab.url,
      activate: true,
    );
  }

  void moveTabToFolder(String tabId, String? folderId) {
    _updateTab(
      tabId,
      (t) => folderId == null
          ? t.copyWith(clearFolder: true)
          : t.copyWith(
              folderId: folderId,
              // Folders hold unpinned tabs; unpin cleanly when filing into a folder
              isPinned: false,
              isEssential: false,
              clearPinnedUrl: true,
            ),
    );
  }

  Future<void> moveTabToSpace(String tabId, String targetSpaceId) async {
    if (!_spacesById.containsKey(targetSpaceId)) return;
    final idx = _tabIndexById[tabId];
    if (idx == null || idx < 0 || idx >= _tabs.length) return;
    final tab = _tabs[idx];
    if (tab.spaceId == targetSpaceId && !tab.isEssential) return;
    final targetSpace = _spaceForId(targetSpaceId);

    if (_splitTabId == tabId) {
      _splitTabId = null;
      await _bridge.detachSplit();
    }

    // Close session so Gecko re-opens it inside the target Space's Container!
    await _bridge.closeTab(tabId);

    final updated = tab.copyWith(
      spaceId: targetSpaceId,
      clearFolder: true,
      isEssential: false,
      isPrivate: targetSpace.isPrivate,
      sortOrder: _nextSortOrderForSpace(targetSpaceId),
    );
    _tabs[idx] = updated;
    _rebuildTabIndices();

    if (_activeTabId == tabId) {
      _activeSpaceId = targetSpaceId;
      if (!updated.isHomePage && !isSpaceCurrentlyLocked(targetSpace)) {
        await _attachTabToEngine(updated);
      } else {
        await _bridge.deactivatePrimary();
      }
    } else if (tabsInSpace(_activeSpaceId).isEmpty) {
      await createTab(spaceId: _activeSpaceId, activate: true);
      return;
    }
    _schedulePersist(boot: true);
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();
  }

  /// Robust O(N) ID-based tab repositioning across Essentials, Pinned, Folders, and Ungrouped tabs.
  void reorderTabById(String draggedTabId, String targetTabId) {
    if (draggedTabId == targetTabId) return;
    final dragged = _findTab(draggedTabId);
    final target = _findTab(targetTabId);
    if (dragged == null || target == null) return;

    // 1. Essentials reordering (O(N))
    if (dragged.isEssential && target.isEssential) {
      final list = List<BrowserTab>.of(essentialTabs);
      final oldIdx = list.indexWhere((t) => t.id == draggedTabId);
      final newIdx = list.indexWhere((t) => t.id == targetTabId);
      if (oldIdx < 0 || newIdx < 0) return;
      final moved = list.removeAt(oldIdx);
      list.insert(newIdx, moved);
      for (int i = 0; i < list.length; i++) {
        final idx = _tabIndexById[list[i].id];
        if (idx != null) _tabs[idx] = _tabs[idx].copyWith(sortOrder: i);
      }
      _rebuildTabIndices();
      _schedulePersist(boot: true);
      _bumpTabsVersion();
      notifyListeners();
      return;
    }

    // 2. Same-space reordering (O(N))
    final spaceId = target.spaceId;
    final dIdx = _tabIndexById[draggedTabId];
    if (dIdx == null) return;

    _tabs[dIdx] = _tabs[dIdx].copyWith(
      spaceId: spaceId,
      isEssential: false,
      isPinned: target.isPinned,
      pinnedUrl: target.isPinned
          ? (_tabs[dIdx].pinnedUrl ??
              (_tabs[dIdx].isHomePage ? null : _tabs[dIdx].url))
          : null,
      clearPinnedUrl: !target.isPinned,
      folderId: target.isPinned ? null : target.folderId,
      clearFolder: target.isPinned || target.folderId == null,
    );

    final sectionList = _tabs
        .where((t) =>
            t.spaceId == spaceId &&
            !t.isEssential &&
            t.isPinned == target.isPinned &&
            (target.isPinned || t.folderId == target.folderId))
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final oldIdx = sectionList.indexWhere((t) => t.id == draggedTabId);
    final newIdx = sectionList.indexWhere((t) => t.id == targetTabId);
    if (oldIdx < 0 || newIdx < 0) return;

    final moved = sectionList.removeAt(oldIdx);
    sectionList.insert(newIdx, moved);

    for (int i = 0; i < sectionList.length; i++) {
      final idx = _tabIndexById[sectionList[i].id];
      if (idx != null) {
        _tabs[idx] = _tabs[idx].copyWith(sortOrder: i);
      }
    }
    _rebuildTabIndices();
    _schedulePersist(boot: true);
    _bumpTabsVersion();
    notifyListeners();
  }

  /// O(N) index-based tab reorder in a space (used by ReorderableListView.builder).
  void reorderTabsInSpace(
    String spaceId,
    int oldIndex,
    int newIndex, {
    bool isLegacyPreRemovalIndex = false,
  }) {
    final list = List<BrowserTab>.of(tabsInSpace(spaceId));
    if (oldIndex < 0 || oldIndex >= list.length) return;
    int targetIdx = isLegacyPreRemovalIndex && newIndex > oldIndex
        ? newIndex - 1
        : newIndex;
    targetIdx = targetIdx.clamp(0, list.length - 1);
    if (oldIndex == targetIdx) return;

    final moved = list.removeAt(oldIndex);
    final targetNeighbor = list[targetIdx.clamp(0, list.length - 1)];

    // Match pinned state if dragged across the pinned/unpinned divider so it never snaps back!
    final alignedMoved = moved.isPinned != targetNeighbor.isPinned
        ? moved.copyWith(
            isPinned: targetNeighbor.isPinned,
            pinnedUrl: targetNeighbor.isPinned
                ? (moved.pinnedUrl ?? (moved.isHomePage ? null : moved.url))
                : null,
            clearPinnedUrl: !targetNeighbor.isPinned,
            clearFolder: targetNeighbor.isPinned,
          )
        : moved;

    list.insert(targetIdx, alignedMoved);
    for (int i = 0; i < list.length; i++) {
      final idx = _tabIndexById[list[i].id];
      if (idx != null) {
        _tabs[idx] = list[i].copyWith(sortOrder: i);
      }
    }
    _rebuildTabIndices();
    _schedulePersist(boot: true);
    _bumpTabsVersion();
    notifyListeners();
  }

  // --- Zen Split View ---

  Future<void> openSplitViewWithTab(String otherTabId) async {
    if (otherTabId == _activeTabId) return;
    final idx = _tabIndexById[otherTabId];
    if (idx == null) return;
    final other = _tabs[idx];
    _splitTabId = other.id;
    _tabs[idx] = other.copyWith(
      isSleeping: false,
      lastActiveAt: DateTime.now().millisecondsSinceEpoch,
    );
    _rebuildTabIndices();

    final space = _spaceForId(other.spaceId);
    if (!other.isHomePage) {
      await _bridge.attachSplitTab(
        tabId: other.id,
        url: other.url,
        isPrivate: other.isPrivate,
        desktopMode: other.isDesktopMode,
        contextId:
            other.isEssential ? 'aether_essentials' : space.containerContextId,
      );
    }
    showBanner('Split View active');
    _syncLayoutMode();
    _bumpTabsVersion();
    notifyListeners();
  }

  Future<void> openUrlInSplitView(String rawUrl) async {
    final tab = await openUrlInNewTab(rawUrl, activate: false);
    await openSplitViewWithTab(tab.id);
  }

  Future<void> swapSplitPanes() async {
    final second = _splitTabId;
    if (second == null) return;
    final first = _activeTabId;
    _activeTabId = second;
    _splitTabId = first;
    final primary = _findTab(_activeTabId);
    final secondary = _findTab(_splitTabId!);
    if (primary != null && !primary.isEssential) {
      _activeSpaceId = primary.spaceId;
    }
    if (primary != null && !primary.isHomePage) {
      await _attachTabToEngine(primary);
    } else {
      await _bridge.deactivatePrimary();
    }
    if (secondary != null && !secondary.isHomePage) {
      final sp = _spaceForId(secondary.spaceId);
      await _bridge.attachSplitTab(
        tabId: secondary.id,
        url: secondary.url,
        isPrivate: secondary.isPrivate,
        desktopMode: secondary.isDesktopMode,
        contextId: secondary.isEssential
            ? 'aether_essentials'
            : sp.containerContextId,
      );
    } else {
      await _bridge.detachSplit();
      _splitTabId = first;
    }
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();
  }

  void toggleSplitOrientation() {
    _splitSideBySide = !_splitSideBySide;
    _syncLayoutMode();
    notifyListeners();
  }

  void updateSplitRatio(double ratio, {bool persist = true}) {
    final clamped = ratio.clamp(0.25, 0.75);
    if (_splitRatio == clamped) return;
    _splitRatio = clamped;
    splitRatioNotifier.value = clamped;
  }

  void setSplitRatio(double ratio) => updateSplitRatio(ratio, persist: false);

  Future<void> closeSplitView() async {
    if (_splitTabId == null) return;
    _splitTabId = null;
    await _bridge.detachSplit();
    _syncLayoutMode();
    notifyListeners();
  }

  // --- Zen Glance (Floating Link Preview Modal) ---

  Future<void> openGlance(String rawUrl, {String title = ''}) async {
    final url = resolveInputToUrl(rawUrl);
    _glanceUrl = url;
    _glanceTitle = title.isNotEmpty ? title : hostOf(url);
    _glanceLoading = true;
    _glanceProgress = 10;
    _glanceCanGoBack = false;
    _syncGlance();
    await _bridge.openGlance(
      url: url,
      isPrivate: activeSpace.isPrivate,
      contextId: activeSpace.containerContextId,
    );
  }

  Future<void> promoteGlanceToFullTab() async {
    final url = _glanceUrl;
    if (url == null || url.isEmpty) return;
    final title = _glanceTitle.isNotEmpty ? _glanceTitle : hostOf(url);
    _glanceUrl = null;
    _glanceTitle = '';
    _glanceLoading = false;
    _glanceProgress = 0;
    _glanceCanGoBack = false;

    final now = DateTime.now().millisecondsSinceEpoch;
    final tab = BrowserTab(
      id: _genId('tab'),
      spaceId: _activeSpaceId,
      parentTabId: _activeTabId,
      url: url,
      title: title,
      isPrivate: activeSpace.isPrivate,
      isSleeping: false,
      lastActiveAt: now,
      sortOrder: _nextSortOrderForSpace(_activeSpaceId),
    );
    _tabs.add(tab);
    _activeTabId = tab.id;
    _rebuildTabIndices();
    // Bring primary GeckoViewport onstage BEFORE attaching the promoted session
    _syncAllScopedNotifiers(bumpTabs: true);
    notifyListeners();

    await _bridge.promoteGlance(tab.id);
    if (_disposed) return;
    if (!tab.isPrivate) {
      _schedulePersist(boot: true);
    }
  }

  Future<void> closeGlance() async {
    if (_glanceUrl == null) return;
    _glanceUrl = null;
    _glanceTitle = '';
    _glanceLoading = false;
    _glanceProgress = 0;
    _glanceCanGoBack = false;
    _syncGlance();
    await _bridge.closeGlance();
  }

  // --- Zen Tab Unloader / RAM Hibernation ---

  Future<void> sleepTab(String tabId) async {
    final tab = _findTab(tabId);
    if (tab == null ||
        tab.id == _activeTabId ||
        tab.id == _splitTabId ||
        tab.isHomePage ||
        tab.isSleeping) {
      return;
    }
    // Mark sleeping synchronously BEFORE awaiting bridge (persist: false — transient!)
    _updateTab(
      tabId,
      (t) => t.copyWith(isSleeping: true, isLoading: false),
      persist: false,
    );
    await _bridge.sleepTab(tabId);
  }

  Future<int> sleepInactiveTabs() async {
    final toSleepIds = <String>[];
    for (int i = 0; i < _tabs.length; i++) {
      final t = _tabs[i];
      if (t.id != _activeTabId &&
          t.id != _splitTabId &&
          !(t.id == _mediaTabId && _isMediaPlaying) &&
          !t.isPinned &&
          !t.isEssential &&
          !t.isSleeping &&
          !t.isHomePage) {
        _tabs[i] = t.copyWith(isSleeping: true, isLoading: false);
        toSleepIds.add(t.id);
      }
    }
    if (toSleepIds.isNotEmpty) {
      _rebuildTabIndices();
      _bumpTabsVersion();
      notifyListeners();
      await _bridge.sleepTabs(toSleepIds);
      showBanner('Unloaded ${toSleepIds.length} tabs to save RAM');
    } else {
      showBanner('Memory already optimized');
    }
    return toSleepIds.length;
  }

  void _runAutoSleepSweep() {
    if (_settings.autoSleepMinutes <= 0) return;
    final cutoff = DateTime.now().millisecondsSinceEpoch -
        (_settings.autoSleepMinutes * 60 * 1000);
    final toSleepIds = <String>[];
    for (int i = 0; i < _tabs.length; i++) {
      final t = _tabs[i];
      if (t.id != _activeTabId &&
          t.id != _splitTabId &&
          !(t.id == _mediaTabId && _isMediaPlaying) &&
          !t.isPinned &&
          !t.isEssential &&
          !t.isSleeping &&
          !t.isHomePage &&
          t.lastActiveAt < cutoff) {
        _tabs[i] = t.copyWith(isSleeping: true, isLoading: false);
        toSleepIds.add(t.id);
      }
    }
    if (toSleepIds.isNotEmpty) {
      _rebuildTabIndices();
      _bridge.sleepTabs(toSleepIds);
      _bumpTabsVersion();
      notifyListeners();
    }
    _enforceMaxWarmTabs();
  }

  void _enforceMaxWarmTabs({bool emitNotify = true}) {
    final cap = _settings.maxWarmTabs;
    if (cap <= 0 || _warmTabCount <= cap) return;
    final candidates = _tabs
        .where((t) =>
            t.id != _activeTabId &&
            t.id != _splitTabId &&
            !(t.id == _mediaTabId && _isMediaPlaying) &&
            !t.isPinned &&
            !t.isEssential &&
            !t.isSleeping &&
            !t.isHomePage)
        .toList()
      ..sort((a, b) => a.lastActiveAt.compareTo(b.lastActiveAt));

    int excess = _warmTabCount - cap;
    final toSleepIds = <String>[];
    for (final t in candidates) {
      if (excess <= 0) break;
      final idx = _tabIndexById[t.id];
      if (idx != null) {
        _tabs[idx] = _tabs[idx].copyWith(isSleeping: true, isLoading: false);
        toSleepIds.add(t.id);
        excess--;
      }
    }
    if (toSleepIds.isNotEmpty) {
      _rebuildTabIndices();
      _bridge.sleepTabs(toSleepIds);
      if (emitNotify) {
        _bumpTabsVersion();
        notifyListeners();
      }
    }
  }

  // --- Navigation & Zen Floating Command/URL Bar ---

  bool _isLikelyUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == kHomeUrl || trimmed == 'about:blank') {
      return true;
    }
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('about:') ||
        lower.startsWith('moz-extension:')) {
      return true;
    }
    if (!trimmed.contains(' ')) {
      if (lower.startsWith('localhost') || _ipv4RegExp.hasMatch(trimmed)) {
        return true;
      }
      if (_domainRegExp.hasMatch(trimmed)) {
        return true;
      }
    }
    return false;
  }

  String resolveInputToUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return kHomeUrl;
    if (trimmed == kHomeUrl || trimmed == 'about:blank') return kHomeUrl;

    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('about:') ||
        lower.startsWith('moz-extension:')) {
      return trimmed;
    }

    if (!trimmed.contains(' ')) {
      if (lower.startsWith('localhost') || _ipv4RegExp.hasMatch(trimmed)) {
        return 'http://$trimmed';
      }
      if (_domainRegExp.hasMatch(trimmed)) {
        return 'https://$trimmed';
      }
    }
    return _settings.activeSearchEngine.buildSearchUrl(trimmed);
  }

  List<OmniboxSuggestion> getSuggestions(String query) {
    final q = query.trim().toLowerCase();
    final results = <OmniboxSuggestion>[];

    // Zen Slash Commands in Floating URL Bar
    if (q.startsWith('/')) {
      if (q.startsWith('/glance ') && query.trim().length > 8) {
        final target = query.trim().substring(8).trim();
        final resolvedGlance = resolveInputToUrl(target);
        results.add(OmniboxSuggestion(
          type: 'command',
          title: 'Quick Glance "$target"',
          subtitle: 'Open in floating Little-Zen mini-window',
          url: resolvedGlance,
          commandId: 'glance',
        ));
        return results;
      }
      const commands = [
        ('glance', '/glance', 'Quick Lookup floating mini-window'),
        ('pdf', '/pdf', 'Save current page as PDF to Downloads'),
        ('print', '/print', 'Print current page'),
        ('share', '/share', 'Share clean link (strip trackers)'),
        ('compact', '/compact', 'Toggle Zen Compact Mode'),
        ('split', '/split', 'Split View with another tab'),
        ('sleep', '/sleep', 'Unload inactive tabs to save RAM'),
        ('sweep', '/sweep', 'Sweep unpinned tabs in workspace'),
        ('zap', '/zap', 'Launch Element Zapper on current page'),
        ('reader', '/reader', 'Toggle Reader Mode'),
        ('dark', '/dark', 'Toggle Force Dark on current site'),
        ('lock', '/lock', 'Lock all protected spaces now'),
      ];
      final needle = q.length > 1 ? q.substring(1) : '';
      for (final (id, cmd, desc) in commands) {
        if (q == '/' ||
            cmd.contains(q) ||
            desc.toLowerCase().contains(needle)) {
          results.add(OmniboxSuggestion(
            type: 'command',
            title: cmd,
            subtitle: desc,
            url: '',
            commandId: id,
          ));
        }
      }
      return results;
    }

    final seenUrls = <String>{};

    if (q.isEmpty) {
      for (final b in _bookmarks.take(4)) {
        seenUrls.add(b.url);
        results.add(OmniboxSuggestion(
          type: 'bookmark',
          title: b.title,
          subtitle: b.url,
          url: b.url,
        ));
      }
      for (final h in _history.take(5)) {
        if (seenUrls.add(h.url)) {
          results.add(OmniboxSuggestion(
            type: 'history',
            title: h.title,
            subtitle: h.url,
            url: h.url,
          ));
        }
      }
      return results;
    }

    final resolved = resolveInputToUrl(query);
    final isUrl = _isLikelyUrl(query);
    seenUrls.add(resolved);
    results.add(OmniboxSuggestion(
      type: isUrl ? 'url' : 'search',
      title: isUrl ? resolved : 'Search "${query.trim()}"',
      subtitle: isUrl
          ? 'Navigate directly'
          : 'Search with ${_settings.activeSearchEngine.name}',
      url: resolved,
    ));

    final activeIsPrivate = activeSpace.isPrivate;
    for (final t in _tabs) {
      if (t.isHomePage) continue;
      if (t.isPrivate && !activeIsPrivate) continue;
      if (isSpaceCurrentlyLocked(_spaceForId(t.spaceId))) continue;
      if (t.lowerDisplayTitle.contains(q) || t.lowerUrl.contains(q)) {
        seenUrls.add(t.url);
        results.add(OmniboxSuggestion(
          type: 'tab',
          title: t.displayTitle,
          subtitle: 'Switch to open tab · ${t.displayHost}',
          url: t.url,
          tabId: t.id,
        ));
      }
      if (results.length >= 4) break;
    }

    for (final b in _bookmarks) {
      if (b.lowerTitle.contains(q) || b.lowerUrl.contains(q)) {
        if (seenUrls.add(b.url)) {
          results.add(OmniboxSuggestion(
            type: 'bookmark',
            title: b.title,
            subtitle: b.url,
            url: b.url,
          ));
        }
      }
      if (results.length >= 8) break;
    }

    // Frequency-weighted history ranking with memoized lowercase keys + O(1) Set dedup
    final matchingHistory = <HistoryEntry>[];
    for (final h in _history) {
      if (h.lowerTitle.contains(q) || h.lowerUrl.contains(q)) {
        matchingHistory.add(h);
      }
    }
    matchingHistory.sort((a, b) => b.visitCount.compareTo(a.visitCount));

    for (final h in matchingHistory) {
      if (seenUrls.add(h.url)) {
        results.add(OmniboxSuggestion(
          type: 'history',
          title: h.title,
          subtitle: h.url,
          url: h.url,
        ));
      }
      if (results.length >= 12) break;
    }

    return results;
  }

  Future<void> navigateTab(String tabId, String rawInput) async {
    if (tabId == _activeTabId) {
      await navigateCurrentTab(rawInput);
      return;
    }
    final tab = _findTab(tabId);
    if (tab == null) {
      await navigateCurrentTab(rawInput);
      return;
    }
    final url = resolveInputToUrl(rawInput);
    if (url == kHomeUrl) {
      _updateTab(
        tab.id,
        (t) => t.copyWith(
          url: kHomeUrl,
          title: 'New Tab',
          isLoading: false,
          progress: 0,
          canGoBack: false,
          canGoForward: false,
          faviconUrl: '',
          themeColorHex: '',
          isReaderMode: false,
          trackersBlocked: 0,
          blockedDomains: const [],
        ),
        persist: true,
      );
      if (tab.id == _splitTabId) {
        await _bridge.detachSplit();
      }
      await _bridge.closeTab(tab.id);
      _syncLayoutMode();
      return;
    }

    final wasHome = tab.isHomePage || tab.isSleeping;
    final newOrigin = tab.displayHost != hostOf(url);
    _updateTab(
      tab.id,
      (t) => t.copyWith(
        url: url,
        title: Uri.tryParse(url)?.host ?? url,
        isLoading: true,
        progress: 10,
        isSleeping: false,
        isReaderMode: false,
        faviconUrl: newOrigin ? '' : t.faviconUrl,
        themeColorHex: newOrigin ? '' : t.themeColorHex,
        trackersBlocked: 0,
        blockedDomains: const [],
        lastActiveAt: DateTime.now().millisecondsSinceEpoch,
      ),
      persist: true,
    );
    _syncLayoutMode();

    if (tab.id == _splitTabId) {
      if (wasHome) {
        final space = _spaceForId(tab.spaceId);
        await _bridge.attachSplitTab(
          tabId: tab.id,
          url: url,
          isPrivate: tab.isPrivate,
          desktopMode: tab.isDesktopMode,
          contextId:
              tab.isEssential ? 'aether_essentials' : space.containerContextId,
        );
      } else {
        await _bridge.loadUrl(tabId: tab.id, url: url);
      }
    } else {
      await _bridge.loadUrl(tabId: tab.id, url: url);
    }
  }

  Future<void> navigateCurrentTab(String rawInput) async {
    final url = resolveInputToUrl(rawInput);

    // Check Zen Space Routing rules when navigating from Home page
    if (activeTab.isHomePage && !activeSpace.isPrivate && url != kHomeUrl) {
      final routed = matchSpaceRoute(url);
      if (routed != null &&
          routed.id != _activeSpaceId &&
          !isSpaceCurrentlyLocked(routed)) {
        showBanner('Routed to ${routed.name} space');
        await createTab(spaceId: routed.id, url: url, activate: true);
        return;
      }
    }

    final tab = activeTab;
    if (_isFullScreen) _setFullScreenState(false);
    setBottomBarHidden(_settings.compactMode);

    if (url == kHomeUrl) {
      progressNotifier.value = 0;
      blockedCountNotifier.value = 0;
      _zapperActive = false;
      _updateTab(
        tab.id,
        (t) => t.copyWith(
          url: kHomeUrl,
          title: 'New Tab',
          isLoading: false,
          progress: 0,
          canGoBack: false,
          canGoForward: false,
          faviconUrl: '',
          themeColorHex: '',
          isReaderMode: false,
          trackersBlocked: 0,
          blockedDomains: const [],
        ),
        persist: true,
      );
      _syncLayoutMode();
      await _bridge.closeTab(tab.id);
      await _bridge.deactivatePrimary();
      return;
    }

    final wasHome = tab.isHomePage || tab.isSleeping;
    final newOrigin = tab.displayHost != hostOf(url);
    progressNotifier.value = 10;
    blockedCountNotifier.value = 0;
    _zapperActive = false;
    _updateTab(
      tab.id,
      (t) => t.copyWith(
        url: url,
        title: Uri.tryParse(url)?.host ?? url,
        isLoading: true,
        progress: 10,
        isSleeping: false,
        isReaderMode: false,
        faviconUrl: newOrigin ? '' : t.faviconUrl,
        themeColorHex: newOrigin ? '' : t.themeColorHex,
        trackersBlocked: 0,
        blockedDomains: const [],
        lastActiveAt: DateTime.now().millisecondsSinceEpoch,
      ),
      persist: true,
    );
    _syncLayoutMode();

    if (wasHome) {
      final space = _spaceForId(tab.spaceId);
      await _bridge.switchTab(
        tabId: tab.id,
        url: url,
        isPrivate: tab.isPrivate,
        desktopMode: tab.isDesktopMode,
        contextId:
            tab.isEssential ? 'aether_essentials' : space.containerContextId,
        loadIfNew: true,
        forceLoad: true,
      );
    } else {
      await _bridge.loadUrl(tabId: tab.id, url: url);
    }
  }

  Future<void> selectSearchEngine(String engineId) async {
    await updateSettings(_settings.copyWith(searchEngineId: engineId));
    showBanner('Search engine: ${_settings.activeSearchEngine.name}');
  }

  Future<void> enterPipMode() async {
    final ok = await _bridge.enterPip();
    if (!ok) {
      showBanner('Play a video first to pop out PiP');
    }
  }

  Future<void> cycleYoutubeSpeed() async {
    const speeds = [1.0, 1.25, 1.5, 1.75, 2.0, 0.75];
    final idx = speeds.indexOf(_youtubeSpeed);
    _youtubeSpeed = speeds[(idx + 1) % speeds.length];
    await _bridge.youtubeCmd('setSpeed', value: _youtubeSpeed);
    final label = _youtubeSpeed == _youtubeSpeed.roundToDouble()
        ? '${_youtubeSpeed.toInt()}x'
        : '${_youtubeSpeed}x';
    showBanner('Playback speed $label');
    _syncActiveTabChrome();
    notifyListeners();
  }

  Future<void> toggleYoutubeLoop() async {
    _youtubeLoop = !_youtubeLoop;
    await _bridge.youtubeCmd('setLoop', value: _youtubeLoop);
    showBanner(_youtubeLoop ? 'Video loop ON' : 'Video loop OFF');
    _syncActiveTabChrome();
    notifyListeners();
  }

  /// Native GeckoSession MediaSession playback/mute control for background media bar & tab badges.
  Future<void> mediaControl(String command) async {
    if (command == 'toggleMute') {
      _isMediaMuted = !_isMediaMuted;
    } else if (command == 'pause') {
      _isMediaPlaying = false;
    } else if (command == 'play') {
      _isMediaPlaying = true;
    } else if (command == 'togglePlayPause') {
      _isMediaPlaying = !_isMediaPlaying;
    } else if (command == 'stop') {
      _isMediaPlaying = false;
      _isMediaMuted = false;
      _mediaTabId = '';
    }
    _syncMedia();
    await _bridge.mediaControl(command);
  }

  /// Export active webpage as PDF into Android Downloads using real GeckoSession.saveAsPdf().
  Future<bool> saveCurrentPageAsPdf() async {
    if (activeTab.isHomePage) {
      showBanner('Open a webpage first to save as PDF');
      return false;
    }
    showBanner('Exporting page as PDF...');
    final res = await _bridge.savePageAsPdf(
      tabId: _activeTabId,
      title: activeTab.displayTitle,
    );
    if (res['ok'] == true) {
      final filename = res['filename'] as String? ?? 'page.pdf';
      final filePath =
          (res['filePath'] as String?) ?? (res['uri'] as String?) ?? '';
      final bytes = (res['bytes'] as num?)?.toInt() ?? 0;
      _downloads.insert(
        0,
        DownloadItem(
          id: _genId('pdf'),
          filename: filename,
          url: activeTab.url,
          mimeType: 'application/pdf',
          status: 'completed',
          progress: 100,
          downloadedBytes: bytes,
          totalBytes: bytes,
          filePath: filePath,
          startedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      if (_downloads.length > _kDownloadsCap) {
        _downloads.removeRange(_kDownloadsCap, _downloads.length);
      }
      _schedulePersist(library: true);
      _bumpDownloadsVersion();
      notifyListeners();
      showBanner('Saved PDF: $filename');
      return true;
    }
    showBanner(res['error'] as String? ?? 'Could not export PDF');
    return false;
  }

  /// Opens Android Print Framework dialog for active page via real GeckoSession.printPageContent().
  Future<bool> printCurrentPage() async {
    if (activeTab.isHomePage) {
      showBanner('Open a webpage first to print');
      return false;
    }
    final ok = await _bridge.printPage(_activeTabId);
    if (!ok) {
      showBanner('Printing unavailable for this page');
    }
    return ok;
  }

  /// Shares tracking-stripped clean URL via native Android share sheet.
  Future<void> shareCurrentPage() async {
    if (activeTab.isHomePage) return;
    final cleaned = cleanUrl(activeTab.url);
    final stripped = cleaned != activeTab.url;
    await _bridge.shareText(
      title: activeTab.displayTitle,
      text: cleaned,
    );
    if (stripped) {
      showBanner('Sharing clean link (trackers stripped)');
    }
  }

  /// Instant Per-Site Zoom (70% - 170%), persisted per domain via Zen Boosts.
  int get currentSiteZoom {
    final host = hostOf(activeTab.url);
    if (host.isEmpty) return 100;
    final b = _boosts[host];
    return (b != null && b.enabled) ? b.fontScale : 100;
  }

  Future<void> adjustCurrentSiteZoom(int delta) async {
    final host = hostOf(activeTab.url);
    if (host.isEmpty) return;
    final current = boostForHost(host);
    final baseScale = current.enabled ? current.fontScale : 100;
    final nextScale = (baseScale + delta).clamp(70, 170);
    await saveBoostForHost(
      host,
      current.copyWith(enabled: true, fontScale: nextScale),
    );
    showBanner('Zoom $nextScale% for $host');
  }

  Future<void> resetCurrentSiteZoom() async {
    final host = hostOf(activeTab.url);
    if (host.isEmpty) return;
    final current = boostForHost(host);
    await saveBoostForHost(host, current.copyWith(fontScale: 100));
    showBanner('Zoom reset to 100% for $host');
  }

  Future<void> goBack() async {
    if (activeTab.canGoBack) await _bridge.goBack(_activeTabId);
  }

  Future<void> goForward() async {
    if (activeTab.canGoForward) await _bridge.goForward(_activeTabId);
  }

  Future<void> reloadOrStop() async {
    if (activeTab.isHomePage) return;
    if (activeTab.isLoading) {
      await _bridge.stop(_activeTabId);
    } else {
      await _bridge.reload(_activeTabId);
    }
  }

  /// Chrome-style Empty Cache & Hard Reload (bypasses HTTP/disk cache for current tab).
  Future<void> emptyCacheAndReload() async {
    await _bridge.clearBrowsingData(
      cache: true,
      cookies: false,
      siteData: false,
    );
    if (!activeTab.isHomePage) {
      await _bridge.reload(_activeTabId, bypassCache: true);
      showBanner('Cache emptied & hard reloaded');
    } else {
      showBanner('Emptied browser cache');
    }
  }

  /// Empties cached files/images/scripts without signing out of websites.
  Future<void> clearCacheOnly() async {
    await _bridge.clearBrowsingData(
      cache: true,
      cookies: false,
      siteData: false,
    );
    showBanner('Emptied browser cache (logins kept)');
  }

  Future<void> toggleDesktopMode() async {
    final next = !activeTab.isDesktopMode;
    _updateTab(_activeTabId, (t) => t.copyWith(isDesktopMode: next));
    await _bridge.setDesktopMode(_activeTabId, next);
    showBanner(next ? 'Desktop site enabled' : 'Mobile site enabled');
  }

  Future<void> toggleReaderMode() async {
    if (activeTab.isHomePage) return;
    await _bridge.toggleReaderMode(
      theme: _settings.readerTheme,
      fontSize: _settings.readerFontSize,
    );
  }

  Future<void> toggleElementZapper() async {
    if (activeTab.isHomePage) return;
    await _bridge.toggleZapper();
  }

  Future<void> clearZappedForHost(String host) async {
    _zappedSelectors.remove(host);
    await _bridge.updateCoreExtensionDelta('clearZappedHost', {'host': host});
    _schedulePersist(extensions: true);
    notifyListeners();
    showBanner('Restored hidden elements on $host');
  }

  // --- Built-in uBlock-Class Ad Blocker Controls (Delta IPC) ---

  Future<void> toggleAdBlockerForSite(String url) async {
    final h = hostOf(url);
    if (h.isEmpty) return;
    if (!_settings.adBlockEnabled) {
      _allowlistedHosts.remove(h);
      _allowlistedHostSet.remove(h);
      if (!activeTab.isPrivate) {
        _schedulePersist(extensions: true);
      }
      await updateSettings(_settings.copyWith(adBlockEnabled: true));
      showBanner('Shield ON for $h');
      return;
    }
    if (_allowlistedHostSet.contains(h)) {
      _allowlistedHosts.remove(h);
      _allowlistedHostSet.remove(h);
      showBanner('Shield ON for $h');
    } else {
      _allowlistedHosts.add(h);
      _allowlistedHostSet.add(h);
      showBanner('Shield paused for $h');
    }
    await _bridge.updateCoreExtensionDelta('setAllowlistedHosts', {
      'allowlistedHosts': List<String>.from(_allowlistedHosts),
    });
    if (!activeTab.isPrivate) {
      _schedulePersist(extensions: true);
    }
    _syncActiveTabChrome();
    notifyListeners();
  }

  Future<void> addCustomFilterRule(String rule) async {
    final clean = rule.trim();
    if (clean.isEmpty || _customFilterRules.contains(clean)) return;
    _customFilterRules.insert(0, clean);
    await _bridge.updateCoreExtensionDelta('setFilterRules', {
      'customFilterRules': List<String>.from(_customFilterRules),
    });
    _schedulePersist(extensions: true);
    notifyListeners();
  }

  Future<void> removeCustomFilterRule(String rule) async {
    _customFilterRules.remove(rule);
    await _bridge.updateCoreExtensionDelta('setFilterRules', {
      'customFilterRules': List<String>.from(_customFilterRules),
    });
    _schedulePersist(extensions: true);
    notifyListeners();
  }

  // --- Zen Boosts (Per-Site Customization, Delta IPC) ---

  Future<void> saveBoostForHost(String host, SiteBoost boost) async {
    if (host.isEmpty) return;
    _boosts[host] = boost;
    await _bridge.updateCoreExtensionDelta('setSiteBoost', {
      'host': host,
      'boost': boost.toJson(),
    });
    if (!activeTab.isPrivate) {
      _schedulePersist(extensions: true);
    }
    _syncActiveTabChrome();
    notifyListeners();
  }

  Future<void> toggleForceDarkForCurrentSite() async {
    final host = hostOf(activeTab.url);
    if (host.isEmpty) {
      await updateSettings(
        _settings.copyWith(forceDarkGlobal: !_settings.forceDarkGlobal),
      );
      return;
    }
    final next = !isForceDarkForUrl(activeTab.url);
    _forceDarkSites[host] = next;
    await _bridge.updateCoreExtensionDelta('setForceDarkSite', {
      'host': host,
      'enabled': next,
    });
    if (!activeTab.isPrivate) {
      _schedulePersist(extensions: true);
    }
    _syncActiveTabChrome();
    notifyListeners();
    showBanner(next ? 'Force Dark ON for $host' : 'Force Dark OFF for $host');
  }

  // --- Bookmarks, Speed Dial, History, Downloads ---

  void toggleBookmarkForActiveTab() {
    final tab = activeTab;
    if (tab.isHomePage) return;
    if (isBookmarked(tab.url)) {
      _bookmarks.removeWhere((b) => b.url == tab.url);
      _bookmarkedUrls.remove(tab.url);
      showBanner('Removed from Bookmarks');
    } else {
      _bookmarks.insert(
        0,
        BookmarkItem(
          id: _genId('bm'),
          title: tab.displayTitle.isEmpty ? tab.displayHost : tab.displayTitle,
          url: tab.url,
          folderName: activeSpace.name,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      _bookmarkedUrls.add(tab.url);
      showBanner('Bookmarked "${tab.displayTitle}"');
    }
    _schedulePersist(library: true);
    notifyListeners();
  }

  void removeBookmark(String id) {
    _bookmarks.removeWhere((b) => b.id == id);
    _rebuildBookmarkIndex();
    _schedulePersist(library: true);
    notifyListeners();
  }

  void addSpeedDial({
    required String title,
    required String url,
    required int colorValue,
  }) {
    final cleanTitle = title.trim().isEmpty ? 'Site' : title.trim();
    final glyph = cleanTitle.length >= 2
        ? cleanTitle.substring(0, 2).toUpperCase()
        : cleanTitle.toUpperCase();
    _speedDials.add(SpeedDialItem(
      id: _genId('sd'),
      title: cleanTitle,
      url: resolveInputToUrl(url),
      colorValue: colorValue,
      iconText: glyph,
    ));
    _schedulePersist(boot: true);
    notifyListeners();
  }

  void removeSpeedDial(String id) {
    _speedDials.removeWhere((s) => s.id == id);
    _schedulePersist(boot: true);
    notifyListeners();
  }

  void _recordHistory(
    String url,
    String title, {
    bool incrementCount = true,
  }) {
    if (url.isEmpty || url == kHomeUrl || url == 'about:blank') return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final idx = _history.indexWhere((h) => h.url == url);
    if (idx >= 0) {
      final existing = _history.removeAt(idx);
      _history.insert(
        0,
        existing.copyWith(
          title: title.isNotEmpty ? title : existing.title,
          visitedAt: now,
          visitCount:
              incrementCount ? existing.visitCount + 1 : existing.visitCount,
        ),
      );
    } else if (incrementCount) {
      _history.insert(
        0,
        HistoryEntry(
          id: _genId('hist'),
          title: title.isNotEmpty ? title : (Uri.tryParse(url)?.host ?? url),
          url: url,
          visitedAt: now,
        ),
      );
      if (_history.length > _kHistoryCap) {
        _history.removeRange(_kHistoryCap, _history.length);
      }
    }
    _schedulePersist(history: true);
  }

  void removeHistoryEntry(String id) {
    _history.removeWhere((h) => h.id == id);
    _schedulePersist(history: true);
    notifyListeners();
  }

  void clearHistory() {
    _history.clear();
    _schedulePersist(history: true);
    notifyListeners();
  }

  Future<void> startDownload(String url, {String? filename}) async {
    final name = filename ??
        (Uri.tryParse(url)?.pathSegments.isNotEmpty == true
            ? Uri.parse(url).pathSegments.last
            : 'download_${DateTime.now().millisecondsSinceEpoch}');
    await _bridge.startDownload(url: url, filename: name);
  }

  Future<void> openDownload(DownloadItem item) async {
    if (item.filePath.isNotEmpty) {
      await _bridge.openDownloadedFile(item.filePath, item.mimeType);
    }
  }

  void removeDownload(String id) {
    _downloads.removeWhere((d) => d.id == id);
    _schedulePersist(library: true);
    _bumpDownloadsVersion();
    notifyListeners();
  }

  void clearDownloads() {
    _downloads.clear();
    _schedulePersist(library: true);
    _bumpDownloadsVersion();
    notifyListeners();
  }

  // --- Userscripts & Custom CSS (Delta IPC) ---

  Future<void> addOrUpdateUserscript(UserscriptRule rule) async {
    final idx = _userscripts.indexWhere((u) => u.id == rule.id);
    if (idx >= 0) {
      _userscripts[idx] = rule;
    } else {
      _userscripts.insert(0, rule);
    }
    await _bridge.updateCoreExtensionDelta('setUserscripts', {
      'userscripts': _userscripts.map((u) => u.toJson()).toList(),
    });
    _schedulePersist(extensions: true);
    notifyListeners();
  }

  Future<void> toggleUserscript(String id) async {
    final idx = _userscripts.indexWhere((u) => u.id == id);
    if (idx < 0) return;
    _userscripts[idx] =
        _userscripts[idx].copyWith(enabled: !_userscripts[idx].enabled);
    await _bridge.updateCoreExtensionDelta('setUserscripts', {
      'userscripts': _userscripts.map((u) => u.toJson()).toList(),
    });
    _schedulePersist(extensions: true);
    notifyListeners();
  }

  Future<void> deleteUserscript(String id) async {
    _userscripts.removeWhere((u) => u.id == id);
    await _bridge.updateCoreExtensionDelta('setUserscripts', {
      'userscripts': _userscripts.map((u) => u.toJson()).toList(),
    });
    _schedulePersist(extensions: true);
    notifyListeners();
  }

  UserscriptRule createEmptyUserscript() => UserscriptRule(
        id: _genId('us'),
        name: '',
        matchPattern: '*://*/*',
      );

  // --- Real Firefox WebExtensions ---

  Future<void> refreshExtensions() async {
    final list = await _bridge.listExtensions();
    _extensions = list.where((e) => !e.isBuiltIn).toList();
    notifyListeners();
  }

  Future<bool> installExtensionFromUrl(String xpiUrl) async {
    showBanner('Installing Firefox extension...');
    final res = await _bridge.installExtension(xpiUrl.trim());
    final ok = res['ok'] == true;
    if (ok) {
      final name = res['name'] as String? ?? 'Extension';
      showBanner('Installed $name');
      await refreshExtensions();
    } else {
      showBanner(res['error'] as String? ?? 'Install cancelled or failed');
    }
    return ok;
  }

  Future<void> setExtensionEnabled(String id, bool enabled) async {
    await _bridge.setExtensionEnabled(id, enabled);
    await refreshExtensions();
  }

  Future<void> setExtensionPrivateAllowed(String id, bool allowed) async {
    await _bridge.setExtensionPrivateAllowed(id, allowed);
    await refreshExtensions();
  }

  Future<void> uninstallExtension(String id) async {
    await _bridge.uninstallExtension(id);
    await refreshExtensions();
    showBanner('Extension uninstalled');
  }

  Future<void> triggerExtensionAction(String id) async {
    await _bridge.triggerExtensionAction(id);
  }

  Future<void> respondExtensionInstall(bool allow) async {
    final p = _pendingExtensionInstall;
    if (p == null) return;
    _pendingExtensionInstall = null;
    _bumpAlertsVersion();
    await _bridge.respondInstallPrompt(p.requestId, allow);
  }

  Future<void> respondJsPrompt({
    required bool confirmed,
    String? textValue,
    int? choiceIndex,
  }) async {
    if (_jsPromptQueue.isEmpty) return;
    final p = _jsPromptQueue.removeAt(0);
    _bumpAlertsVersion();
    await _bridge.respondJsPrompt(
      promptId: p.promptId,
      confirmed: confirmed,
      textValue: textValue,
      choiceIndex: choiceIndex,
    );
  }

  void clearContextMenu() {
    if (_pendingContextMenu == null) return;
    _pendingContextMenu = null;
    _bumpAlertsVersion();
  }

  // --- Settings & Privacy ---

  Future<void> updateSettings(BrowserSettings next) async {
    final prev = _settings;
    final sanitized = next.spaceLockPin.isNotEmpty &&
            !SpacePinHasher.isHashed(next.spaceLockPin)
        ? next.copyWith(spaceLockPin: SpacePinHasher.hashPin(next.spaceLockPin))
        : next;
    final themeChanged = sanitized.themeMode != prev.themeMode ||
        sanitized.accentColorValue != prev.accentColorValue;
    final privacyChanged = sanitized.etpLevel != prev.etpLevel ||
        sanitized.httpsOnly != prev.httpsOnly ||
        sanitized.themeMode != prev.themeMode;
    final coreExtChanged = sanitized.adBlockEnabled != prev.adBlockEnabled ||
        sanitized.forceDarkGlobal != prev.forceDarkGlobal ||
        sanitized.cosmeticAdBlock != prev.cosmeticAdBlock ||
        sanitized.youtubeAppMode != prev.youtubeAppMode ||
        sanitized.youtubeBackgroundPlay != prev.youtubeBackgroundPlay;
    final mediaChanged =
        sanitized.youtubeBackgroundPlay != prev.youtubeBackgroundPlay ||
            sanitized.youtubeAutoPip != prev.youtubeAutoPip;
    final dohChanged = sanitized.dohProvider != prev.dohProvider;
    final prevAutoHide = prev.autoHideBottomBar || prev.compactMode;
    final nextAutoHide = sanitized.autoHideBottomBar || sanitized.compactMode;
    final autoHideChanged = prevAutoHide != nextAutoHide;

    _settings = sanitized;
    if (themeChanged) {
      themeNotifier.value = (
        themeMode: sanitized.themeMode,
        accent: sanitized.accentColorValue,
      );
    }
    if (!nextAutoHide && _bottomBarHidden) {
      _bottomBarHidden = false;
      _syncBottomBarHidden();
    }
    _schedulePersist(boot: true);
    _syncActiveTabChrome();
    _syncLayoutMode();
    notifyListeners();

    final tasks = <Future<void>>[];
    if (privacyChanged) tasks.add(_syncPrivacyToEngine());
    if (dohChanged) tasks.add(_bridge.setDohConfig(next.dohProvider));
    if (themeChanged) tasks.add(_syncViewportBackgroundColor());
    if (coreExtChanged) tasks.add(_syncCoreExtensionConfig());
    if (mediaChanged) {
      tasks.add(_bridge.setMediaOptions(
        backgroundPlay: next.youtubeBackgroundPlay,
        autoPip: next.youtubeAutoPip,
      ));
    }
    if (autoHideChanged) {
      tasks.add(_bridge.setAutoHideChromeEnabled(nextAutoHide));
    }
    if (tasks.isNotEmpty) {
      await Future.wait(tasks);
    }
    _enforceMaxWarmTabs();
  }

  int _resolveViewportBackgroundColor() {
    final platformBrightness = PlatformDispatcher.instance.platformBrightness;
    return switch (_settings.themeMode) {
      'light' => 0xFFF4F6FB,
      'oled' => 0xFF000000,
      'dark' => 0xFF0B0D13,
      _ => platformBrightness == Brightness.dark ? 0xFF0B0D13 : 0xFFF4F6FB,
    };
  }

  Future<void> _syncViewportBackgroundColor() async {
    await _bridge.setViewportBackgroundColor(_resolveViewportBackgroundColor());
  }

  Future<void> _syncPrivacyToEngine() async {
    await _bridge.updatePrivacySettings(
      etpLevel: _settings.etpLevel,
      httpsOnly: _settings.httpsOnly,
      colorScheme: _settings.themeMode,
    );
  }

  Future<void> _syncCoreExtensionConfig() async {
    await _bridge.syncCoreExtensionConfig(
      adBlockEnabled: _settings.adBlockEnabled,
      cosmeticAdBlock: _settings.cosmeticAdBlock,
      allowlistedHosts: _allowlistedHosts,
      customFilterRules: _customFilterRules,
      forceDarkGlobal: _settings.forceDarkGlobal,
      forceDarkSites: _forceDarkSites,
      zappedSelectors: _zappedSelectors,
      boosts: _boosts,
      userscripts: _userscripts,
      youtubeAppMode: _settings.youtubeAppMode,
      youtubeBackgroundPlay: _settings.youtubeBackgroundPlay,
    );
  }

  Future<void> clearAllBrowsingData({
    bool cache = true,
    bool cookies = true,
    bool history = true,
  }) async {
    await _bridge.clearBrowsingData(
      cache: cache,
      cookies: cookies,
      siteData: cookies,
    );
    if (history) {
      _history.clear();
      _schedulePersist(history: true);
    }
    showBanner('Cleared browsing data');
    notifyListeners();
  }

  @override
  void dispose() {
    if (_observingLifecycle) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observingLifecycle = false;
    }
    if (_dirtyBoot || _dirtyHistory || _dirtyLibrary || _dirtyExtensions) {
      _persistTimer?.cancel();
      _statsPersistTimer?.cancel();
      _saveDirtySlices();
    }
    _disposed = true;
    _eventSub?.cancel();
    _persistTimer?.cancel();
    _statsPersistTimer?.cancel();
    _sleepTimer?.cancel();
    _bannerTimer?.cancel();
    _spaceRelockTimer?.cancel();
    _findDebounceTimer?.cancel();
    themeNotifier.dispose();
    progressNotifier.dispose();
    blockedCountNotifier.dispose();
    bannerNotifier.dispose();
    activeTabChromeNotifier.dispose();
    layoutModeNotifier.dispose();
    splitRatioNotifier.dispose();
    bottomBarHiddenNotifier.dispose();
    glanceNotifier.dispose();
    mediaNotifier.dispose();
    downloadsVersionNotifier.dispose();
    tabsVersionNotifier.dispose();
    activeSpaceTabCountNotifier.dispose();
    alertsVersionNotifier.dispose();
    super.dispose();
  }
}
