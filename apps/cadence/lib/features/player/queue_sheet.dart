import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/cadence_artwork.dart';
import '../../shared/widgets/equalizer_bars.dart';

Future<void> showQueueSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _QueueSheet(),
  );
}

class _QueueSheet extends ConsumerWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final player = ref.watch(playerProvider);
    final settings = ref.watch(settingsProvider);
    final queue = player.queue;

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Up next', style: context.text.titleLarge),
                        Text(
                          '${queue.length} ${queue.length == 1 ? 'track' : 'tracks'} in queue',
                          style: context.text.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  if (queue.length > 1)
                    TextButton(
                      onPressed: () {
                        ref.read(settingsProvider.notifier).hapticLight();
                        ref.read(playerProvider.notifier).toggleShuffle();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: player.shuffleEnabled ? t.accent : t.inkMuted,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.shuffle, size: 15),
                          SizedBox(width: 6),
                          Text('Shuffle'),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: queue.isEmpty
                  ? Center(
                      child: Text('Your queue is empty', style: context.text.bodyMedium),
                    )
                  : ReorderableListView.builder(
                      scrollController: scrollController,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: queue.length,
                      onReorderItem: (oldIdx, newIdx) {
                        ref.read(settingsProvider.notifier).hapticSelection();
                        ref.read(playerProvider.notifier).reorderQueue(oldIdx, newIdx);
                      },
                      itemBuilder: (context, index) {
                        final track = queue[index];
                        final active = index == player.currentIndex;
                        return Dismissible(
                          key: ValueKey('${track.id}-$index'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 22),
                            color: context.colors.error.withValues(alpha: 0.16),
                            child: Icon(LucideIcons.trash2, size: 18, color: context.colors.error),
                          ),
                          onDismissed: (_) {
                            ref.read(playerProvider.notifier).removeFromQueue(index);
                          },
                          child: ListTile(
                            contentPadding: const EdgeInsets.fromLTRB(16, 2, 10, 2),
                            selected: active,
                            selectedTileColor: t.accentSoft.withValues(alpha: 0.35),
                            leading: Stack(
                              alignment: Alignment.center,
                              children: [
                                CadenceArtwork(
                                  localPath: track.artworkPath,
                                  remoteUrl: track.artworkUrl,
                                  size: 46,
                                ),
                                if (active)
                                  Container(
                                    width: 46,
                                    height: 46,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.48),
                                      borderRadius: BorderRadius.circular(t.artworkRadius),
                                    ),
                                    child: Center(
                                      child: EqualizerBars(
                                        playing: player.isPlaying,
                                        color: Colors.white,
                                        size: 15,
                                        reduceMotion: settings.reduceMotion,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            title: Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.titleSmall?.copyWith(
                                color: active ? t.accent : t.ink,
                              ),
                            ),
                            subtitle: Text(
                              '${track.displayArtist}${track.durationMs > 0 ? ' · ${formatDuration(track.duration)}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.bodyMedium?.copyWith(fontSize: 12),
                            ),
                            trailing: ReorderableDragStartListener(
                              index: index,
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Icon(LucideIcons.gripVertical, size: 18, color: t.inkMuted),
                              ),
                            ),
                            onTap: () {
                              ref.read(settingsProvider.notifier).hapticSelection();
                              ref.read(playerProvider.notifier).jumpToQueueIndex(index);
                            },
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
