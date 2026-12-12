import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

const String kHomeUrl = 'aether://home';

class SearchEngine {
  const SearchEngine({
    required this.id,
    required this.name,
    required this.queryTemplate,
    required this.homeUrl,
    required this.badge,
  });

  final String id;
  final String name;
  final String queryTemplate;
  final String homeUrl;
  final String badge;

  String buildSearchUrl(String query) {
    return queryTemplate.replaceAll('{query}', Uri.encodeQueryComponent(query));
  }

  static const List<SearchEngine> builtIn = [
    SearchEngine(
      id: 'google',
      name: 'Google',
      queryTemplate: 'https://www.google.com/search?q={query}',
      homeUrl: 'https://www.google.com',
      badge: 'G',
    ),
    SearchEngine(
      id: 'brave',
      name: 'Brave Search',
      queryTemplate: 'https://search.brave.com/search?q={query}',
      homeUrl: 'https://search.brave.com',
      badge: 'BRV',
    ),
    SearchEngine(
      id: 'ddg',
      name: 'DuckDuckGo',
      queryTemplate: 'https://duckduckgo.com/?q={query}',
      homeUrl: 'https://duckduckgo.com',
      badge: 'DDG',
    ),
    SearchEngine(
      id: 'perplexity',
      name: 'Perplexity',
      queryTemplate: 'https://www.perplexity.ai/search?q={query}',
      homeUrl: 'https://www.perplexity.ai',
      badge: 'PPX',
    ),
    SearchEngine(
      id: 'bing',
      name: 'Bing',
      queryTemplate: 'https://www.bing.com/search?q={query}',
      homeUrl: 'https://www.bing.com',
      badge: 'B',
    ),
    SearchEngine(
      id: 'startpage',
      name: 'Startpage',
      queryTemplate: 'https://www.startpage.com/do/search?q={query}',
      homeUrl: 'https://www.startpage.com',
      badge: 'SP',
    ),
    SearchEngine(
      id: 'kagi',
      name: 'Kagi',
      queryTemplate: 'https://kagi.com/search?q={query}',
      homeUrl: 'https://kagi.com',
      badge: 'KG',
    ),
  ];
}

class BrowserSpace {
  const BrowserSpace({
    required this.id,
    required this.name,
    required this.iconKey,
    required this.colorValue,
    this.secondaryColorValue = 0xFF1F2436,
    this.isPrivate = false,
    this.useContainerIsolation = true,
    this.isLocked = false,
    this.routingPattern = '',
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String iconKey;
  final int colorValue;
  final int secondaryColorValue;
  final bool isPrivate;
  final bool useContainerIsolation;
  final bool isLocked;
  final String routingPattern;
  final int sortOrder;

  String? get containerContextId =>
      (!isPrivate && useContainerIsolation) ? 'aether_space_$id' : null;

  BrowserSpace copyWith({
    String? name,
    String? iconKey,
    int? colorValue,
    int? secondaryColorValue,
    bool? isPrivate,
    bool? useContainerIsolation,
    bool? isLocked,
    String? routingPattern,
    int? sortOrder,
  }) {
    return BrowserSpace(
      id: id,
      name: name ?? this.name,
      iconKey: iconKey ?? this.iconKey,
      colorValue: colorValue ?? this.colorValue,
      secondaryColorValue: secondaryColorValue ?? this.secondaryColorValue,
      isPrivate: isPrivate ?? this.isPrivate,
      useContainerIsolation:
          useContainerIsolation ?? this.useContainerIsolation,
      isLocked: isLocked ?? this.isLocked,
      routingPattern: routingPattern ?? this.routingPattern,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'iconKey': iconKey,
        'colorValue': colorValue,
        'secondaryColorValue': secondaryColorValue,
        'isPrivate': isPrivate,
        'useContainerIsolation': useContainerIsolation,
        'isLocked': isLocked,
        'routingPattern': routingPattern,
        'sortOrder': sortOrder,
      };

  factory BrowserSpace.fromJson(Map<String, dynamic> json) => BrowserSpace(
        id: json['id'] as String,
        name: json['name'] as String,
        iconKey: (json['iconKey'] as String?) ?? 'compass',
        colorValue: (json['colorValue'] as int?) ?? 0xFF7B93FF,
        secondaryColorValue:
            (json['secondaryColorValue'] as int?) ?? 0xFF1F2436,
        isPrivate: (json['isPrivate'] as bool?) ?? false,
        useContainerIsolation:
            (json['useContainerIsolation'] as bool?) ?? true,
        isLocked: (json['isLocked'] as bool?) ?? false,
        routingPattern: (json['routingPattern'] as String?) ?? '',
        sortOrder: (json['sortOrder'] as int?) ?? 0,
      );
}

class TabFolder {
  const TabFolder({
    required this.id,
    required this.spaceId,
    required this.name,
    required this.colorValue,
    this.parentFolderId,
    this.isCollapsed = false,
    this.sortOrder = 0,
  });

  final String id;
  final String spaceId;
  final String? parentFolderId;
  final String name;
  final int colorValue;
  final bool isCollapsed;
  final int sortOrder;

  TabFolder copyWith({
    String? spaceId,
    String? parentFolderId,
    bool clearParentFolder = false,
    String? name,
    int? colorValue,
    bool? isCollapsed,
    int? sortOrder,
  }) {
    return TabFolder(
      id: id,
      spaceId: spaceId ?? this.spaceId,
      parentFolderId:
          clearParentFolder ? null : (parentFolderId ?? this.parentFolderId),
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
      isCollapsed: isCollapsed ?? this.isCollapsed,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'spaceId': spaceId,
        'parentFolderId': parentFolderId,
        'name': name,
        'colorValue': colorValue,
        'isCollapsed': isCollapsed,
        'sortOrder': sortOrder,
      };

  factory TabFolder.fromJson(Map<String, dynamic> json) => TabFolder(
        id: json['id'] as String,
        spaceId: json['spaceId'] as String,
        parentFolderId: json['parentFolderId'] as String?,
        name: json['name'] as String,
        colorValue: (json['colorValue'] as int?) ?? 0xFF7B93FF,
        isCollapsed: (json['isCollapsed'] as bool?) ?? false,
        sortOrder: (json['sortOrder'] as int?) ?? 0,
      );
}

class BrowserTab {
  BrowserTab({
    required this.id,
    required this.spaceId,
    this.folderId,
    this.parentTabId,
    this.url = kHomeUrl,
    this.pinnedUrl,
    this.title = 'New Tab',
    this.customTitle = '',
    this.faviconUrl = '',
    this.themeColorHex = '',
    this.isEssential = false,
    this.isPinned = false,
    this.isPrivate = false,
    this.isSleeping = false,
    this.isDesktopMode = false,
    this.isReaderMode = false,
    this.canGoBack = false,
    this.canGoForward = false,
    this.isLoading = false,
    this.progress = 0,
    this.isSecure = false,
    this.trackersBlocked = 0,
    this.blockedDomains = const [],
    required this.lastActiveAt,
    this.sortOrder = 0,
  });

  final String id;
  final String spaceId;
  final String? folderId;
  final String? parentTabId;
  final String url;
  final String? pinnedUrl;
  final String title;
  final String customTitle;
  final String faviconUrl;
  final String themeColorHex;
  final bool isEssential;
  final bool isPinned;
  final bool isPrivate;
  final bool isSleeping;
  final bool isDesktopMode;
  final bool isReaderMode;
  final bool canGoBack;
  final bool canGoForward;
  final bool isLoading;
  final int progress;
  final bool isSecure;
  final int trackersBlocked;
  final List<String> blockedDomains;
  final int lastActiveAt;
  final int sortOrder;

  late final bool isHomePage = url.isEmpty ||
      url == kHomeUrl ||
      (url == 'about:blank' && parentTabId == null);

  late final String _parsedHost = _extractHost(url);

  late final bool isYouTube = _parsedHost == 'youtube.com' ||
      _parsedHost.endsWith('.youtube.com') ||
      _parsedHost == 'youtu.be';

  String get displayTitle => customTitle.isNotEmpty ? customTitle : title;

  bool get hasDriftedFromPinned =>
      (isPinned || isEssential) &&
      pinnedUrl != null &&
      pinnedUrl!.isNotEmpty &&
      pinnedUrl != url;

  late final String displayHost = _computeDisplayHost();

  late final String monogram = _computeMonogram();

  late final String lowerDisplayTitle = displayTitle.toLowerCase();

  late final String lowerUrl = url.toLowerCase();

  static String _extractHost(String rawUrl) {
    if (rawUrl.isEmpty || rawUrl == kHomeUrl || rawUrl == 'about:blank') {
      return '';
    }
    return Uri.tryParse(rawUrl)?.host.toLowerCase() ?? '';
  }

  String _computeDisplayHost() {
    if (isHomePage) return 'Start Page';
    if (_parsedHost.isEmpty) return url;
    return _parsedHost.startsWith('www.')
        ? _parsedHost.substring(4)
        : _parsedHost;
  }

  String _computeMonogram() {
    final src = isHomePage ? 'A' : displayTitle.trim();
    if (src.isEmpty) return 'W';
    return String.fromCharCode(src.runes.first).toUpperCase();
  }

  bool structuralEquals(BrowserTab other) {
    if (identical(this, other)) return true;
    return id == other.id &&
        spaceId == other.spaceId &&
        folderId == other.folderId &&
        parentTabId == other.parentTabId &&
        url == other.url &&
        pinnedUrl == other.pinnedUrl &&
        title == other.title &&
        customTitle == other.customTitle &&
        faviconUrl == other.faviconUrl &&
        themeColorHex == other.themeColorHex &&
        isEssential == other.isEssential &&
        isPinned == other.isPinned &&
        isPrivate == other.isPrivate &&
        isSleeping == other.isSleeping &&
        isDesktopMode == other.isDesktopMode &&
        isReaderMode == other.isReaderMode &&
        canGoBack == other.canGoBack &&
        canGoForward == other.canGoForward &&
        isLoading == other.isLoading &&
        progress == other.progress &&
        isSecure == other.isSecure &&
        trackersBlocked == other.trackersBlocked &&
        lastActiveAt == other.lastActiveAt &&
        sortOrder == other.sortOrder &&
        (identical(blockedDomains, other.blockedDomains) ||
            listEquals(blockedDomains, other.blockedDomains));
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BrowserTab && structuralEquals(other));

  @override
  int get hashCode => Object.hash(
        Object.hash(
          id,
          spaceId,
          folderId,
          parentTabId,
          url,
          pinnedUrl,
          title,
          customTitle,
          faviconUrl,
          themeColorHex,
          isEssential,
          isPinned,
          isPrivate,
        ),
        Object.hash(
          isSleeping,
          isDesktopMode,
          isReaderMode,
          canGoBack,
          canGoForward,
          isLoading,
          progress,
          isSecure,
          trackersBlocked,
          lastActiveAt,
          sortOrder,
          Object.hashAll(blockedDomains),
        ),
      );

  BrowserTab copyWith({
    String? spaceId,
    String? folderId,
    bool clearFolder = false,
    String? parentTabId,
    bool clearParentTab = false,
    String? url,
    String? pinnedUrl,
    bool clearPinnedUrl = false,
    String? title,
    String? customTitle,
    String? faviconUrl,
    String? themeColorHex,
    bool? isEssential,
    bool? isPinned,
    bool? isPrivate,
    bool? isSleeping,
    bool? isDesktopMode,
    bool? isReaderMode,
    bool? canGoBack,
    bool? canGoForward,
    bool? isLoading,
    int? progress,
    bool? isSecure,
    int? trackersBlocked,
    List<String>? blockedDomains,
    int? lastActiveAt,
    int? sortOrder,
  }) {
    return BrowserTab(
      id: id,
      spaceId: spaceId ?? this.spaceId,
      folderId: clearFolder ? null : (folderId ?? this.folderId),
      parentTabId: clearParentTab ? null : (parentTabId ?? this.parentTabId),
      url: url ?? this.url,
      pinnedUrl: clearPinnedUrl ? null : (pinnedUrl ?? this.pinnedUrl),
      title: title ?? this.title,
      customTitle: customTitle ?? this.customTitle,
      faviconUrl: faviconUrl ?? this.faviconUrl,
      themeColorHex: themeColorHex ?? this.themeColorHex,
      isEssential: isEssential ?? this.isEssential,
      isPinned: isPinned ?? this.isPinned,
      isPrivate: isPrivate ?? this.isPrivate,
      isSleeping: isSleeping ?? this.isSleeping,
      isDesktopMode: isDesktopMode ?? this.isDesktopMode,
      isReaderMode: isReaderMode ?? this.isReaderMode,
      canGoBack: canGoBack ?? this.canGoBack,
      canGoForward: canGoForward ?? this.canGoForward,
      isLoading: isLoading ?? this.isLoading,
      progress: progress ?? this.progress,
      isSecure: isSecure ?? this.isSecure,
      trackersBlocked: trackersBlocked ?? this.trackersBlocked,
      blockedDomains: blockedDomains ?? this.blockedDomains,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'spaceId': spaceId,
        'folderId': folderId,
        'parentTabId': parentTabId,
        'url': url,
        'pinnedUrl': pinnedUrl,
        'title': title,
        'customTitle': customTitle,
        'faviconUrl': faviconUrl,
        'themeColorHex': themeColorHex,
        'isEssential': isEssential,
        'isPinned': isPinned,
        'isPrivate': isPrivate,
        'isDesktopMode': isDesktopMode,
        'lastActiveAt': lastActiveAt,
        'sortOrder': sortOrder,
      };

  factory BrowserTab.fromJson(Map<String, dynamic> json) => BrowserTab(
        id: json['id'] as String,
        spaceId: json['spaceId'] as String,
        folderId: json['folderId'] as String?,
        parentTabId: json['parentTabId'] as String?,
        url: (json['url'] as String?) ?? kHomeUrl,
        pinnedUrl: json['pinnedUrl'] as String?,
        title: (json['title'] as String?) ?? 'New Tab',
        customTitle: (json['customTitle'] as String?) ?? '',
        faviconUrl: (json['faviconUrl'] as String?) ?? '',
        themeColorHex: (json['themeColorHex'] as String?) ?? '',
        isEssential: (json['isEssential'] as bool?) ?? false,
        isPinned: (json['isPinned'] as bool?) ?? false,
        isPrivate: (json['isPrivate'] as bool?) ?? false,
        isSleeping: (json['url'] as String? ?? kHomeUrl) != kHomeUrl,
        isDesktopMode: (json['isDesktopMode'] as bool?) ?? false,
        lastActiveAt: (json['lastActiveAt'] as int?) ??
            DateTime.now().millisecondsSinceEpoch,
        sortOrder: (json['sortOrder'] as int?) ?? 0,
      );
}

class SiteBoost {
  const SiteBoost({
    this.enabled = true,
    this.fontFamily = 'default',
    this.fontScale = 100,
    this.brightness = 100,
    this.contrast = 100,
    this.customCss = '',
  });

  final bool enabled;
  final String fontFamily;
  final int fontScale;
  final int brightness;
  final int contrast;
  final String customCss;

  SiteBoost copyWith({
    bool? enabled,
    String? fontFamily,
    int? fontScale,
    int? brightness,
    int? contrast,
    String? customCss,
  }) =>
      SiteBoost(
        enabled: enabled ?? this.enabled,
        fontFamily: fontFamily ?? this.fontFamily,
        fontScale: fontScale ?? this.fontScale,
        brightness: brightness ?? this.brightness,
        contrast: contrast ?? this.contrast,
        customCss: customCss ?? this.customCss,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'fontFamily': fontFamily,
        'fontScale': fontScale,
        'brightness': brightness,
        'contrast': contrast,
        'customCss': customCss,
      };

  factory SiteBoost.fromJson(Map<String, dynamic> json) => SiteBoost(
        enabled: (json['enabled'] as bool?) ?? true,
        fontFamily: (json['fontFamily'] as String?) ?? 'default',
        fontScale: (json['fontScale'] as int?) ?? 100,
        brightness: (json['brightness'] as int?) ?? 100,
        contrast: (json['contrast'] as int?) ?? 100,
        customCss: (json['customCss'] as String?) ?? '',
      );
}

class SpeedDialItem {
  const SpeedDialItem({
    required this.id,
    required this.title,
    required this.url,
    required this.colorValue,
    required this.iconText,
  });

  final String id;
  final String title;
  final String url;
  final int colorValue;
  final String iconText;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'colorValue': colorValue,
        'iconText': iconText,
      };

  factory SpeedDialItem.fromJson(Map<String, dynamic> json) => SpeedDialItem(
        id: json['id'] as String,
        title: json['title'] as String,
        url: json['url'] as String,
        colorValue: (json['colorValue'] as int?) ?? 0xFF7B93FF,
        iconText: (json['iconText'] as String?) ?? 'W',
      );
}

class BookmarkItem {
  BookmarkItem({
    required this.id,
    required this.title,
    required this.url,
    this.folderName = 'General',
    required this.createdAt,
  });

  final String id;
  final String title;
  final String url;
  final String folderName;
  final int createdAt;

  late final String lowerTitle = title.toLowerCase();
  late final String lowerUrl = url.toLowerCase();

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'folderName': folderName,
        'createdAt': createdAt,
      };

  factory BookmarkItem.fromJson(Map<String, dynamic> json) => BookmarkItem(
        id: json['id'] as String,
        title: json['title'] as String,
        url: json['url'] as String,
        folderName: (json['folderName'] as String?) ?? 'General',
        createdAt: (json['createdAt'] as int?) ?? 0,
      );
}

class HistoryEntry {
  HistoryEntry({
    required this.id,
    required this.title,
    required this.url,
    required this.visitedAt,
    this.visitCount = 1,
  });

  final String id;
  final String title;
  final String url;
  final int visitedAt;
  final int visitCount;

  late final String lowerTitle = title.toLowerCase();
  late final String lowerUrl = url.toLowerCase();

  HistoryEntry copyWith({String? title, int? visitedAt, int? visitCount}) =>
      HistoryEntry(
        id: id,
        title: title ?? this.title,
        url: url,
        visitedAt: visitedAt ?? this.visitedAt,
        visitCount: visitCount ?? this.visitCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'visitedAt': visitedAt,
        'visitCount': visitCount,
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
        id: json['id'] as String,
        title: json['title'] as String,
        url: json['url'] as String,
        visitedAt: (json['visitedAt'] as int?) ?? 0,
        visitCount: (json['visitCount'] as int?) ?? 1,
      );
}

class DownloadItem {
  const DownloadItem({
    required this.id,
    required this.filename,
    required this.url,
    this.mimeType = 'application/octet-stream',
    this.status = 'downloading',
    this.progress = 0,
    this.totalBytes = -1,
    this.downloadedBytes = 0,
    this.filePath = '',
    required this.startedAt,
  });

  final String id;
  final String filename;
  final String url;
  final String mimeType;
  final String status;
  final int progress;
  final int totalBytes;
  final int downloadedBytes;
  final String filePath;
  final int startedAt;

  DownloadItem copyWith({
    String? status,
    int? progress,
    int? totalBytes,
    int? downloadedBytes,
    String? filePath,
  }) =>
      DownloadItem(
        id: id,
        filename: filename,
        url: url,
        mimeType: mimeType,
        status: status ?? this.status,
        progress: progress ?? this.progress,
        totalBytes: totalBytes ?? this.totalBytes,
        downloadedBytes: downloadedBytes ?? this.downloadedBytes,
        filePath: filePath ?? this.filePath,
        startedAt: startedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'filename': filename,
        'url': url,
        'mimeType': mimeType,
        'status': status,
        'progress': progress,
        'totalBytes': totalBytes,
        'downloadedBytes': downloadedBytes,
        'filePath': filePath,
        'startedAt': startedAt,
      };

  factory DownloadItem.fromJson(Map<String, dynamic> json) => DownloadItem(
        id: json['id'] as String,
        filename: (json['filename'] as String?) ?? 'download',
        url: (json['url'] as String?) ?? '',
        mimeType:
            (json['mimeType'] as String?) ?? 'application/octet-stream',
        status: (json['status'] as String?) ?? 'completed',
        progress: (json['progress'] as int?) ?? 100,
        totalBytes: (json['totalBytes'] as int?) ?? -1,
        downloadedBytes: (json['downloadedBytes'] as int?) ?? 0,
        filePath: (json['filePath'] as String?) ?? '',
        startedAt: (json['startedAt'] as int?) ?? 0,
      );
}

class UserscriptRule {
  const UserscriptRule({
    required this.id,
    required this.name,
    this.description = '',
    required this.matchPattern,
    this.css = '',
    this.js = '',
    this.runAt = 'document_end',
    this.enabled = true,
  });

  final String id;
  final String name;
  final String description;
  final String matchPattern;
  final String css;
  final String js;
  final String runAt;
  final bool enabled;

  UserscriptRule copyWith({
    String? name,
    String? description,
    String? matchPattern,
    String? css,
    String? js,
    String? runAt,
    bool? enabled,
  }) =>
      UserscriptRule(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        matchPattern: matchPattern ?? this.matchPattern,
        css: css ?? this.css,
        js: js ?? this.js,
        runAt: runAt ?? this.runAt,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'matchPattern': matchPattern,
        'css': css,
        'js': js,
        'runAt': runAt,
        'enabled': enabled,
      };

  factory UserscriptRule.fromJson(Map<String, dynamic> json) => UserscriptRule(
        id: json['id'] as String,
        name: json['name'] as String,
        description: (json['description'] as String?) ?? '',
        matchPattern: (json['matchPattern'] as String?) ?? '*://*/*',
        css: (json['css'] as String?) ?? '',
        js: (json['js'] as String?) ?? '',
        runAt: (json['runAt'] as String?) ?? 'document_end',
        enabled: (json['enabled'] as bool?) ?? true,
      );
}

class InstalledExtension {
  const InstalledExtension({
    required this.id,
    required this.name,
    required this.version,
    this.description = '',
    this.enabled = true,
    this.allowedInPrivate = false,
    this.isBuiltIn = false,
    this.optionsPageUrl = '',
    this.hasAction = false,
  });

  final String id;
  final String name;
  final String version;
  final String description;
  final bool enabled;
  final bool allowedInPrivate;
  final bool isBuiltIn;
  final String optionsPageUrl;
  final bool hasAction;

  factory InstalledExtension.fromMap(Map<dynamic, dynamic> map) =>
      InstalledExtension(
        id: (map['id'] as String?) ?? '',
        name: (map['name'] as String?) ?? 'Extension',
        version: (map['version'] as String?) ?? '1.0',
        description: (map['description'] as String?) ?? '',
        enabled: (map['enabled'] as bool?) ?? true,
        allowedInPrivate: (map['allowedInPrivate'] as bool?) ?? false,
        isBuiltIn: (map['isBuiltIn'] as bool?) ?? false,
        optionsPageUrl: (map['optionsPageUrl'] as String?) ?? '',
        hasAction: (map['hasAction'] as bool?) ?? false,
      );
}

class RecommendedExtension {
  const RecommendedExtension({
    required this.id,
    required this.name,
    required this.author,
    required this.description,
    required this.category,
    required this.xpiUrl,
    required this.badge,
    required this.colorValue,
  });

  final String id;
  final String name;
  final String author;
  final String description;
  final String category;
  final String xpiUrl;
  final String badge;
  final int colorValue;

  static const List<RecommendedExtension> curated = [
    RecommendedExtension(
      id: 'uBlock0@raymondhill.net',
      name: 'uBlock Origin',
      author: 'Raymond Hill',
      description:
          'Full upstream uBlock Origin add-on with full community EasyList & regional filter subscriptions.',
      category: 'Privacy & Blocking',
      xpiUrl:
          'https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi',
      badge: 'uBO',
      colorValue: 0xFF9E1F24,
    ),
    RecommendedExtension(
      id: 'addon@darkreader.org',
      name: 'Dark Reader',
      author: 'Dark Reader Ltd',
      description:
          'Dynamic dark mode for every website with brightness, contrast, sepia, and per-site rules.',
      category: 'Appearance',
      xpiUrl:
          'https://addons.mozilla.org/firefox/downloads/latest/darkreader/latest.xpi',
      badge: 'DR',
      colorValue: 0xFF2E3B59,
    ),
    RecommendedExtension(
      id: 'sponsorBlocker@ajay.app',
      name: 'SponsorBlock',
      author: 'Ajay Ramachandran',
      description:
          'Automatically skip sponsor segments, intros, outros, and reminders on YouTube.',
      category: 'Media',
      xpiUrl:
          'https://addons.mozilla.org/firefox/downloads/latest/sponsorblock/latest.xpi',
      badge: 'SB',
      colorValue: 0xFFD63031,
    ),
    RecommendedExtension(
      id: 'gdpr@cavi.au.dk',
      name: 'Consent-O-Matic',
      author: 'CAVI Aarhus University',
      description:
          'Automatically declines annoying cookie consent popups based on your privacy preferences.',
      category: 'Privacy & Blocking',
      xpiUrl:
          'https://addons.mozilla.org/firefox/downloads/latest/consent-o-matic/latest.xpi',
      badge: 'CM',
      colorValue: 0xFF00B894,
    ),
    RecommendedExtension(
      id: '{aecec67f-0d10-4fa7-b7c7-609a2db280cf}',
      name: 'Violentmonkey',
      author: 'Gerald',
      description:
          'Full open-source userscript manager compatible with Greasy Fork and OpenUserJS scripts.',
      category: 'Power Tools',
      xpiUrl:
          'https://addons.mozilla.org/firefox/downloads/latest/violentmonkey/latest.xpi',
      badge: 'VM',
      colorValue: 0xFF6C5CE7,
    ),
    RecommendedExtension(
      id: 'jid1-MnnxcxisBPnSXQ@jetpack',
      name: 'Privacy Badger',
      author: 'EFF Technologists',
      description:
          'Automatically learns to block invisible third-party trackers as you browse.',
      category: 'Privacy & Blocking',
      xpiUrl:
          'https://addons.mozilla.org/firefox/downloads/latest/privacy-badger17/latest.xpi',
      badge: 'PB',
      colorValue: 0xFFE67E22,
    ),
  ];
}

class BrowserSettings {
  const BrowserSettings({
    this.searchEngineId = 'google',
    this.customSearchTemplate = '',
    this.etpLevel = 'strict',
    this.httpsOnly = true,
    this.dohProvider = 'cloudflare',
    this.adBlockEnabled = true,
    this.cosmeticAdBlock = true,
    this.stripTrackingParams = true,
    this.forceDarkGlobal = false,
    this.autoSleepMinutes = 10,
    this.maxWarmTabs = 5,
    this.themeMode = 'dark',
    this.accentColorValue = 0xFF8C9EFF,
    this.compactMode = false,
    this.sidebarOnRight = false,
    this.autoHideBottomBar = false,
    this.tabViewMode = 'sidebar',
    this.readerTheme = 'dark',
    this.readerFontSize = 18,
    this.spaceLockPin = '1234',
    this.youtubeAppMode = true,
    this.youtubeBackgroundPlay = true,
    this.youtubeAutoPip = true,
  });

  final String searchEngineId;
  final String customSearchTemplate;
  final String etpLevel;
  final bool httpsOnly;
  final String dohProvider;
  final bool adBlockEnabled;
  final bool cosmeticAdBlock;
  final bool stripTrackingParams;
  final bool forceDarkGlobal;
  final int autoSleepMinutes;
  final int maxWarmTabs;
  final String themeMode;
  final int accentColorValue;
  final bool compactMode;
  final bool sidebarOnRight;
  final bool autoHideBottomBar;
  final String tabViewMode;
  final String readerTheme;
  final int readerFontSize;
  final String spaceLockPin;
  final bool youtubeAppMode;
  final bool youtubeBackgroundPlay;
  final bool youtubeAutoPip;

  SearchEngine get activeSearchEngine {
    if (searchEngineId == 'custom' &&
        customSearchTemplate.contains('{query}')) {
      return SearchEngine(
        id: 'custom',
        name: 'Custom',
        queryTemplate: customSearchTemplate,
        homeUrl: customSearchTemplate.replaceAll('{query}', ''),
        badge: 'USR',
      );
    }
    return SearchEngine.builtIn.firstWhere(
      (e) => e.id == searchEngineId,
      orElse: () => SearchEngine.builtIn.first,
    );
  }

  BrowserSettings copyWith({
    String? searchEngineId,
    String? customSearchTemplate,
    String? etpLevel,
    bool? httpsOnly,
    String? dohProvider,
    bool? adBlockEnabled,
    bool? cosmeticAdBlock,
    bool? stripTrackingParams,
    bool? forceDarkGlobal,
    int? autoSleepMinutes,
    int? maxWarmTabs,
    String? themeMode,
    int? accentColorValue,
    bool? compactMode,
    bool? sidebarOnRight,
    bool? autoHideBottomBar,
    String? tabViewMode,
    String? readerTheme,
    int? readerFontSize,
    String? spaceLockPin,
    bool? youtubeAppMode,
    bool? youtubeBackgroundPlay,
    bool? youtubeAutoPip,
  }) =>
      BrowserSettings(
        searchEngineId: searchEngineId ?? this.searchEngineId,
        customSearchTemplate: customSearchTemplate ?? this.customSearchTemplate,
        etpLevel: etpLevel ?? this.etpLevel,
        httpsOnly: httpsOnly ?? this.httpsOnly,
        dohProvider: dohProvider ?? this.dohProvider,
        adBlockEnabled: adBlockEnabled ?? this.adBlockEnabled,
        cosmeticAdBlock: cosmeticAdBlock ?? this.cosmeticAdBlock,
        stripTrackingParams: stripTrackingParams ?? this.stripTrackingParams,
        forceDarkGlobal: forceDarkGlobal ?? this.forceDarkGlobal,
        autoSleepMinutes: autoSleepMinutes ?? this.autoSleepMinutes,
        maxWarmTabs: maxWarmTabs ?? this.maxWarmTabs,
        themeMode: themeMode ?? this.themeMode,
        accentColorValue: accentColorValue ?? this.accentColorValue,
        compactMode: compactMode ?? this.compactMode,
        sidebarOnRight: sidebarOnRight ?? this.sidebarOnRight,
        autoHideBottomBar: autoHideBottomBar ?? this.autoHideBottomBar,
        tabViewMode: tabViewMode ?? this.tabViewMode,
        readerTheme: readerTheme ?? this.readerTheme,
        readerFontSize: readerFontSize ?? this.readerFontSize,
        spaceLockPin: spaceLockPin ?? this.spaceLockPin,
        youtubeAppMode: youtubeAppMode ?? this.youtubeAppMode,
        youtubeBackgroundPlay:
            youtubeBackgroundPlay ?? this.youtubeBackgroundPlay,
        youtubeAutoPip: youtubeAutoPip ?? this.youtubeAutoPip,
      );

  Map<String, dynamic> toJson() => {
        'searchEngineId': searchEngineId,
        'customSearchTemplate': customSearchTemplate,
        'etpLevel': etpLevel,
        'httpsOnly': httpsOnly,
        'dohProvider': dohProvider,
        'adBlockEnabled': adBlockEnabled,
        'cosmeticAdBlock': cosmeticAdBlock,
        'stripTrackingParams': stripTrackingParams,
        'forceDarkGlobal': forceDarkGlobal,
        'autoSleepMinutes': autoSleepMinutes,
        'maxWarmTabs': maxWarmTabs,
        'themeMode': themeMode,
        'accentColorValue': accentColorValue,
        'compactMode': compactMode,
        'sidebarOnRight': sidebarOnRight,
        'autoHideBottomBar': autoHideBottomBar,
        'tabViewMode': tabViewMode,
        'readerTheme': readerTheme,
        'readerFontSize': readerFontSize,
        'spaceLockPin': spaceLockPin,
        'youtubeAppMode': youtubeAppMode,
        'youtubeBackgroundPlay': youtubeBackgroundPlay,
        'youtubeAutoPip': youtubeAutoPip,
      };

  factory BrowserSettings.fromJson(Map<String, dynamic> json) =>
      BrowserSettings(
        searchEngineId: (json['searchEngineId'] as String?) ?? 'google',
        customSearchTemplate: (json['customSearchTemplate'] as String?) ?? '',
        etpLevel: (json['etpLevel'] as String?) ?? 'strict',
        httpsOnly: (json['httpsOnly'] as bool?) ?? true,
        dohProvider: (json['dohProvider'] as String?) ?? 'cloudflare',
        adBlockEnabled: (json['adBlockEnabled'] as bool?) ?? true,
        cosmeticAdBlock: (json['cosmeticAdBlock'] as bool?) ?? true,
        stripTrackingParams: (json['stripTrackingParams'] as bool?) ?? true,
        forceDarkGlobal: (json['forceDarkGlobal'] as bool?) ?? false,
        autoSleepMinutes: (json['autoSleepMinutes'] as int?) ?? 10,
        maxWarmTabs: (json['maxWarmTabs'] as int?) ?? 5,
        themeMode: (json['themeMode'] as String?) ?? 'dark',
        accentColorValue: (json['accentColorValue'] as int?) ?? 0xFF8C9EFF,
        compactMode: (json['compactMode'] as bool?) ?? false,
        sidebarOnRight: (json['sidebarOnRight'] as bool?) ?? false,
        autoHideBottomBar: (json['autoHideBottomBar'] as bool?) ?? false,
        tabViewMode: (json['tabViewMode'] as String?) ?? 'sidebar',
        readerTheme: (json['readerTheme'] as String?) ?? 'dark',
        readerFontSize: (json['readerFontSize'] as int?) ?? 18,
        spaceLockPin: (json['spaceLockPin'] as String?) ?? '1234',
        youtubeAppMode: (json['youtubeAppMode'] as bool?) ?? true,
        youtubeBackgroundPlay:
            (json['youtubeBackgroundPlay'] as bool?) ?? true,
        youtubeAutoPip: (json['youtubeAutoPip'] as bool?) ?? true,
      );

  String encode() => jsonEncode(toJson());
}

@immutable
class ActiveTabChromeState {
  const ActiveTabChromeState({
    this.tabId = '',
    this.url = kHomeUrl,
    this.title = 'New Tab',
    this.host = 'Start Page',
    this.faviconUrl = '',
    this.themeColorHex = '',
    this.monogram = 'A',
    this.isLoading = false,
    this.isSecure = false,
    this.canGoBack = false,
    this.canGoForward = false,
    this.isYouTube = false,
    this.isReaderMode = false,
    this.isHomePage = true,
    this.isPrivate = false,
    this.isSiteAllowlisted = false,
    this.isForceDark = false,
    this.zoomLevel = 100,
    this.adBlockEnabled = true,
    this.youtubeAppMode = true,
    this.youtubeSpeed = 1.0,
    this.youtubeLoop = false,
    this.searchEngineName = 'Google',
    this.spaceColorValue = 0xFF8C9EFF,
    this.spaceIsPrivate = false,
  });

  final String tabId;
  final String url;
  final String title;
  final String host;
  final String faviconUrl;
  final String themeColorHex;
  final String monogram;
  final bool isLoading;
  final bool isSecure;
  final bool canGoBack;
  final bool canGoForward;
  final bool isYouTube;
  final bool isReaderMode;
  final bool isHomePage;
  final bool isPrivate;
  final bool isSiteAllowlisted;
  final bool isForceDark;
  final int zoomLevel;
  final bool adBlockEnabled;
  final bool youtubeAppMode;
  final double youtubeSpeed;
  final bool youtubeLoop;
  final String searchEngineName;
  final int spaceColorValue;
  final bool spaceIsPrivate;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ActiveTabChromeState &&
        tabId == other.tabId &&
        url == other.url &&
        title == other.title &&
        host == other.host &&
        faviconUrl == other.faviconUrl &&
        themeColorHex == other.themeColorHex &&
        monogram == other.monogram &&
        isLoading == other.isLoading &&
        isSecure == other.isSecure &&
        canGoBack == other.canGoBack &&
        canGoForward == other.canGoForward &&
        isYouTube == other.isYouTube &&
        isReaderMode == other.isReaderMode &&
        isHomePage == other.isHomePage &&
        isPrivate == other.isPrivate &&
        isSiteAllowlisted == other.isSiteAllowlisted &&
        isForceDark == other.isForceDark &&
        zoomLevel == other.zoomLevel &&
        adBlockEnabled == other.adBlockEnabled &&
        youtubeAppMode == other.youtubeAppMode &&
        youtubeSpeed == other.youtubeSpeed &&
        youtubeLoop == other.youtubeLoop &&
        searchEngineName == other.searchEngineName &&
        spaceColorValue == other.spaceColorValue &&
        spaceIsPrivate == other.spaceIsPrivate;
  }

  @override
  int get hashCode => Object.hash(
        Object.hash(
          tabId,
          url,
          title,
          host,
          faviconUrl,
          themeColorHex,
          monogram,
          isLoading,
          isSecure,
          canGoBack,
          canGoForward,
          isYouTube,
          isReaderMode,
        ),
        Object.hash(
          isHomePage,
          isPrivate,
          isSiteAllowlisted,
          isForceDark,
          zoomLevel,
          adBlockEnabled,
          youtubeAppMode,
          youtubeSpeed,
          youtubeLoop,
          searchEngineName,
          spaceColorValue,
          spaceIsPrivate,
        ),
      );
}

@immutable
class LayoutModeState {
  const LayoutModeState({
    this.initialized = false,
    this.isPipMode = false,
    this.isFullscreen = false,
    this.isSplitView = false,
    this.splitHorizontal = false,
    this.isSpaceLocked = false,
    this.isFindBarOpen = false,
    this.isHomePage = true,
    this.isCompactMode = false,
    this.autoHideBottomBar = false,
    this.activeTabId = '',
    this.secondaryTabId,
    this.activeSpaceId = '',
    this.activeSpaceColorValue = 0xFF8C9EFF,
    this.showStatusStrip = false,
    this.sidebarOnRight = false,
    this.engineOverlayHidden = false,
    this.zapperActive = false,
    this.isPrivateSpace = false,
  });

  final bool initialized;
  final bool isPipMode;
  final bool isFullscreen;
  final bool isSplitView;
  final bool splitHorizontal;
  final bool isSpaceLocked;
  final bool isFindBarOpen;
  final bool isHomePage;
  final bool isCompactMode;
  final bool autoHideBottomBar;
  final String activeTabId;
  final String? secondaryTabId;
  final String activeSpaceId;
  final int activeSpaceColorValue;
  final bool showStatusStrip;
  final bool sidebarOnRight;
  final bool engineOverlayHidden;
  final bool zapperActive;
  final bool isPrivateSpace;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LayoutModeState &&
        initialized == other.initialized &&
        isPipMode == other.isPipMode &&
        isFullscreen == other.isFullscreen &&
        isSplitView == other.isSplitView &&
        splitHorizontal == other.splitHorizontal &&
        isSpaceLocked == other.isSpaceLocked &&
        isFindBarOpen == other.isFindBarOpen &&
        isHomePage == other.isHomePage &&
        isCompactMode == other.isCompactMode &&
        autoHideBottomBar == other.autoHideBottomBar &&
        activeTabId == other.activeTabId &&
        secondaryTabId == other.secondaryTabId &&
        activeSpaceId == other.activeSpaceId &&
        activeSpaceColorValue == other.activeSpaceColorValue &&
        showStatusStrip == other.showStatusStrip &&
        sidebarOnRight == other.sidebarOnRight &&
        engineOverlayHidden == other.engineOverlayHidden &&
        zapperActive == other.zapperActive &&
        isPrivateSpace == other.isPrivateSpace;
  }

  @override
  int get hashCode => Object.hash(
        initialized,
        isPipMode,
        isFullscreen,
        isSplitView,
        splitHorizontal,
        isSpaceLocked,
        isFindBarOpen,
        isHomePage,
        isCompactMode,
        autoHideBottomBar,
        activeTabId,
        secondaryTabId,
        activeSpaceId,
        activeSpaceColorValue,
        showStatusStrip,
        sidebarOnRight,
        engineOverlayHidden,
        zapperActive,
        isPrivateSpace,
      );
}

@immutable
class GlanceOverlayState {
  const GlanceOverlayState({
    this.isOpen = false,
    this.url = '',
    this.title = '',
    this.isLoading = false,
    this.progress = 0,
  });

  final bool isOpen;
  final String url;
  final String title;
  final bool isLoading;
  final int progress;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GlanceOverlayState &&
        isOpen == other.isOpen &&
        url == other.url &&
        title == other.title &&
        isLoading == other.isLoading &&
        progress == other.progress;
  }

  @override
  int get hashCode => Object.hash(isOpen, url, title, isLoading, progress);
}

@immutable
class BackgroundMediaState {
  const BackgroundMediaState({
    this.isPlaying = false,
    this.tabId = '',
    this.title = '',
    this.artist = '',
    this.isBackground = false,
    this.isMuted = false,
  });

  final bool isPlaying;
  final String tabId;
  final String title;
  final String artist;
  final bool isBackground;
  final bool isMuted;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BackgroundMediaState &&
        isPlaying == other.isPlaying &&
        tabId == other.tabId &&
        title == other.title &&
        artist == other.artist &&
        isBackground == other.isBackground &&
        isMuted == other.isMuted;
  }

  @override
  int get hashCode =>
      Object.hash(isPlaying, tabId, title, artist, isBackground, isMuted);
}

/// Pure-Dart salted iterated SHA-256 hasher for Space Lock PINs.
/// Format: `sha256$<32-hex-salt>$<64-hex-digest>`
/// Supports transparent verification of legacy plaintext PINs for seamless migration.
class SpacePinHasher {
  static const String _prefix = 'sha256\$';
  static const int _iterations = 1000;

  static const List<int> _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static bool isHashed(String stored) => stored.startsWith(_prefix);

  static String hashPin(String pin) {
    final rng = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final saltHex = _toHex(saltBytes);
    final digest = _stretchedDigest(saltHex, pin);
    return '$_prefix$saltHex\$$digest';
  }

  static bool verify(String candidatePin, String stored) {
    if (stored.isEmpty) return false;
    if (!isHashed(stored)) {
      return _constantTimeEquals(candidatePin, stored);
    }
    final parts = stored.split('\$');
    if (parts.length != 3 || parts[0] != 'sha256') return false;
    final expected = _stretchedDigest(parts[1], candidatePin);
    return _constantTimeEquals(expected, parts[2]);
  }

  static String _stretchedDigest(String saltHex, String pin) {
    var acc = utf8.encode('$saltHex:$pin');
    for (var i = 0; i < _iterations; i++) {
      acc = _sha256(acc);
    }
    return _toHex(acc);
  }

  static bool _constantTimeEquals(String a, String b) {
    final aUnits = a.codeUnits;
    final bUnits = b.codeUnits;
    var diff = aUnits.length ^ bUnits.length;
    final len = aUnits.length < bUnits.length ? aUnits.length : bUnits.length;
    for (var i = 0; i < len; i++) {
      diff |= aUnits[i] ^ bUnits[i];
    }
    return diff == 0;
  }

  static String _toHex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xFFFFFFFF;

  static Uint8List _sha256(List<int> input) {
    final msgLen = input.length;
    final bitLen = msgLen * 8;
    final paddedLen = ((msgLen + 9 + 63) ~/ 64) * 64;
    final data = Uint8List(paddedLen);
    data.setRange(0, msgLen, input);
    data[msgLen] = 0x80;
    final bd = ByteData.view(data.buffer);
    bd.setUint32(paddedLen - 8, (bitLen ~/ 0x100000000) & 0xFFFFFFFF);
    bd.setUint32(paddedLen - 4, bitLen & 0xFFFFFFFF);

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final w = Uint32List(64);
    for (var offset = 0; offset < paddedLen; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xFFFFFFFF;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xFFFFFFFF;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
      h5 = (h5 + f) & 0xFFFFFFFF;
      h6 = (h6 + g) & 0xFFFFFFFF;
      h7 = (h7 + h) & 0xFFFFFFFF;
    }

    final out = Uint8List(32);
    final outBd = ByteData.view(out.buffer);
    outBd.setUint32(0, h0);
    outBd.setUint32(4, h1);
    outBd.setUint32(8, h2);
    outBd.setUint32(12, h3);
    outBd.setUint32(16, h4);
    outBd.setUint32(20, h5);
    outBd.setUint32(24, h6);
    outBd.setUint32(28, h7);
    return out;
  }
}

