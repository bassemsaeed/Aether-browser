import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/add_to_playlist_sheet.dart';
import '../../shared/widgets/cadence_artwork.dart';
import '../../shared/widgets/empty_state_view.dart';
import '../../shared/widgets/track_options_sheet.dart';
import '../../shared/widgets/track_tile.dart';

class PlaylistDetailScreen extends ConsumerWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final lib = ref.watch(libraryProvider);
    final playlist = lib.playlists.where((p) => p.id == playlistId).firstOrNull;
    final tracksAsync = ref.watch(playlistTracksProvider(playlistId));
    final player = ref.watch(playerProvider);

    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyStateView(
          icon: LucideIcons.listMusic,
          title: 'Playlist not found',
          subtitle: 'This playlist may have been deleted.',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(LucideIcons.ellipsisVertical, size: 20),
            onSelected: (value) async {
              if (value == 'rename') {
                final next = await showCreatePlaylistDialog(
                  context,
                  title: 'Rename playlist',
                  initialName: playlist.name,
                  confirmLabel: 'Save',
                );
                if (next != null && next.isNotEmpty) {
                  await ref.read(libraryProvider.notifier).renamePlaylist(playlist.id, next);
                }
              } else if (value == 'delete') {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete playlist?'),
                    content: Text('Delete "${playlist.name}"? Your audio files will be kept.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: ctx.colors.error),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  await ref.read(libraryProvider.notifier).deletePlaylist(playlist.id);
                  if (context.mounted) context.pop();
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename playlist')),
              PopupMenuItem(value: 'delete', child: Text('Delete playlist')),
            ],
          ),
        ],
      ),
      body: tracksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (e, _) => Center(child: Text('Error loading playlist: $e')),
        data: (tracks) {
          final totalMs = tracks.fold<int>(0, (s, tr) => s + tr.durationMs);
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
                  child: Column(
                    children: [
                      PlaylistMosaicArtwork(
                        paths: playlist.previewArtworkPaths,
                        size: 168,
                        borderRadius: t.cardRadius + 4,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        playlist.name,
                        style: context.text.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}${totalMs > 0 ? ' · ${formatDuration(Duration(milliseconds: totalMs))}' : ''}',
                        style: t.monoStyle.copyWith(fontSize: 11.5),
                      ),
                      const SizedBox(height: 16),
                      if (tracks.isNotEmpty)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: () {
                                ref.read(settingsProvider.notifier).hapticLight();
                                ref.read(playerProvider.notifier).playQueue(tracks);
                              },
                              icon: const Icon(LucideIcons.play, size: 16),
                              label: const Text('Play'),
                            ),
                            const SizedBox(width: 12),
                            OutlinedButton.icon(
                              onPressed: () {
                                ref.read(settingsProvider.notifier).hapticLight();
                                final copy = [...tracks]..shuffle();
                                ref.read(playerProvider.notifier).playQueue(copy);
                              },
                              icon: const Icon(LucideIcons.shuffle, size: 16),
                              label: const Text('Shuffle'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              if (tracks.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyStateView(
                    icon: LucideIcons.music2,
                    title: 'Empty playlist',
                    subtitle: 'Open options on any track in your library to add it here.',
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(6, 0, 6, player.hasTrack ? 104 : 32),
                  sliver: SliverReorderableList(
                    itemCount: tracks.length,
                    onReorderItem: (oldIndex, newIndex) async {
                      final copy = [...tracks];
                      final moved = copy.removeAt(oldIndex);
                      copy.insert(newIndex.clamp(0, copy.length), moved);
                      await ref
                          .read(libraryProvider.notifier)
                          .reorderPlaylistTracks(playlist.id, copy.map((e) => e.id).toList());
                    },
                    itemBuilder: (context, index) {
                      final track = tracks[index];
                      final active = player.currentTrack?.id == track.id;
                      return ReorderableDelayedDragStartListener(
                        key: ValueKey(track.id),
                        index: index,
                        child: TrackTile(
                          track: track,
                          showIndex: index,
                          isActive: active,
                          isPlaying: active && player.isPlaying,
                          onTap: () => ref
                              .read(playerProvider.notifier)
                              .playQueue(tracks, initialIndex: index),
                          onMore: () => showTrackOptionsSheet(
                            context,
                            track: track,
                            removeFromPlaylistId: playlist.id,
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
