import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/track.dart';
import '../../providers/settings_provider.dart';
import 'cadence_artwork.dart';
import 'equalizer_bars.dart';

class TrackTile extends ConsumerWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.isActive = false,
    this.isPlaying = false,
    this.onMore,
    this.onToggleFavorite,
    this.trailing,
    this.showIndex,
  });

  final Track track;
  final VoidCallback onTap;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback? onMore;
  final VoidCallback? onToggleFavorite;
  final Widget? trailing;
  final int? showIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final settings = ref.watch(settingsProvider);

    return Material(
      color: isActive ? t.accentSoft.withValues(alpha: 0.45) : Colors.transparent,
      borderRadius: BorderRadius.circular(t.artworkRadius + 2),
      child: InkWell(
        onTap: () {
          ref.read(settingsProvider.notifier).hapticSelection();
          onTap();
        },
        borderRadius: BorderRadius.circular(t.artworkRadius + 2),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              if (showIndex != null)
                SizedBox(
                  width: 28,
                  child: isActive
                      ? Center(
                          child: EqualizerBars(
                            playing: isPlaying,
                            color: t.accent,
                            size: 14,
                            reduceMotion: settings.reduceMotion,
                          ),
                        )
                      : Text(
                          '${showIndex! + 1}',
                          style: t.monoStyle.copyWith(fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                )
              else
                Stack(
                  alignment: Alignment.center,
                  children: [
                    CadenceArtwork(
                      localPath: track.artworkPath,
                      remoteUrl: track.artworkUrl,
                      size: 50,
                      borderRadius: t.artworkRadius,
                    ),
                    if (isActive)
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.48),
                          borderRadius: BorderRadius.circular(t.artworkRadius),
                        ),
                        child: Center(
                          child: EqualizerBars(
                            playing: isPlaying,
                            color: Colors.white,
                            size: 16,
                            reduceMotion: settings.reduceMotion,
                          ),
                        ),
                      ),
                  ],
                ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall?.copyWith(
                        fontSize: 14.5,
                        color: isActive ? t.accent : t.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.displayArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(fontSize: 12.8),
                    ),
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else ...[
                if (track.durationMs > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      formatDuration(track.duration),
                      style: t.monoStyle.copyWith(fontSize: 11.5),
                    ),
                  ),
                if (onMore != null)
                  IconButton(
                    icon: Icon(LucideIcons.ellipsisVertical, size: 18, color: t.inkMuted),
                    onPressed: onMore,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'More options',
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
