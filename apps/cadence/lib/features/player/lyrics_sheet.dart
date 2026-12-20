import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/lyrics_data.dart';
import '../../domain/models/track.dart';
import '../../providers/core_providers.dart';
import '../../providers/player_provider.dart';

Future<void> showLyricsSheet(BuildContext context, Track track) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _LyricsSheet(track: track),
  );
}

class _LyricsSheet extends ConsumerStatefulWidget {
  const _LyricsSheet({required this.track});

  final Track track;

  @override
  ConsumerState<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends ConsumerState<_LyricsSheet> {
  final CancelToken _cancelToken = CancelToken();
  final ScrollController _scrollController = ScrollController();
  LyricsData? _lyrics;
  bool _loading = true;
  int _lastActiveLine = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await ref
        .read(lyricsServiceProvider)
        .fetchLyrics(widget.track, cancelToken: _cancelToken);
    if (!mounted) return;
    setState(() {
      _lyrics = res;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _cancelToken.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final position = ref.watch(playerProvider.select((p) => p.position));

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, sheetController) {
        final data = _lyrics;
        Widget body;
        if (_loading) {
          body = Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(strokeWidth: 2, color: t.accent),
                const SizedBox(height: 14),
                Text('Searching lyrics...', style: context.text.bodyMedium),
              ],
            ),
          );
        } else if (data == null || !data.hasAny) {
          body = Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.alignLeft, size: 32, color: t.inkMuted),
                  const SizedBox(height: 12),
                  Text('No lyrics found', style: context.text.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'We looked up "${widget.track.title}" via LRCLIB but no matching lyrics were available.',
                    style: context.text.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        } else if (data.hasSynced) {
          final activeIdx = data.activeLineIndex(position);
          if (activeIdx != _lastActiveLine && activeIdx >= 0) {
            _lastActiveLine = activeIdx;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!_scrollController.hasClients) return;
              final target = (activeIdx * 54.0 - 160).clamp(
                0.0,
                _scrollController.position.maxScrollExtent,
              );
              _scrollController.animateTo(
                target,
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
              );
            });
          }
          body = ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
            itemCount: data.syncedLines.length,
            itemBuilder: (context, i) {
              final line = data.syncedLines[i];
              final isActive = i == activeIdx;
              final isPast = i < activeIdx;
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => ref.read(playerProvider.notifier).seek(line.timestamp),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 240),
                    style: context.text.titleLarge!.copyWith(
                      fontSize: isActive ? 22 : 18,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive
                          ? t.ink
                          : (isPast
                              ? t.inkMuted.withValues(alpha: 0.55)
                              : t.inkMuted.withValues(alpha: 0.72)),
                      height: 1.35,
                    ),
                    child: Text(line.text),
                  ),
                ),
              );
            },
          );
        } else {
          body = SingleChildScrollView(
            controller: sheetController,
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
            child: Text(
              data.plainLyrics ?? '',
              style: context.text.bodyLarge?.copyWith(fontSize: 17, height: 1.7),
            ),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Lyrics', style: context.text.titleLarge),
                        Text(
                          '${widget.track.title} · ${widget.track.displayArtist}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  if (data != null && data.hasAny)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: t.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        data.hasSynced ? 'SYNCED' : 'PLAIN',
                        style: t.monoStyle.copyWith(fontSize: 10),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}
