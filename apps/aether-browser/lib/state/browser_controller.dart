import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/browser_models.dart';
import '../services/gecko_bridge.dart';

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

class BrowserController extends ChangeNotifier {
  BrowserController({GeckoBridge? bridge})
      : _bridge = bridge ?? GeckoBridge.instance;

  final GeckoBridge _bridge;
  final Random _rng = Random();

  static const _kStorageKey = 'aether_zen_state_v2';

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

  String _activeSpaceId = '';
  String _activeTabId = '';
  int _totalTrackersBlocked = 0;
  bool _bottomBarHidden = false;
  bool _findBarOpen = false;
  bool _isFullScreen = false;
  int _overlayHideCount = 0;
  bool _zapperActive = false;

  // Isolated ValueNotifiers prevent high-frequency progress/theme/ad-block/toast rebuilds across the whole widget tree
  final ValueNotifier<({String themeMode, int accent})> themeNotifier =
      ValueNotifier((themeMode: 'dark', accent: 0xFF8C9EFF));
  final ValueNotifier<int> progressNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> blockedCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<String?> bannerNotifier = ValueNotifier<String?>(null);

  // PiP & YouTube Pro / Global Media playback state
  bool _isInPipMode = false;
  bool _isMediaPlaying = false;
  bool _isMediaMuted = false;
  String _mediaTitle = '';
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

  // Zen Locked Spaces session unlock state (auto-relocks after 5m inactivity)
  final Set<String> _unlockedSpaceIds = {};
  Timer? _spaceRelockTimer;

  PendingExtensionInstall? _pendingExtensionInstall;
  PendingJsPrompt? _pendingJsPrompt;
  PageContextMenuEvent? _pendingContextMenu;

  StreamSubscription<Map<String, dynamic>>? _eventSub;
  Timer? _persistTimer;
  Timer? _sleepTimer;
  Timer? _bannerTimer;
  bool _disposed = false;

  // --- Getters ---
  bool get isInPipMode => _isInPipMode;
  bool get isMediaPlaying => _isMediaPlaying;
  bool get isMediaMuted => _isMediaMuted;
  String get mediaTitle => _mediaTitle;
  String get mediaTabId => _mediaTabId;
  bool get isMediaPlayingInBackground =>
      _isMediaPlaying &&
      _mediaTabId.isNotEmpty &&
      _mediaTabId != _activeTabId &&
      _findTab(_mediaTabId) != null;
  double get youtubeSpeed => _youtubeSpeed;
  bool get youtubeLoop => _youtubeLoop;
  List<BrowserSpace> get spaces => List.unmodifiable(_spaces);
  List<TabFolder> get folders => List.unmodifiable(_folders);
  List<BrowserTab> get allTabs => List.unmodifiable(_tabs);
  List<BrowserTab> get closedTabs => List.unmodifiable(_closedTabs);
  List<SpeedDialItem> get speedDials => List.unmodifiable(_speedDials);
  List<BookmarkItem> get bookmarks => List.unmodifiable(_bookmarks);
  List<HistoryEntry> get history => List.unmodifiable(_history);
  List<DownloadItem> get downloads => List.unmodifiable(_downloads);
  List<UserscriptRule> get userscripts => List.unmodifiable(_userscripts);
  List<InstalledExtension> get extensions => List.unmodifiable(_extensions);
  List<String> get allowlistedHosts => List.unmodifiable(_allowlistedHosts);
  List<String> get customFilterRules => List.unmodifiable(_customFilterRules);
  Map<String, bool> get forceDarkSites => Map.unmodifiable(_forceDarkSites);
  Map<String, List<String>> get zappedSelectors =>
      Map.unmodifiable(_zappedSelectors);
  Map<String, SiteBoost> get boosts => Map.unmodifiable(_boosts);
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
  bool get isSplitViewActive => _splitTabId != null && _findTab(_splitTabId!) != null;
  bool get splitSideBySide => _splitSideBySide;
  double get splitRatio => _splitRatio;
  BrowserTab? get splitTab => _splitTabId == null ? null : _findTab(_splitTabId!);

  String? get glanceUrl => _glanceUrl;
  bool get isGlanceOpen => _glanceUrl != null && _glanceUrl!.isNotEmpty;
  String get glanceTitle => _glanceTitle;
  bool get glanceLoading => _glanceLoading;

  PendingExtensionInstall? get pendingExtensionInstall =>
      _pendingExtensionInstall;
  PendingJsPrompt? get pendingJsPrompt => _pendingJsPrompt;
  PageContextMenuEvent? get pendingContextMenu => _pendingContextMenu;

  BrowserSpace get activeSpace => _spaces.firstWhere(
        (s) => s.id == _activeSpaceId,
        orElse: () => _spaces.first,
      );

  BrowserTab get activeTab => _tabs.firstWhere(
        (t) => t.id == _activeTabId,
        orElse: () => _tabs.first,
      );

  /// Zen Essentials: global super-pinned tiles shared across all normal spaces.
  List<BrowserTab> get essentialTabs {
    final list = _tabs.where((t) => t.isEssential && !t.isPrivate).toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  List<BrowserTab> tabsInSpace(String spaceId) {
    final list = _tabs
        .where((t) => t.spaceId == spaceId && !t.isEssential)
        .toList();
    list.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return a.sortOrder.compareTo(b.sortOrder);
    });
    return list;
  }

  List<BrowserTab> get activeSpaceTabs => tabsInSpace(_activeSpaceId);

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

  int get warmTabCount =>
      _tabs.where((t) => !t.isSleeping && !t.isHomePage).length;

  int get sleepingTabCount => _tabs.where((t) => t.isSleeping).length;

  bool isBookmarked(String url) =>
      !url.startsWith('aether://') && _bookmarks.any((b) => b.url == url);

  String hostOf(String url) {
    final h = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return h.startsWith('www.') ? h.substring(4) : h;
  }

  bool isSiteAllowlisted(String url) {
    final h = hostOf(url);
    return h.isNotEmpty && _allowlistedHosts.contains(h);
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

  // --- Initialization ---

  Future<void> init() async {
    if (_initialized || _disposed) return;
    await _loadFromStorage();
    if (_disposed) return;
    _ensureDefaults();

    // Reconcile any downloads left in "downloading" state from a prior process kill
    for (int i = 0; i < _downloads.length; i++) {
      if (_downloads[i].status == 'downloading') {
        _downloads[i] = _downloads[i].copyWith(status: 'failed');
      }
    }

    // Wake restored active tab immediately so it doesn't display a stale sleeping icon
    final activeIdx = _tabs.indexWhere((t) => t.id == _activeTabId);
    if (activeIdx != -1 &&
        !_tabs[activeIdx].isHomePage &&
        _tabs[activeIdx].isSleeping) {
      _tabs[activeIdx] = _tabs[activeIdx].copyWith(isSleeping: false);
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
    notifyListeners();

    await _syncPrivacyToEngine();
    await _bridge.setDohConfig(_settings.dohProvider);
    await _syncViewportBackgroundColor();
    await _syncCoreExtensionConfig();
    await _bridge.setMediaOptions(
      backgroundPlay: _settings.youtubeBackgroundPlay,
      autoPip: _settings.youtubeAutoPip,
    );
    await refreshExtensions();
    if (_disposed) return;

    final intentUrl = await _bridge.getInitialIntentUrl();
    if (_disposed) return;
    if (intentUrl != null && intentUrl.isNotEmpty) {
      await openUrlWithSpaceRouting(intentUrl, activate: true);
    } else if (!activeTab.isHomePage && !isSpaceCurrentlyLocked(activeSpace)) {
      await _attachTabToEngine(activeTab);
    }
  }

  void _ensureDefaults() {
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

    if (!_spaces.any((s) => s.id == _activeSpaceId)) {
      _activeSpaceId = _spaces.first.id;
    }

    if (_tabs.isEmpty || !tabsInSpace(_activeSpaceId).any((_) => true)) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final homeTab = BrowserTab(
        id: _genId('tab'),
        spaceId: _activeSpaceId,
        isPrivate: activeSpace.isPrivate,
        lastActiveAt: now,
      );
      _tabs.add(homeTab);
      _activeTabId = homeTab.id;
    }

    if (!_tabs.any((t) => t.id == _activeTabId)) {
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

  // --- Persistence ---

  Future<void> _loadFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kStorageKey);
      if (raw == null || raw.isEmpty) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;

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
      if (data['bookmarks'] is List) {
        _bookmarks = (data['bookmarks'] as List)
            .whereType<Map<String, dynamic>>()
            .map(BookmarkItem.fromJson)
            .toList();
      }
      if (data['history'] is List) {
        _history = (data['history'] as List)
            .whereType<Map<String, dynamic>>()
            .map(HistoryEntry.fromJson)
            .toList();
      }
      if (data['downloads'] is List) {
        _downloads = (data['downloads'] as List)
            .whereType<Map<String, dynamic>>()
            .map(DownloadItem.fromJson)
            .toList();
      }
      if (data['userscripts'] is List) {
        _userscripts = (data['userscripts'] as List)
            .whereType<Map<String, dynamic>>()
            .map(UserscriptRule.fromJson)
            .toList();
      }
      if (data['allowlistedHosts'] is List) {
        _allowlistedHosts = (data['allowlistedHosts'] as List)
            .map((e) => e.toString())
            .toList();
      }
      if (data['customFilterRules'] is List) {
        _customFilterRules = (data['customFilterRules'] as List)
            .map((e) => e.toString())
            .toList();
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
      if (data['settings'] is Map<String, dynamic>) {
        _settings =
            BrowserSettings.fromJson(data['settings'] as Map<String, dynamic>);
      }
      _activeSpaceId = (data['activeSpaceId'] as String?) ?? '';
      _activeTabId = (data['activeTabId'] as String?) ?? '';
      _totalTrackersBlocked = (data['totalTrackersBlocked'] as int?) ?? 0;
    } catch (e) {
      debugPrint('[BrowserController] load error: $e');
    }
  }

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 450), _saveToStorage);
  }

  Future<void> _saveToStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = {
        'spaces': _spaces.map((s) => s.toJson()).toList(),
        'folders': _folders.map((f) => f.toJson()).toList(),
        'tabs': _tabs.where((t) => !t.isPrivate).map((t) => t.toJson()).toList(),
        'speedDials': _speedDials.map((s) => s.toJson()).toList(),
        'bookmarks': _bookmarks.map((b) => b.toJson()).toList(),
        'history': _history.take(300).map((h) => h.toJson()).toList(),
        'downloads': _downloads.take(100).map((d) => d.toJson()).toList(),
        'userscripts': _userscripts.map((u) => u.toJson()).toList(),
        'allowlistedHosts': _allowlistedHosts,
        'customFilterRules': _customFilterRules,
        'forceDarkSites': _forceDarkSites,
        'zappedSelectors': _zappedSelectors,
        'boosts': _boosts.map((k, v) => MapEntry(k, v.toJson())),
        'settings': _settings.toJson(),
        'activeSpaceId': activeSpace.isPrivate
            ? _spaces
                .firstWhere((s) => !s.isPrivate, orElse: () => _spaces.first)
                .id
            : _activeSpaceId,
        'activeTabId': activeTab.isPrivate ? '' : _activeTabId,
        'totalTrackersBlocked': _totalTrackersBlocked,
      };
      await prefs.setString(_kStorageKey, jsonEncode(payload));
    } catch (e) {
      debugPrint('[BrowserController] save error: $e');
    }
  }

  // --- Native Engine Events ---

  void _handleNativeEvent(Map<String, dynamic> event) {
    if (_disposed) return;
    final type = event['type'] as String? ?? '';
    final tabId = event['tabId'] as String? ?? '';

    if (tabId == '__glance__') {
      if (type == 'locationChange') {
        _glanceUrl = event['url'] as String? ?? _glanceUrl;
        notifyListeners();
      } else if (type == 'titleChange') {
        _glanceTitle = event['title'] as String? ?? _glanceTitle;
        notifyListeners();
      } else if (type == 'pageStart') {
        _glanceLoading = true;
        notifyListeners();
      } else if (type == 'pageStop') {
        _glanceLoading = false;
        notifyListeners();
      }
      return;
    }

    switch (type) {
      case 'locationChange':
        final url = event['url'] as String? ?? '';
        if (url.isEmpty || url == 'about:blank') return;
        bool resetBlocked = false;
        _updateTab(tabId, (t) {
          final isNewOrigin = t.displayHost != hostOf(url);
          if (isNewOrigin && tabId == _activeTabId) resetBlocked = true;
          return t.copyWith(
            url: url,
            isSleeping: false,
            isReaderMode: false,
            trackersBlocked: isNewOrigin ? 0 : t.trackersBlocked,
            blockedDomains: isNewOrigin ? const [] : t.blockedDomains,
            lastActiveAt: DateTime.now().millisecondsSinceEpoch,
          );
        });
        if (resetBlocked) blockedCountNotifier.value = 0;
        final tab = _findTab(tabId);
        if (tab != null && !tab.isPrivate) {
          _recordHistory(url, tab.title, incrementCount: true);
        }
        break;

      case 'titleChange':
        final title = (event['title'] as String? ?? '').trim();
        if (title.isEmpty) return;
        _updateTab(tabId, (t) => t.copyWith(title: title));
        final tab = _findTab(tabId);
        if (tab != null && !tab.isPrivate && !tab.isHomePage) {
          _recordHistory(tab.url, title, incrementCount: false);
        }
        break;

      case 'progressChange':
        final progress = (event['progress'] as num?)?.toInt() ?? 0;
        if (tabId == _activeTabId) {
          progressNotifier.value = progress;
        }
        break;

      case 'pageStart':
        if (tabId == _activeTabId) progressNotifier.value = 12;
        _updateTab(tabId, (t) => t.copyWith(isLoading: true, progress: 12));
        break;

      case 'pageStop':
        if (tabId == _activeTabId) progressNotifier.value = 100;
        _updateTab(tabId, (t) => t.copyWith(isLoading: false, progress: 100));
        break;

      case 'pipChanged':
        _isInPipMode = event['active'] as bool? ?? false;
        notifyListeners();
        break;

      case 'mediaState':
        _isMediaPlaying = event['playing'] as bool? ?? false;
        final nextTitle = event['title'] as String? ?? '';
        if (nextTitle.isNotEmpty) _mediaTitle = nextTitle;
        if (event.containsKey('muted')) {
          _isMediaMuted = event['muted'] as bool? ?? false;
        }
        final incomingTabId = event['tabId'] as String? ?? '';
        if (incomingTabId.isNotEmpty) {
          _mediaTabId = incomingTabId;
        } else if (!_isMediaPlaying) {
          _mediaTabId = '';
        }
        notifyListeners();
        break;

      case 'navigationState':
        _updateTab(
          tabId,
          (t) => t.copyWith(
            canGoBack: (event['canGoBack'] as bool?) ?? t.canGoBack,
            canGoForward: (event['canGoForward'] as bool?) ?? t.canGoForward,
          ),
        );
        break;

      case 'securityChange':
        _updateTab(
          tabId,
          (t) => t.copyWith(isSecure: event['isSecure'] as bool? ?? false),
        );
        break;

      case 'contentBlocked':
        final blockedUri = event['uri'] as String? ?? '';
        final host = Uri.tryParse(blockedUri)?.host ?? blockedUri;
        _totalTrackersBlocked += 1;
        final targetId = tabId.isNotEmpty ? tabId : _activeTabId;
        final idx = _tabs.indexWhere((t) => t.id == targetId);
        if (idx >= 0) {
          final current = _tabs[idx];
          final domains = List<String>.from(current.blockedDomains);
          if (host.isNotEmpty && !domains.contains(host) && domains.length < 50) {
            domains.add(host);
          }
          final nextCount = current.trackersBlocked + 1;
          _tabs[idx] = current.copyWith(
            trackersBlocked: nextCount,
            blockedDomains: domains,
          );
          if (targetId == _activeTabId) {
            blockedCountNotifier.value = nextCount;
          }
          _schedulePersist();
        }
        break;

      case 'elementZapped':
        final host = (event['host'] as String? ?? '').toLowerCase();
        final selector = event['selector'] as String? ?? '';
        if (host.isNotEmpty && selector.isNotEmpty) {
          final list = List<String>.from(_zappedSelectors[host] ?? const []);
          if (!list.contains(selector)) {
            list.add(selector);
            _zappedSelectors[host] = list;
            _schedulePersist();
            showBanner('Zapped element on $host');
          }
        }
        break;

      case 'zapperState':
        _zapperActive = event['active'] as bool? ?? false;
        notifyListeners();
        break;

      case 'pageMeta':
        final url = event['url'] as String? ?? '';
        final faviconUrl = event['faviconUrl'] as String? ?? '';
        final themeColor = event['themeColor'] as String? ?? '';
        final exactMatches = _tabs.where((t) => t.url == url).toList();
        final target = exactMatches.isNotEmpty
            ? exactMatches.first
            : _findTab(_activeTabId);
        if (target != null && !target.isHomePage) {
          _updateTab(
            target.id,
            (t) => t.copyWith(
              faviconUrl: faviconUrl.isNotEmpty ? faviconUrl : t.faviconUrl,
              themeColorHex: themeColor,
            ),
          );
        }
        break;

      case 'readerState':
        _updateTab(
          _activeTabId,
          (t) => t.copyWith(isReaderMode: event['active'] as bool? ?? false),
        );
        break;

      case 'newTabRequest':
        final url = event['url'] as String? ?? '';
        final openerId = event['openerTabId'] as String?;
        if (url.isNotEmpty) {
          openUrlInNewTab(url, activate: true, openerTabId: openerId);
        }
        break;

      case 'scrollChanged':
        if (!_settings.autoHideBottomBar && !_settings.compactMode) return;
        final dy = (event['dy'] as num?)?.toInt() ?? 0;
        if (dy > 28 && !_bottomBarHidden) {
          _bottomBarHidden = true;
          notifyListeners();
        } else if (dy < -18 && _bottomBarHidden && !_settings.compactMode) {
          _bottomBarHidden = false;
          notifyListeners();
        }
        break;

      case 'fullScreen':
        _isFullScreen = event['fullScreen'] as bool? ?? false;
        notifyListeners();
        break;

      case 'contextMenu':
        _pendingContextMenu = PageContextMenuEvent(
          tabId: tabId,
          linkUrl: event['linkUrl'] as String? ?? '',
          title: event['title'] as String? ?? '',
          imageUrl: event['imageUrl'] as String? ?? '',
        );
        notifyListeners();
        break;

      case 'downloadStarted':
        final id = event['id'] as String? ?? _genId('dl');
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
        showBanner('Downloading ${item.filename}');
        _schedulePersist();
        notifyListeners();
        break;

      case 'downloadUpdated':
        final id = event['id'] as String? ?? '';
        final idx = _downloads.indexWhere((d) => d.id == id);
        if (idx >= 0) {
          _downloads[idx] = _downloads[idx].copyWith(
            status: event['status'] as String?,
            progress: (event['progress'] as num?)?.toInt(),
            downloadedBytes: (event['downloadedBytes'] as num?)?.toInt(),
            totalBytes: (event['totalBytes'] as num?)?.toInt(),
            filePath: event['filePath'] as String?,
          );
          if (_downloads[idx].status == 'completed') {
            showBanner('Downloaded ${_downloads[idx].filename}');
          }
          _schedulePersist();
          notifyListeners();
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
        notifyListeners();
        break;

      case 'extensionsChanged':
        refreshExtensions();
        break;

      case 'jsPrompt':
        _pendingJsPrompt = PendingJsPrompt(
          promptId: event['promptId'] as String? ?? '',
          type: event['promptType'] as String? ?? 'alert',
          title: event['title'] as String? ?? '',
          message: event['message'] as String? ?? '',
          defaultValue: event['defaultValue'] as String? ?? '',
          choices: (event['choices'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const [],
        );
        notifyListeners();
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

  BrowserTab? _findTab(String tabId) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    return idx >= 0 ? _tabs[idx] : null;
  }

  BrowserSpace _spaceForId(String spaceId) => _spaces.firstWhere(
        (s) => s.id == spaceId,
        orElse: () => _spaces.first,
      );

  void _updateTab(String tabId, BrowserTab Function(BrowserTab) transform) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx < 0) return;
    _tabs[idx] = transform(_tabs[idx]);
    _schedulePersist();
    notifyListeners();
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
    notifyListeners();
  }

  void setBottomBarHidden(bool hidden) {
    if (_bottomBarHidden == hidden) return;
    _bottomBarHidden = hidden;
    notifyListeners();
  }

  Future<void> toggleCompactMode() async {
    final next = !_settings.compactMode;
    await updateSettings(_settings.copyWith(compactMode: next));
    _bottomBarHidden = next;
    showBanner(next ? 'Compact Mode enabled' : 'Compact Mode off');
    notifyListeners();
  }

  void toggleFindBar([bool? value]) {
    _findBarOpen = value ?? !_findBarOpen;
    if (!_findBarOpen) {
      _bridge.clearFind(_activeTabId);
    }
    notifyListeners();
  }

  Future<void> findInPage(String query, {bool backwards = false}) async {
    if (query.trim().isEmpty) {
      await _bridge.clearFind(_activeTabId);
      return;
    }
    await _bridge.findInPage(_activeTabId, query, backwards: backwards);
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
      if (pattern.isEmpty) continue;
      try {
        if (RegExp(pattern, caseSensitive: false).hasMatch(url)) {
          return space;
        }
      } catch (_) {}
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
    if (pin == _settings.spaceLockPin) {
      for (final s in _spaces) {
        if (s.isLocked) _unlockedSpaceIds.add(s.id);
      }
      _scheduleSpaceRelock();
      // Attach active tab now that space is unlocked
      if (!activeTab.isHomePage) {
        _attachTabToEngine(activeTab);
      }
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
        notifyListeners();
      }
    });
  }

  Future<void> switchSpace(String spaceId) async {
    if (!_spaces.any((s) => s.id == spaceId)) return;
    _activeSpaceId = spaceId;
    _bottomBarHidden = _settings.compactMode;
    final space = _spaceForId(spaceId);
    final spaceTabs = tabsInSpace(spaceId);
    if (isSpaceCurrentlyLocked(space)) {
      if (spaceTabs.isNotEmpty) {
        _activeTabId = spaceTabs.first.id;
      }
      await _bridge.deactivatePrimary();
      _schedulePersist();
      notifyListeners();
      return;
    }
    if (spaceTabs.isEmpty) {
      await createTab(spaceId: spaceId, activate: true);
    } else {
      final latest = spaceTabs.reduce(
        (a, b) => a.lastActiveAt >= b.lastActiveAt ? a : b,
      );
      await activateTab(latest.id);
    }
    _schedulePersist();
    notifyListeners();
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
    if (isLocked) {
      _unlockedSpaceIds.add(space.id);
      _scheduleSpaceRelock();
    }
    _schedulePersist();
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
    _spaces[idx] = _spaces[idx].copyWith(
      name: name,
      iconKey: iconKey,
      colorValue: colorValue,
      secondaryColorValue: secondaryColorValue,
      useContainerIsolation: useContainerIsolation,
      isLocked: isLocked,
      routingPattern: routingPattern,
    );
    _schedulePersist();
    notifyListeners();
  }

  Future<void> deleteSpace(String spaceId) async {
    if (_spaces.length <= 1) return;
    final toClose =
        _tabs.where((t) => t.spaceId == spaceId && !t.isEssential).toList();
    if (_splitTabId != null && toClose.any((t) => t.id == _splitTabId)) {
      await closeSplitView();
    }
    for (final t in toClose) {
      await _bridge.closeTab(t.id);
    }
    _tabs.removeWhere((t) => t.spaceId == spaceId && !t.isEssential);
    _folders.removeWhere((f) => f.spaceId == spaceId);
    _spaces.removeWhere((s) => s.id == spaceId);
    _unlockedSpaceIds.remove(spaceId);

    // Reassign any Essential tabs that originated in the deleted space
    final fallbackSpaceId = _spaces.first.id;
    for (int i = 0; i < _tabs.length; i++) {
      if (_tabs[i].spaceId == spaceId && _tabs[i].isEssential) {
        _tabs[i] = _tabs[i].copyWith(spaceId: fallbackSpaceId);
      }
    }

    if (_activeSpaceId == spaceId) {
      await switchSpace(fallbackSpaceId);
    }
    _schedulePersist();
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
    _schedulePersist();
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
    _schedulePersist();
    notifyListeners();
  }

  void toggleFolderCollapsed(String folderId) {
    final idx = _folders.indexWhere((f) => f.id == folderId);
    if (idx < 0) return;
    _folders[idx] =
        _folders[idx].copyWith(isCollapsed: !_folders[idx].isCollapsed);
    _schedulePersist();
    notifyListeners();
  }

  Future<void> deleteFolder(String folderId, {bool closeTabs = false}) async {
    final toRemove = _collectFolderSubtree(folderId);
    if (closeTabs) {
      final tabIds = _tabs
          .where((t) => t.folderId != null && toRemove.contains(t.folderId))
          .map((t) => t.id)
          .toList();
      for (final id in tabIds) {
        await closeTab(id);
      }
    } else {
      final parentId = _folders
          .firstWhere((f) => f.id == folderId,
              orElse: () => const TabFolder(
                  id: '', spaceId: '', name: '', colorValue: 0))
          .parentFolderId;
      for (int i = 0; i < _tabs.length; i++) {
        if (_tabs[i].folderId != null && toRemove.contains(_tabs[i].folderId)) {
          _tabs[i] = parentId == null
              ? _tabs[i].copyWith(clearFolder: true)
              : _tabs[i].copyWith(folderId: parentId);
        }
      }
    }
    _folders.removeWhere((f) => toRemove.contains(f.id));
    _schedulePersist();
    notifyListeners();
  }

  Future<void> sleepFolderTabs(String folderId) async {
    final ids = _collectFolderSubtree(folderId);
    int count = 0;
    for (final t in _tabs) {
      if (t.folderId != null &&
          ids.contains(t.folderId) &&
          t.id != _activeTabId &&
          t.id != _splitTabId &&
          !t.isPinned &&
          !t.isEssential &&
          !t.isSleeping &&
          !t.isHomePage) {
        await sleepTab(t.id);
        count++;
      }
    }
    if (count > 0) showBanner('Unloaded $count folder tabs');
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
      lastActiveAt: now,
      sortOrder: _nextSortOrderForSpace(targetSpaceId),
    );
    _tabs.add(tab);
    if (activate) {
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
    }
    _enforceMaxWarmTabs();
    _schedulePersist();
    notifyListeners();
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
    final tab = _findTab(tabId);
    if (tab == null) return;

    if (!tab.isEssential) {
      _activeSpaceId = tab.spaceId;
    }
    _activeTabId = tab.id;
    _bottomBarHidden = _settings.compactMode;
    _findBarOpen = false;
    _zapperActive = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    _updateTab(
      tab.id,
      (t) => t.copyWith(lastActiveAt: now, isSleeping: false),
    );

    final updated = activeTab;
    progressNotifier.value =
        updated.isHomePage ? 0 : (updated.isLoading ? updated.progress : 100);
    blockedCountNotifier.value = updated.trackersBlocked;
    if (updated.isHomePage) {
      await _bridge.deactivatePrimary();
    } else if (!isSpaceCurrentlyLocked(activeSpace)) {
      await _attachTabToEngine(updated);
    }
    _enforceMaxWarmTabs();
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

  /// Zen "Sweep": closes all unpinned, non-essential, non-active tabs in active space.
  Future<int> sweepUnpinnedTabs() async {
    final targets = activeSpaceTabs
        .where((t) =>
            !t.isPinned &&
            !t.isEssential &&
            t.id != _activeTabId &&
            t.id != _splitTabId)
        .map((t) => t.id)
        .toList();
    for (final id in targets) {
      await closeTab(id);
    }
    if (targets.isNotEmpty) {
      showBanner('Swept ${targets.length} unpinned tabs');
    } else {
      showBanner('Workspace is already tidy');
    }
    return targets.length;
  }

  Future<void> closeTab(String tabId) async {
    final tab = _findTab(tabId);
    if (tab == null) return;

    // Remove synchronously FIRST so rapid double-taps can never close the same tab twice.
    _tabs.removeWhere((t) => t.id == tabId);
    for (int i = 0; i < _tabs.length; i++) {
      if (_tabs[i].parentTabId == tabId) {
        _tabs[i] = _tabs[i].copyWith(clearParentTab: true);
      }
    }
    if (!tab.isPrivate && !tab.isHomePage) {
      _closedTabs.insert(0, tab);
      if (_closedTabs.length > 30) _closedTabs.removeLast();
    }

    if (_splitTabId == tabId) {
      await closeSplitView();
    }
    if (_mediaTabId == tabId) {
      _isMediaPlaying = false;
      _isMediaMuted = false;
      _mediaTabId = '';
    }

    await _bridge.closeTab(tabId);

    final fallbackSpaceId = tab.isEssential ? _activeSpaceId : tab.spaceId;
    if (_activeTabId == tabId) {
      progressNotifier.value = 0;
      blockedCountNotifier.value = 0;
      _zapperActive = false;
      final remaining = tabsInSpace(fallbackSpaceId);
      if (remaining.isEmpty) {
        await createTab(spaceId: fallbackSpaceId, activate: true);
      } else {
        final next = remaining.reduce(
          (a, b) => a.lastActiveAt >= b.lastActiveAt ? a : b,
        );
        await activateTab(next.id);
      }
    }
    _schedulePersist();
    notifyListeners();
  }

  Future<void> reopenClosedTab(BrowserTab tab) async {
    _closedTabs.removeWhere((t) => t.id == tab.id);
    notifyListeners();
    final spaceExists = _spaces.any((s) => s.id == tab.spaceId);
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
    if (!_spaces.any((s) => s.id == targetSpaceId)) return;
    final tab = _findTab(tabId);
    if (tab == null) return;
    if (tab.spaceId == targetSpaceId && !tab.isEssential) return;
    final targetSpace = _spaceForId(targetSpaceId);

    if (_splitTabId == tabId) {
      await closeSplitView();
    }

    // Close session so Gecko re-opens it inside the target Space's Container!
    await _bridge.closeTab(tabId);

    _updateTab(
      tabId,
      (t) => t.copyWith(
        spaceId: targetSpaceId,
        clearFolder: true,
        isEssential: false,
        isPrivate: targetSpace.isPrivate,
        sortOrder: _nextSortOrderForSpace(targetSpaceId),
      ),
    );

    if (_activeTabId == tabId) {
      _activeSpaceId = targetSpaceId;
      if (!activeTab.isHomePage && !isSpaceCurrentlyLocked(targetSpace)) {
        await _attachTabToEngine(activeTab);
      } else {
        await _bridge.deactivatePrimary();
      }
    } else if (tabsInSpace(_activeSpaceId).isEmpty) {
      await createTab(spaceId: _activeSpaceId, activate: true);
    }
    notifyListeners();
  }

  /// Robust ID-based tab repositioning across Essentials, Pinned, Folders, and Ungrouped tabs!
  /// Automatically aligns section/folder membership with the target tab and re-indexes sortOrder.
  void reorderTabById(String draggedTabId, String targetTabId) {
    if (draggedTabId == targetTabId) return;
    final dragged = _findTab(draggedTabId);
    final target = _findTab(targetTabId);
    if (dragged == null || target == null) return;

    // 1. Essentials reordering
    if (dragged.isEssential && target.isEssential) {
      final list = essentialTabs;
      final oldIdx = list.indexWhere((t) => t.id == draggedTabId);
      final newIdx = list.indexWhere((t) => t.id == targetTabId);
      if (oldIdx < 0 || newIdx < 0) return;
      final moved = list.removeAt(oldIdx);
      list.insert(newIdx, moved);
      for (int i = 0; i < list.length; i++) {
        final idx = _tabs.indexWhere((t) => t.id == list[i].id);
        if (idx >= 0) _tabs[idx] = _tabs[idx].copyWith(sortOrder: i);
      }
      _schedulePersist();
      notifyListeners();
      return;
    }

    // 2. Same-space reordering (aligning pinned / folder membership with target)
    final spaceId = target.spaceId;
    final dIdx = _tabs.indexWhere((t) => t.id == draggedTabId);
    if (dIdx < 0) return;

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
      final idx = _tabs.indexWhere((t) => t.id == sectionList[i].id);
      if (idx >= 0) {
        _tabs[idx] = _tabs[idx].copyWith(sortOrder: i);
      }
    }
    _schedulePersist();
    notifyListeners();
  }

  /// Reorders tabs in a space by index (used by ReorderableListView.builder).
  /// `newIndex` is the post-removal destination index (Flutter 3.50 `onReorderItem` semantics).
  void reorderTabsInSpace(
    String spaceId,
    int oldIndex,
    int newIndex, {
    bool isLegacyPreRemovalIndex = false,
  }) {
    final list = tabsInSpace(spaceId);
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
      final idx = _tabs.indexWhere((t) => t.id == list[i].id);
      if (idx >= 0) {
        _tabs[idx] = list[i].copyWith(sortOrder: i);
      }
    }
    _schedulePersist();
    notifyListeners();
  }

  // --- Zen Split View ---

  Future<void> openSplitViewWithTab(String otherTabId) async {
    if (otherTabId == _activeTabId) return;
    final other = _findTab(otherTabId);
    if (other == null) return;
    _splitTabId = other.id;
    _updateTab(
      other.id,
      (t) => t.copyWith(
        isSleeping: false,
        lastActiveAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    final space = _spaceForId(other.spaceId);
    if (!other.isHomePage) {
      await _bridge.attachSplitTab(
        tabId: other.id,
        url: other.url,
        isPrivate: other.isPrivate,
        desktopMode: other.isDesktopMode,
        contextId: space.containerContextId,
      );
    }
    showBanner('Split View active');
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
        contextId: sp.containerContextId,
      );
    } else {
      await _bridge.detachSplit();
      _splitTabId = first;
    }
    notifyListeners();
  }

  void toggleSplitOrientation() {
    _splitSideBySide = !_splitSideBySide;
    notifyListeners();
  }

  void setSplitRatio(double ratio) {
    _splitRatio = ratio.clamp(0.25, 0.75);
    notifyListeners();
  }

  Future<void> closeSplitView() async {
    if (_splitTabId == null) return;
    _splitTabId = null;
    await _bridge.detachSplit();
    notifyListeners();
  }

  // --- Zen Glance (Floating Link Preview Modal) ---

  Future<void> openGlance(String rawUrl, {String title = ''}) async {
    final url = resolveInputToUrl(rawUrl);
    _glanceUrl = url;
    _glanceTitle = title.isNotEmpty ? title : hostOf(url);
    _glanceLoading = true;
    notifyListeners();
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
    await _bridge.promoteGlance(tab.id);
    _schedulePersist();
    notifyListeners();
  }

  Future<void> closeGlance() async {
    if (_glanceUrl == null) return;
    _glanceUrl = null;
    _glanceTitle = '';
    _glanceLoading = false;
    await _bridge.closeGlance();
    notifyListeners();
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
    // Mark sleeping synchronously BEFORE awaiting bridge so rapid _enforceMaxWarmTabs calls never over-sleep
    _updateTab(tabId, (t) => t.copyWith(isSleeping: true, isLoading: false));
    await _bridge.sleepTab(tabId);
  }

  Future<int> sleepInactiveTabs() async {
    int count = 0;
    for (final t in List<BrowserTab>.from(_tabs)) {
      if (t.id != _activeTabId &&
          t.id != _splitTabId &&
          !t.isPinned &&
          !t.isEssential &&
          !t.isSleeping &&
          !t.isHomePage) {
        await sleepTab(t.id);
        count++;
      }
    }
    if (count > 0) {
      showBanner('Unloaded $count tabs to save RAM');
    } else {
      showBanner('Memory already optimized');
    }
    return count;
  }

  void _runAutoSleepSweep() {
    if (_settings.autoSleepMinutes <= 0) return;
    final cutoff = DateTime.now().millisecondsSinceEpoch -
        (_settings.autoSleepMinutes * 60 * 1000);
    for (final t in List<BrowserTab>.from(_tabs)) {
      if (t.id != _activeTabId &&
          t.id != _splitTabId &&
          !t.isPinned &&
          !t.isEssential &&
          !t.isSleeping &&
          !t.isHomePage &&
          t.lastActiveAt < cutoff) {
        sleepTab(t.id);
      }
    }
    _enforceMaxWarmTabs();
  }

  void _enforceMaxWarmTabs() {
    final cap = _settings.maxWarmTabs;
    if (cap <= 0) return;
    final candidates = _tabs
        .where((t) =>
            t.id != _activeTabId &&
            t.id != _splitTabId &&
            !t.isPinned &&
            !t.isEssential &&
            !t.isSleeping &&
            !t.isHomePage)
        .toList()
      ..sort((a, b) => a.lastActiveAt.compareTo(b.lastActiveAt));

    int excess = warmTabCount - cap;
    for (final t in candidates) {
      if (excess <= 0) break;
      sleepTab(t.id);
      excess--;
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
        lower.startsWith('moz-extension:') ||
        lower.startsWith('file://')) {
      return true;
    }
    if (!trimmed.contains(' ')) {
      if (lower.startsWith('localhost') ||
          RegExp(r'^\d{1,3}(\.\d{1,3}){3}(:\d+)?(/.*)?$').hasMatch(trimmed)) {
        return true;
      }
      if (RegExp(r'^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+([/:?#].*)?$')
          .hasMatch(trimmed)) {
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
        lower.startsWith('moz-extension:') ||
        lower.startsWith('file://')) {
      return trimmed;
    }

    final hasSpaces = trimmed.contains(' ');
    if (!hasSpaces) {
      if (lower.startsWith('localhost') ||
          RegExp(r'^\d{1,3}(\.\d{1,3}){3}(:\d+)?(/.*)?$').hasMatch(trimmed)) {
        return 'http://$trimmed';
      }
      if (RegExp(r'^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+([/:?#].*)?$')
          .hasMatch(trimmed)) {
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
      // Direct Quick Lookup: `/glance <url or query>` opens floating Glance mini-window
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
      for (final (id, cmd, desc) in commands) {
        if (q == '/' || cmd.contains(q) || desc.toLowerCase().contains(q.substring(1))) {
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

    if (q.isEmpty) {
      for (final b in _bookmarks.take(4)) {
        results.add(OmniboxSuggestion(
          type: 'bookmark',
          title: b.title,
          subtitle: b.url,
          url: b.url,
        ));
      }
      for (final h in _history.take(5)) {
        if (!results.any((r) => r.url == h.url)) {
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
    results.add(OmniboxSuggestion(
      type: isUrl ? 'url' : 'search',
      title: isUrl ? resolved : 'Search "${query.trim()}"',
      subtitle: isUrl
          ? 'Navigate directly'
          : 'Search with ${_settings.activeSearchEngine.name}',
      url: resolved,
    ));

    for (final t in _tabs) {
      if (!t.isHomePage &&
          (t.displayTitle.toLowerCase().contains(q) ||
              t.url.toLowerCase().contains(q))) {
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
      if (b.title.toLowerCase().contains(q) ||
          b.url.toLowerCase().contains(q)) {
        if (!results.any((r) => r.url == b.url)) {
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

    // Frequency-weighted history ranking (Zen release log improvement!)
    final matchingHistory = _history
        .where((h) =>
            h.title.toLowerCase().contains(q) ||
            h.url.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) => b.visitCount.compareTo(a.visitCount));

    for (final h in matchingHistory) {
      if (!results.any((r) => r.url == h.url)) {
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
    _bottomBarHidden = _settings.compactMode;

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
          isReaderMode: false,
          trackersBlocked: 0,
          blockedDomains: const [],
        ),
      );
      await _bridge.deactivatePrimary();
      return;
    }

    final wasHome = tab.isHomePage || tab.isSleeping;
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
        trackersBlocked: 0,
        blockedDomains: const [],
        lastActiveAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );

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
    notifyListeners();
  }

  Future<void> toggleYoutubeLoop() async {
    _youtubeLoop = !_youtubeLoop;
    await _bridge.youtubeCmd('setLoop', value: _youtubeLoop);
    showBanner(_youtubeLoop ? 'Video loop ON' : 'Video loop OFF');
    notifyListeners();
  }

  /// Native GeckoSession MediaSession playback/mute control for background media bar & tab badges.
  Future<void> mediaControl(String command) async {
    if (command == 'toggleMute') {
      _isMediaMuted = !_isMediaMuted;
      notifyListeners();
    } else if (command == 'pause') {
      _isMediaPlaying = false;
      notifyListeners();
    } else if (command == 'play') {
      _isMediaPlaying = true;
      notifyListeners();
    } else if (command == 'togglePlayPause') {
      _isMediaPlaying = !_isMediaPlaying;
      notifyListeners();
    } else if (command == 'stop') {
      _isMediaPlaying = false;
      _isMediaMuted = false;
      _mediaTabId = '';
      notifyListeners();
    }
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
      final filePath = res['filePath'] as String? ?? '';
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
      _schedulePersist();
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
    await _syncCoreExtensionConfig();
    _schedulePersist();
    notifyListeners();
    showBanner('Restored hidden elements on $host');
  }

  // --- Built-in uBlock-Class Ad Blocker Controls ---

  Future<void> toggleAdBlockerForSite(String url) async {
    final h = hostOf(url);
    if (h.isEmpty) return;
    if (!_settings.adBlockEnabled) {
      _allowlistedHosts.remove(h);
      await updateSettings(_settings.copyWith(adBlockEnabled: true));
      showBanner('Shield ON for $h');
      return;
    }
    if (_allowlistedHosts.contains(h)) {
      _allowlistedHosts.remove(h);
      showBanner('Shield ON for $h');
    } else {
      _allowlistedHosts.add(h);
      showBanner('Shield paused for $h');
    }
    await _syncCoreExtensionConfig();
    _schedulePersist();
    notifyListeners();
  }

  Future<void> addCustomFilterRule(String rule) async {
    final clean = rule.trim();
    if (clean.isEmpty || _customFilterRules.contains(clean)) return;
    _customFilterRules.insert(0, clean);
    await _syncCoreExtensionConfig();
    _schedulePersist();
    notifyListeners();
  }

  Future<void> removeCustomFilterRule(String rule) async {
    _customFilterRules.remove(rule);
    await _syncCoreExtensionConfig();
    _schedulePersist();
    notifyListeners();
  }

  // --- Zen Boosts (Per-Site Customization) ---

  Future<void> saveBoostForHost(String host, SiteBoost boost) async {
    if (host.isEmpty) return;
    _boosts[host] = boost;
    await _syncCoreExtensionConfig();
    _schedulePersist();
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
    await _syncCoreExtensionConfig();
    _schedulePersist();
    notifyListeners();
    showBanner(next ? 'Force Dark ON for $host' : 'Force Dark OFF for $host');
  }

  // --- Bookmarks, Speed Dial, History, Downloads ---

  void toggleBookmarkForActiveTab() {
    final tab = activeTab;
    if (tab.isHomePage) return;
    if (isBookmarked(tab.url)) {
      _bookmarks.removeWhere((b) => b.url == tab.url);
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
      showBanner('Bookmarked "${tab.displayTitle}"');
    }
    _schedulePersist();
    notifyListeners();
  }

  void removeBookmark(String id) {
    _bookmarks.removeWhere((b) => b.id == id);
    _schedulePersist();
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
    _schedulePersist();
    notifyListeners();
  }

  void removeSpeedDial(String id) {
    _speedDials.removeWhere((s) => s.id == id);
    _schedulePersist();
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
      if (_history.length > 500) _history.removeLast();
    }
    _schedulePersist();
  }

  void removeHistoryEntry(String id) {
    _history.removeWhere((h) => h.id == id);
    _schedulePersist();
    notifyListeners();
  }

  void clearHistory() {
    _history.clear();
    _schedulePersist();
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
    _schedulePersist();
    notifyListeners();
  }

  void clearDownloads() {
    _downloads.clear();
    _schedulePersist();
    notifyListeners();
  }

  // --- Userscripts & Custom CSS ---

  Future<void> addOrUpdateUserscript(UserscriptRule rule) async {
    final idx = _userscripts.indexWhere((u) => u.id == rule.id);
    if (idx >= 0) {
      _userscripts[idx] = rule;
    } else {
      _userscripts.insert(0, rule);
    }
    await _syncCoreExtensionConfig();
    _schedulePersist();
    notifyListeners();
  }

  Future<void> toggleUserscript(String id) async {
    final idx = _userscripts.indexWhere((u) => u.id == id);
    if (idx < 0) return;
    _userscripts[idx] =
        _userscripts[idx].copyWith(enabled: !_userscripts[idx].enabled);
    await _syncCoreExtensionConfig();
    _schedulePersist();
    notifyListeners();
  }

  Future<void> deleteUserscript(String id) async {
    _userscripts.removeWhere((u) => u.id == id);
    await _syncCoreExtensionConfig();
    _schedulePersist();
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
    notifyListeners();
    await _bridge.respondInstallPrompt(p.requestId, allow);
  }

  Future<void> respondJsPrompt({
    required bool confirmed,
    String? textValue,
    int? choiceIndex,
  }) async {
    final p = _pendingJsPrompt;
    if (p == null) return;
    _pendingJsPrompt = null;
    notifyListeners();
    await _bridge.respondJsPrompt(
      promptId: p.promptId,
      confirmed: confirmed,
      textValue: textValue,
      choiceIndex: choiceIndex,
    );
  }

  void clearContextMenu() {
    _pendingContextMenu = null;
    notifyListeners();
  }

  // --- Settings & Privacy ---

  Future<void> updateSettings(BrowserSettings next) async {
    final themeChanged = next.themeMode != _settings.themeMode ||
        next.accentColorValue != _settings.accentColorValue;
    final privacyChanged = next.etpLevel != _settings.etpLevel ||
        next.httpsOnly != _settings.httpsOnly ||
        next.themeMode != _settings.themeMode;
    final coreExtChanged = next.adBlockEnabled != _settings.adBlockEnabled ||
        next.forceDarkGlobal != _settings.forceDarkGlobal ||
        next.cosmeticAdBlock != _settings.cosmeticAdBlock ||
        next.youtubeAppMode != _settings.youtubeAppMode ||
        next.youtubeBackgroundPlay != _settings.youtubeBackgroundPlay;
    final mediaChanged =
        next.youtubeBackgroundPlay != _settings.youtubeBackgroundPlay ||
            next.youtubeAutoPip != _settings.youtubeAutoPip;
    final dohChanged = next.dohProvider != _settings.dohProvider;

    _settings = next;
    if (themeChanged) {
      themeNotifier.value = (
        themeMode: next.themeMode,
        accent: next.accentColorValue,
      );
    }
    _schedulePersist();
    notifyListeners();

    if (privacyChanged) await _syncPrivacyToEngine();
    if (dohChanged) await _bridge.setDohConfig(next.dohProvider);
    if (themeChanged) await _syncViewportBackgroundColor();
    if (coreExtChanged) await _syncCoreExtensionConfig();
    if (mediaChanged) {
      await _bridge.setMediaOptions(
        backgroundPlay: next.youtubeBackgroundPlay,
        autoPip: next.youtubeAutoPip,
      );
    }
    _enforceMaxWarmTabs();
  }

  Future<void> _syncViewportBackgroundColor() async {
    final platformBrightness = PlatformDispatcher.instance.platformBrightness;
    final color = switch (_settings.themeMode) {
      'light' => 0xFFF4F6FB,
      'oled' => 0xFF000000,
      'dark' => 0xFF0B0D13,
      _ => platformBrightness == Brightness.dark ? 0xFF0B0D13 : 0xFFF4F6FB,
    };
    await _bridge.setViewportBackgroundColor(color);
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
      _schedulePersist();
    }
    showBanner('Cleared browsing data');
    notifyListeners();
  }

  @override
  void dispose() {
    if (_persistTimer?.isActive == true) {
      _persistTimer?.cancel();
      _saveToStorage();
    }
    _disposed = true;
    _eventSub?.cancel();
    _persistTimer?.cancel();
    _sleepTimer?.cancel();
    _bannerTimer?.cancel();
    _spaceRelockTimer?.cancel();
    themeNotifier.dispose();
    progressNotifier.dispose();
    blockedCountNotifier.dispose();
    bannerNotifier.dispose();
    super.dispose();
  }
}
