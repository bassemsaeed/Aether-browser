import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/url_parser.dart';
import '../../domain/models/download_task.dart';
import '../../domain/models/media_info.dart';
import '../../providers/download_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/cadence_artwork.dart';
import '../download/media_inspect_sheet.dart';

class DownloadScreen extends ConsumerStatefulWidget {
  const DownloadScreen({super.key});

  @override
  ConsumerState<DownloadScreen> createState() => _DownloadScreenState();
}

class _DownloadScreenState extends ConsumerState<DownloadScreen> {
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  ParsedInput _parsed = const ParsedInput(raw: '', type: MediaSourceType.searchQuery);

  static const _moods = [
    ('Lo-Fi Beats', Color(0xFF3E4C5E), 'lofi hip hop beats'),
    ('Night Drive', Color(0xFF5A3342), 'synthwave night drive music'),
    ('Hip-Hop', Color(0xFF6B4423), 'best hip hop tracks'),
    ('Electronic', Color(0xFF28595C), 'electronic deep house music'),
    ('Indie', Color(0xFF4A5942), 'indie alternative songs'),
    ('Jazz', Color(0xFF5E4A2A), 'chill jazz instrumental'),
    ('Acoustic', Color(0xFF63423C), 'acoustic chill songs'),
    ('Focus', Color(0xFF3B3F52), 'instrumental focus music'),
  ];

  @override
  void initState() {
    super.initState();
    _inputController.addListener(() {
      final next = UrlParser.classify(_inputController.text);
      if (next.type != _parsed.type || next.raw != _parsed.raw) {
        setState(() => _parsed = next);
      }
    });
  }

  @override
  void dispose() {
    _inputController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _submit([String? overrideText]) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty) return;
    _focusNode.unfocus();
    ref.read(settingsProvider.notifier).hapticLight();

    final info = await ref.read(searchProvider.notifier).submitInput(text);
    if (!mounted) return;
    if (info != null) {
      final queued = await showMediaInspectSheet(context, info);
      if (queued == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(info.isPlaylist ? 'Playlist queued' : 'Queued "${info.title}"'),
            action: SnackBarAction(
              label: 'Queue',
              onPressed: () => context.push('/download/queue'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    _inputController.text = text;
    _inputController.selection = TextSelection.collapsed(offset: text.length);
    await _submit(text);
  }

  Future<void> _inspectEntry(MediaEntry entry) async {
    ref.read(settingsProvider.notifier).hapticSelection();
    final info = await ref.read(searchProvider.notifier).inspectUrl(entry.url);
    if (!mounted) return;
    if (info != null) {
      final queued = await showMediaInspectSheet(context, info);
      if (queued == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Queued "${info.title}"'),
            action: SnackBarAction(
              label: 'Queue',
              onPressed: () => context.push('/download/queue'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _quickDownloadEntry(MediaEntry entry) async {
    ref.read(settingsProvider.notifier).hapticLight();
    final settings = ref.read(settingsProvider);
    final preset = AudioFormatOption.fromFormat(
      settings.defaultFormat,
      settings.defaultBitrateKbps,
    );
    await ref.read(downloadProvider.notifier).enqueueMedia(
          url: entry.url,
          title: sanitizeTitleForDisplay(entry.title),
          artist: entry.artist,
          album: entry.album,
          thumbnailUrl: entry.thumbnailUrl,
          sourceId: entry.id,
          durationSeconds: entry.durationSeconds,
          formatOption: preset,
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Downloading "${entry.title}"'),
          action: SnackBarAction(
            label: 'Queue',
            onPressed: () => context.push('/download/queue'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final search = ref.watch(searchProvider);
    final dlState = ref.watch(downloadProvider);
    final hasPlayer = ref.watch(playerProvider.select((p) => p.hasTrack));

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            // Header
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 12),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Search',
                        style: context.text.headlineMedium?.copyWith(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.9,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Badge(
                        isLabelVisible: dlState.pendingBadgeCount > 0,
                        backgroundColor: t.accent,
                        label: Text('${dlState.pendingBadgeCount}'),
                        child: Icon(
                          LucideIcons.arrowDownToLine,
                          size: 21,
                          color: dlState.pendingBadgeCount > 0 ? t.accent : t.ink,
                        ),
                      ),
                      tooltip: 'Downloads',
                      onPressed: () => context.push('/download/queue'),
                    ),
                  ],
                ),
              ),
            ),

            // Sleek pill search/URL bar
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Container(
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: t.hairline),
                  ),
                  child: TextField(
                    controller: _inputController,
                    focusNode: _focusNode,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _submit(),
                    style: context.text.bodyLarge?.copyWith(fontSize: 15),
                    decoration: InputDecoration(
                      hintText: 'Songs, artists, or YouTube link',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      fillColor: Colors.transparent,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                      prefixIcon: Icon(
                        _parsed.isUrl ? LucideIcons.link2 : LucideIcons.search,
                        size: 19,
                        color: _parsed.isUrl ? t.accent : t.inkMuted,
                      ),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_inputController.text.isEmpty)
                            IconButton(
                              icon: Icon(LucideIcons.clipboardPaste, size: 18, color: t.inkMuted),
                              tooltip: 'Paste link',
                              onPressed: _pasteFromClipboard,
                            )
                          else ...[
                            IconButton(
                              icon: Icon(LucideIcons.x, size: 18, color: t.inkMuted),
                              onPressed: () {
                                _inputController.clear();
                                ref.read(searchProvider.notifier).clear();
                              },
                            ),
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: IconButton.filled(
                                style: IconButton.styleFrom(
                                  backgroundColor: t.accent,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(34, 34),
                                ),
                                icon: const Icon(LucideIcons.arrowRight, size: 16),
                                onPressed: () => _submit(),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Active download mini bar
            if (dlState.pendingBadgeCount > 0)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Material(
                    color: t.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => context.push('/download/queue'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: t.accent,
                                value: dlState.activeTasks.isNotEmpty &&
                                        dlState.activeTasks.first.progress > 0
                                    ? dlState.activeTasks.first.progress / 100.0
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                dlState.activeTasks.isNotEmpty
                                    ? dlState.activeTasks.first.title
                                    : '${dlState.pendingBadgeCount} downloading',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.titleSmall?.copyWith(fontSize: 13.5),
                              ),
                            ),
                            Text(
                              '${dlState.pendingBadgeCount}',
                              style: t.monoStyle.copyWith(
                                color: t.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(LucideIcons.chevronRight, size: 16, color: t.accent),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            if (search.loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              )
            else if (search.error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.wifiOff, size: 36, color: t.inkMuted),
                        const SizedBox(height: 12),
                        Text(
                          search.error!,
                          textAlign: TextAlign.center,
                          style: context.text.bodyMedium,
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => _submit(),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (search.results.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, hasPlayer ? 104 : 28),
                sliver: SliverList.builder(
                  itemCount: search.results.length,
                  itemBuilder: (context, index) {
                    final entry = search.results[index];
                    final isQueued = dlState.tasks.any(
                      (task) => task.sourceId == entry.id && !task.phase.isFinished,
                    );
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _inspectEntry(entry),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Row(
                          children: [
                            CadenceArtwork(
                              remoteUrl: entry.thumbnailUrl,
                              size: 60,
                              borderRadius: 10,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.titleSmall?.copyWith(fontSize: 14.2),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    [
                                      entry.artist,
                                      if (entry.durationSeconds > 0)
                                        formatDurationSeconds(entry.durationSeconds),
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodyMedium?.copyWith(fontSize: 12.2),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton.filledTonal(
                              style: IconButton.styleFrom(
                                backgroundColor: isQueued ? t.accentSoft : t.surfaceElevated,
                                foregroundColor: isQueued ? t.accent : t.ink,
                                minimumSize: const Size(38, 38),
                              ),
                              icon: isQueued
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: t.accent,
                                      ),
                                    )
                                  : const Icon(LucideIcons.arrowDownToLine, size: 17),
                              onPressed: isQueued ? null : () => _quickDownloadEntry(entry),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              )
            // Bold visual browse mood grid (zero explanatory paragraphs!)
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, hasPlayer ? 104 : 28),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.85,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final mood = _moods[i];
                      return Material(
                        color: mood.$2,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            _inputController.text = mood.$1;
                            _submit(mood.$3);
                          },
                          child: Stack(
                            children: [
                              Positioned(
                                right: -14,
                                bottom: -16,
                                child: Icon(
                                  LucideIcons.disc3,
                                  size: 74,
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(14),
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: Text(
                                    mood.$1,
                                    style: context.text.titleMedium?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                    childCount: _moods.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
