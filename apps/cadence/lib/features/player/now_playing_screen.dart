import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/app_settings.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/cadence_artwork.dart';
import '../../shared/widgets/track_options_sheet.dart';
import '../../shared/widgets/waveform_scrubber.dart';
import 'lyrics_sheet.dart';
import 'queue_sheet.dart';

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _vinylController;

  @override
  void initState() {
    super.initState();
    _vinylController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 22),
    );
  }

  @override
  void dispose() {
    _vinylController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final settings = ref.watch(settingsProvider);
    final t = context.tokens;
    final track = player.currentTrack;

    if (track == null) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(LucideIcons.chevronDown),
            onPressed: () => context.pop(),
          ),
        ),
        body: Center(
          child: Text('Nothing playing right now', style: context.text.bodyMedium),
        ),
      );
    }

    final shouldSpin = settings.artworkMotion == ArtworkMotionStyle.vinyl &&
        player.isPlaying &&
        !settings.reduceMotion;
    if (shouldSpin && !_vinylController.isAnimating) {
      _vinylController.repeat();
    } else if (!shouldSpin && _vinylController.isAnimating) {
      _vinylController.stop();
    }

    final accent = (settings.accentSource == AccentSourceMode.albumArt && player.dominantColor != null)
        ? player.dominantColor!
        : t.accent;

    final ambientBg = context.isDark
        ? Color.lerp(t.canvas, accent, 0.22)!
        : Color.lerp(t.canvas, accent, 0.11)!;

    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 650) {
          context.pop();
        }
      },
      child: Scaffold(
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.55, 1.0],
              colors: [ambientBg, t.canvas, t.canvas],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  // Top bar
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 10),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(LucideIcons.chevronDown, size: 26),
                          onPressed: () => context.pop(),
                          tooltip: 'Collapse player',
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                'NOW PLAYING',
                                style: t.monoStyle.copyWith(
                                  fontSize: 10,
                                  letterSpacing: 1.6,
                                  fontWeight: FontWeight.w600,
                                  color: t.inkMuted,
                                ),
                              ),
                              if (track.album.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    track.album,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodyMedium?.copyWith(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.ellipsis, size: 22),
                          onPressed: () => showTrackOptionsSheet(context, track: track),
                          tooltip: 'Track options',
                        ),
                      ],
                    ),
                  ),

                  // Expressive Artwork stage
                  Expanded(
                    child: Center(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final artSize = math.min(constraints.maxWidth, constraints.maxHeight) * 0.92;
                          final isVinyl = settings.artworkMotion == ArtworkMotionStyle.vinyl;
                          final scale = (settings.artworkMotion == ArtworkMotionStyle.breathe &&
                                  !settings.reduceMotion)
                              ? (player.isPlaying ? 1.0 : 0.91)
                              : 1.0;

                          Widget art = AnimatedScale(
                            scale: scale,
                            duration: const Duration(milliseconds: 340),
                            curve: Curves.easeOutBack,
                            child: Container(
                              decoration: BoxDecoration(
                                shape: isVinyl ? BoxShape.circle : BoxShape.rectangle,
                                borderRadius: isVinyl
                                    ? null
                                    : BorderRadius.circular(t.cardRadius + 8),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: context.isDark ? 0.48 : 0.18,
                                    ),
                                    blurRadius: player.isPlaying ? 42 : 24,
                                    offset: const Offset(0, 20),
                                  ),
                                  if (player.isPlaying)
                                    BoxShadow(
                                      color: accent.withValues(alpha: context.isDark ? 0.22 : 0.12),
                                      blurRadius: 48,
                                      spreadRadius: -8,
                                    ),
                                ],
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  CadenceArtwork(
                                    localPath: track.artworkPath,
                                    remoteUrl: track.artworkUrl,
                                    size: artSize,
                                    borderRadius: isVinyl ? artSize / 2 : t.cardRadius + 8,
                                    heroTag: 'active-track-artwork',
                                    iconSize: 64,
                                  ),
                                  if (isVinyl)
                                    Container(
                                      width: artSize * 0.18,
                                      height: artSize * 0.18,
                                      decoration: BoxDecoration(
                                        color: t.canvas,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white.withValues(alpha: 0.14),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );

                          if (isVinyl) {
                            art = RotationTransition(
                              turns: _vinylController,
                              child: art,
                            );
                          }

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
                            child: art,
                          );
                        },
                      ),
                    ),
                  ),

                  const SizedBox(height: 22),

                  // Title, artist, favorite
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.headlineSmall?.copyWith(fontSize: 23),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    track.displayArtist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodyLarge?.copyWith(
                                      color: t.inkMuted,
                                      fontSize: 15.5,
                                    ),
                                  ),
                                ),
                                if (settings.showQualityBadges && track.qualityBadge.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: t.surfaceElevated,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: t.hairline),
                                    ),
                                    child: Text(
                                      track.qualityBadge,
                                      style: t.monoStyle.copyWith(fontSize: 9.5),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: () {
                          ref.read(settingsProvider.notifier).hapticLight();
                          ref.read(libraryProvider.notifier).toggleFavorite(track.id);
                        },
                        icon: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          transitionBuilder: (child, anim) =>
                              ScaleTransition(scale: anim, child: child),
                          child: Icon(
                            track.isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            key: ValueKey(track.isFavorite),
                            color: track.isFavorite ? accent : t.inkMuted,
                            size: 25,
                          ),
                        ),
                        tooltip: 'Favorite',
                      ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  // Tactile waveform scrubber
                  WaveformScrubber(
                    position: player.position,
                    duration: player.duration,
                    buffered: player.bufferedPosition,
                    accentColor: accent,
                    onDragStart: () => ref.read(settingsProvider.notifier).hapticSelection(),
                    onSeek: (pos) => ref.read(playerProvider.notifier).seek(pos),
                  ),

                  const SizedBox(height: 16),

                  // Transport controls
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _ToggleControl(
                        icon: LucideIcons.shuffle,
                        active: player.shuffleEnabled,
                        accent: accent,
                        tooltip: 'Shuffle',
                        onTap: () {
                          ref.read(settingsProvider.notifier).hapticLight();
                          ref.read(playerProvider.notifier).toggleShuffle();
                        },
                      ),
                      IconButton(
                        iconSize: 32,
                        icon: Icon(LucideIcons.skipBack, color: t.ink),
                        onPressed: () {
                          ref.read(settingsProvider.notifier).hapticLight();
                          ref.read(playerProvider.notifier).skipPrevious();
                        },
                        tooltip: 'Previous',
                      ),
                      GestureDetector(
                        onTap: () {
                          ref.read(settingsProvider.notifier).hapticLight();
                          ref.read(playerProvider.notifier).togglePlayPause();
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(player.isPlaying ? 24 : 36),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(alpha: 0.36),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Center(
                            child: player.isBuffering
                                ? const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  )
                                : AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 160),
                                    transitionBuilder: (child, anim) =>
                                        ScaleTransition(scale: anim, child: child),
                                    child: Icon(
                                      player.isPlaying ? LucideIcons.pause : LucideIcons.play,
                                      key: ValueKey(player.isPlaying),
                                      size: 30,
                                      color: accent.computeLuminance() > 0.52
                                          ? const Color(0xFF111113)
                                          : Colors.white,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      IconButton(
                        iconSize: 32,
                        icon: Icon(LucideIcons.skipForward, color: t.ink),
                        onPressed: () {
                          ref.read(settingsProvider.notifier).hapticLight();
                          ref.read(playerProvider.notifier).skipNext();
                        },
                        tooltip: 'Next',
                      ),
                      _ToggleControl(
                        icon: player.loopMode == LoopMode.one
                            ? LucideIcons.repeat1
                            : LucideIcons.repeat,
                        active: player.loopMode != LoopMode.off,
                        accent: accent,
                        tooltip: 'Repeat mode',
                        onTap: () {
                          ref.read(settingsProvider.notifier).hapticLight();
                          ref.read(playerProvider.notifier).cycleLoopMode();
                        },
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Bottom utility bar
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _UtilityChip(
                        icon: LucideIcons.alignLeft,
                        label: 'Lyrics',
                        onTap: () => showLyricsSheet(context, track),
                      ),
                      _UtilityChip(
                        icon: LucideIcons.gauge,
                        label: '${player.speed.toStringAsFixed(player.speed == player.speed.roundToDouble() ? 0 : 2)}x',
                        active: player.speed != 1.0,
                        accent: accent,
                        onTap: () => _showSpeedSheet(context, ref, player.speed),
                      ),
                      _UtilityChip(
                        icon: LucideIcons.moon,
                        label: player.sleepRemaining != null
                            ? formatDuration(player.sleepRemaining!)
                            : 'Timer',
                        active: player.sleepTimerEndsAt != null,
                        accent: accent,
                        onTap: () => _showSleepTimerSheet(context, ref, player.sleepTimerEndsAt != null),
                      ),
                      _UtilityChip(
                        icon: LucideIcons.listMusic,
                        label: 'Queue',
                        onTap: () => showQueueSheet(context),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showSpeedSheet(BuildContext context, WidgetRef ref, double current) {
    final t = context.tokens;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Playback speed', style: ctx.text.titleLarge),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: AppConstants.playbackSpeeds.map((speed) {
                  final selected = (speed - current).abs() < 0.01;
                  return ChoiceChip(
                    selected: selected,
                    label: Text('${speed}x', style: t.monoStyle.copyWith(
                      color: selected ? t.accent : t.ink,
                    )),
                    onSelected: (_) {
                      ref.read(settingsProvider.notifier).hapticSelection();
                      ref.read(playerProvider.notifier).setSpeed(speed);
                      Navigator.pop(ctx);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSleepTimerSheet(BuildContext context, WidgetRef ref, bool hasActive) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sleep timer', style: ctx.text.titleLarge),
              const SizedBox(height: 6),
              Text('Pause playback automatically after a duration.', style: ctx.text.bodyMedium),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ...AppConstants.sleepTimerMinutes.map((mins) => ActionChip(
                        label: Text('$mins min'),
                        onPressed: () {
                          ref.read(settingsProvider.notifier).hapticLight();
                          ref.read(playerProvider.notifier).setSleepTimer(Duration(minutes: mins));
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Sleep timer set for $mins minutes')),
                          );
                        },
                      )),
                  if (hasActive)
                    ActionChip(
                      label: Text('Turn off', style: TextStyle(color: ctx.colors.error)),
                      onPressed: () {
                        ref.read(playerProvider.notifier).setSleepTimer(null);
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToggleControl extends StatelessWidget {
  const _ToggleControl({
    required this.icon,
    required this.active,
    required this.accent,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final Color accent;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 21, color: active ? accent : t.inkMuted),
          const SizedBox(height: 4),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: active ? 4 : 0,
            height: 4,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
        ],
      ),
    );
  }
}

class _UtilityChip extends StatelessWidget {
  const _UtilityChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.accent,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = active ? (accent ?? t.accent) : t.inkMuted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 4),
            Text(
              label,
              style: context.text.labelSmall?.copyWith(fontSize: 10.5, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
