import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/app_settings.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/cadence_artwork.dart';

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final settings = ref.watch(settingsProvider);
    final track = player.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final t = context.tokens;
    final isFloating = settings.miniPlayerStyle == MiniPlayerStyle.floating;
    final accent = (settings.accentSource == AccentSourceMode.albumArt && player.dominantColor != null)
        ? player.dominantColor!
        : t.accent;

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -300) {
          ref.read(settingsProvider.notifier).hapticLight();
          ref.read(playerProvider.notifier).skipNext();
        } else if (v > 300) {
          ref.read(settingsProvider.notifier).hapticLight();
          ref.read(playerProvider.notifier).skipPrevious();
        }
      },
      onVerticalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v > 420) {
          ref.read(settingsProvider.notifier).hapticLight();
          ref.read(playerProvider.notifier).dismissMiniPlayer();
        } else if (v < -250) {
          context.push('/player');
        }
      },
      onTap: () {
        ref.read(settingsProvider.notifier).hapticSelection();
        context.push('/player');
      },
      child: Padding(
        padding: isFloating
            ? const EdgeInsets.fromLTRB(12, 0, 12, 8)
            : EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: isFloating ? BorderRadius.circular(18) : BorderRadius.zero,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              decoration: BoxDecoration(
                color: Color.lerp(t.surface, accent, 0.08)!.withValues(alpha: 0.90),
                borderRadius: isFloating ? BorderRadius.circular(18) : BorderRadius.zero,
                border: isFloating
                    ? Border.all(color: t.hairline)
                    : Border(top: BorderSide(color: t.hairline)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 9, 8, 8),
                    child: Row(
                      children: [
                        CadenceArtwork(
                          localPath: track.artworkPath,
                          remoteUrl: track.artworkUrl,
                          size: 44,
                          borderRadius: t.artworkRadius,
                          heroTag: 'active-track-artwork',
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.titleSmall?.copyWith(fontSize: 13.8),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                track.displayArtist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.bodyMedium?.copyWith(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            ref.read(settingsProvider.notifier).hapticLight();
                            ref.read(playerProvider.notifier).togglePlayPause();
                          },
                          icon: player.isBuffering
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: accent,
                                  ),
                                )
                              : AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 160),
                                  transitionBuilder: (child, anim) =>
                                      ScaleTransition(scale: anim, child: child),
                                  child: Icon(
                                    player.isPlaying ? LucideIcons.pause : LucideIcons.play,
                                    key: ValueKey(player.isPlaying),
                                    size: 20,
                                    color: t.ink,
                                  ),
                                ),
                          tooltip: player.isPlaying ? 'Pause' : 'Play',
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            ref.read(settingsProvider.notifier).hapticSelection();
                            ref.read(playerProvider.notifier).skipNext();
                          },
                          icon: Icon(LucideIcons.skipForward, size: 19, color: t.inkMuted),
                          tooltip: 'Next track',
                        ),
                      ],
                    ),
                  ),
                  // Precision hairline progress track
                  SizedBox(
                    height: 2.2,
                    width: double.infinity,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: player.progress.clamp(0.0, 1.0),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          color: accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
