import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/cadence_artwork.dart';
import '../../shared/widgets/track_options_sheet.dart';
import '../../shared/widgets/track_tile.dart';

class CollectionDetailScreen extends ConsumerWidget {
  const CollectionDetailScreen({
    super.key,
    required this.type,
    required this.name,
  });

  final String type; // 'album' or 'artist'
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final lib = ref.watch(libraryProvider);
    final player = ref.watch(playerProvider);
    final tracks = (type == 'artist' ? lib.artistsGrouped[name] : lib.albumsGrouped[name]) ?? const [];
    final lead = tracks.isNotEmpty ? tracks.first : null;
    final totalMs = tracks.fold<int>(0, (s, tr) => s + tr.durationMs);

    return Scaffold(
      appBar: AppBar(),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
              child: Column(
                children: [
                  CadenceArtwork(
                    localPath: lead?.artworkPath,
                    remoteUrl: lead?.artworkUrl,
                    size: 164,
                    borderRadius: type == 'artist' ? 82 : t.cardRadius + 4,
                    iconSize: 48,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    name,
                    style: context.text.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${type.toUpperCase()} · ${tracks.length} ${tracks.length == 1 ? 'TRACK' : 'TRACKS'}${totalMs > 0 ? ' · ${formatDuration(Duration(milliseconds: totalMs))}' : ''}',
                    style: t.monoStyle.copyWith(fontSize: 10.5, letterSpacing: 0.7),
                  ),
                  if (tracks.isNotEmpty) ...[
                    const SizedBox(height: 16),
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
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(6, 0, 6, player.hasTrack ? 104 : 32),
            sliver: SliverList.builder(
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                final active = player.currentTrack?.id == track.id;
                return TrackTile(
                  track: track,
                  showIndex: type == 'album' ? index : null,
                  isActive: active,
                  isPlaying: active && player.isPlaying,
                  onTap: () => ref.read(playerProvider.notifier).playQueue(tracks, initialIndex: index),
                  onMore: () => showTrackOptionsSheet(context, track: track),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
