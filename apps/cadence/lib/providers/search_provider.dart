import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/utils/url_parser.dart';
import '../domain/models/media_info.dart';
import 'core_providers.dart';
import 'settings_provider.dart';

class SearchState {
  const SearchState({
    this.query = '',
    this.results = const [],
    this.loading = false,
    this.error,
    this.hasSearched = false,
  });

  final String query;
  final List<MediaEntry> results;
  final bool loading;
  final String? error;
  final bool hasSearched;

  SearchState copyWith({
    String? query,
    List<MediaEntry>? results,
    bool? loading,
    String? error,
    bool clearError = false,
    bool? hasSearched,
  }) {
    return SearchState(
      query: query ?? this.query,
      results: results ?? this.results,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
      hasSearched: hasSearched ?? this.hasSearched,
    );
  }
}

class SearchNotifier extends Notifier<SearchState> {
  int _activeRequestId = 0;

  @override
  SearchState build() => const SearchState();

  Future<MediaInfo?> submitInput(String rawInput) async {
    final parsed = UrlParser.classify(rawInput);
    if (rawInput.trim().isEmpty) return null;

    final settings = ref.read(settingsProvider);
    final ytdlp = ref.read(ytDlpServiceProvider);
    final requestId = ++_activeRequestId;

    if (parsed.isUrl && parsed.extractedUrl != null) {
      state = state.copyWith(query: rawInput.trim(), loading: true, clearError: true);
      try {
        final normalized = UrlParser.normalizeYouTubeUrl(parsed.extractedUrl!);
        final info = await ytdlp.fetchInfo(
          normalized,
          cookiesPath: settings.cookiesFilePath,
          proxy: settings.proxyUrl.isEmpty ? null : settings.proxyUrl,
        );
        if (requestId != _activeRequestId) return null;
        state = state.copyWith(loading: false);
        return info;
      } catch (e) {
        if (requestId != _activeRequestId) return null;
        state = state.copyWith(loading: false, error: e.toString());
        return null;
      }
    }

    // Perform fast yt-dlp search without needing any API key.
    state = state.copyWith(
      query: rawInput.trim(),
      loading: true,
      hasSearched: true,
      clearError: true,
    );
    try {
      final results = await ytdlp.search(
        rawInput.trim(),
        limit: 16,
        cookiesPath: settings.cookiesFilePath,
        proxy: settings.proxyUrl.isEmpty ? null : settings.proxyUrl,
      );
      if (requestId != _activeRequestId) return null;
      state = state.copyWith(results: results, loading: false);
    } catch (e) {
      if (requestId != _activeRequestId) return null;
      state = state.copyWith(loading: false, error: e.toString(), results: const []);
    }
    return null;
  }

  Future<MediaInfo?> inspectUrl(String url) async {
    final settings = ref.read(settingsProvider);
    final ytdlp = ref.read(ytDlpServiceProvider);
    state = state.copyWith(loading: true, clearError: true);
    try {
      final info = await ytdlp.fetchInfo(
        url,
        cookiesPath: settings.cookiesFilePath,
        proxy: settings.proxyUrl.isEmpty ? null : settings.proxyUrl,
      );
      state = state.copyWith(loading: false);
      return info;
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
      return null;
    }
  }

  void clear() {
    _activeRequestId++;
    state = const SearchState();
  }
}

final searchProvider = NotifierProvider<SearchNotifier, SearchState>(SearchNotifier.new);
