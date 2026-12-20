import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../providers/download_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/cadence_artwork.dart';
import '../../shared/widgets/section_header.dart';
import '../../shared/widgets/track_options_sheet.dart';
import '../../shared/widgets/track_tile.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _scanning = false;

  Future<void> _importAudio() async {
    try {
      final count = await ref.read(libraryProvider.notifier).pickAndImportNative();
      if (!mounted || count == 0) return;
      ref.read(settingsProvider.notifier).hapticLight();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added $count ${count == 1 ? 'song' : 'songs'}')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _scanDevice() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final count = await ref.read(libraryProvider.notifier).scanDeviceMusic();
      if (!mounted) return;
      ref.read(settingsProvider.notifier).hapticLight();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(count > 0 ? 'Found $count new songs' : 'Library is up to date'),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lib = ref.watch(libraryProvider);
    final player = ref.watch(playerProvider);
    final dlBadge = ref.watch(downloadProvider.select((d) => d.pendingBadgeCount));
    final recentAdded = lib.recentlyAdded;
    final recentPlayed = lib.recentlyPlayed;
    final quickPicks = (recentPlayed.isNotEmpty ? recentPlayed : lib.tracks).take(6).toList();
    final hasTracks = lib.tracks.isNotEmpty;

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            // Clean music-first header
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        formatGreeting(DateTime.now()),
                        style: context.text.headlineMedium?.copyWith(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.9,
                        ),
                      ),
                    ),
                    if (dlBadge > 0)
                      IconButton(
                        icon: Badge(
                          backgroundColor: t.accent,
                          label: Text('$dlBadge'),
                          child: Icon(LucideIcons.arrowDownToLine, size: 21, color: t.accent),
                        ),
                        tooltip: 'Downloads',
                        onPressed: () => context.push('/download/queue'),
                      ),
                    IconButton(
                      icon: _scanning
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: t.accent),
                            )
                          : Icon(LucideIcons.refreshCw, size: 20, color: t.ink),
                      tooltip: 'Scan device music',
                      onPressed: _scanDevice,
                    ),
                    IconButton(
                      icon: Icon(LucideIcons.folderPlus, size: 21, color: t.ink),
                      tooltip: 'Import audio',
                      onPressed: _importAudio,
                    ),
                  ],
                ),
              ),
            ),

            if (lib.loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (!hasTracks)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 112,
                        height: 112,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              t.accent.withValues(alpha: 0.25),
                              t.surface,
                            ],
                          ),
                        ),
                        child: Center(
                          child: Image.asset(
                            'assets/icon/cadence_mark.png',
                            width: 58,
                            height: 58,
                            color: context.isDark ? null : t.ink,
                            colorBlendMode: context.isDark ? null : BlendMode.srcIn,
                            errorBuilder: (_, _, _) =>
                                Icon(LucideIcons.disc3, size: 48, color: t.accent),
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        'No music yet',
                        style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 28),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => context.go('/download'),
                              icon: const Icon(LucideIcons.search, size: 17),
                              label: const Text('Explore'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _scanDevice,
                              icon: const Icon(LucideIcons.smartphone, size: 17),
                              label: const Text('Scan phone'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextButton.icon(
                        onPressed: _importAudio,
                        icon: Icon(LucideIcons.folderPlus, size: 16, color: t.inkMuted),
                        label: Text('Pick files', style: TextStyle(color: t.inkMuted)),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              // Spotify/YouTube Music style 2-column quick picks grid
              if (quickPicks.length >= 2)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 3.15,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) {
                        final track = quickPicks[i];
                        final active = player.currentTrack?.id == track.id;
                        return Material(
                          color: active ? t.accentSoft : t.surface,
                          borderRadius: BorderRadius.circular(10),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              ref.read(settingsProvider.notifier).hapticSelection();
                              ref.read(playerProvider.notifier).playQueue(quickPicks, initialIndex: i);
                            },
                            onLongPress: () => showTrackOptionsSheet(context, track: track),
                            child: Row(
                              children: [
                                CadenceArtwork(
                                  localPath: track.artworkPath,
                                  remoteUrl: track.artworkUrl,
                                  size: 56,
                                  borderRadius: 0,
                                  iconSize: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Text(
                                      track.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.text.titleSmall?.copyWith(
                                        fontSize: 12.5,
                                        height: 1.2,
                                        color: active ? t.accent : t.ink,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      childCount: quickPicks.length,
                    ),
                  ),
                ),

              // Big lush horizontal album art carousel
              if (recentAdded.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: SectionHeader(
                    title: 'Recently added',
                    actionLabel: 'See all',
                    padding: const EdgeInsets.fromLTRB(20, 22, 16, 12),
                    onAction: () => context.go('/library'),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 212,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      scrollDirection: Axis.horizontal,
                      itemCount: recentAdded.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        final track = recentAdded[index];
                        final active = player.currentTrack?.id == track.id;
                        return SizedBox(
                          width: 152,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              ref.read(settingsProvider.notifier).hapticSelection();
                              ref
                                  .read(playerProvider.notifier)
                                  .playQueue(recentAdded, initialIndex: index);
                            },
                            onLongPress: () => showTrackOptionsSheet(context, track: track),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Stack(
                                  children: [
                                    CadenceArtwork(
                                      localPath: track.artworkPath,
                                      remoteUrl: track.artworkUrl,
                                      size: 152,
                                      borderRadius: 14,
                                      iconSize: 40,
                                    ),
                                    Positioned(
                                      right: 10,
                                      bottom: 10,
                                      child: Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: active ? t.accent : Colors.black.withValues(alpha: 0.68),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          active && player.isPlaying
                                              ? LucideIcons.pause
                                              : LucideIcons.play,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 9),
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.titleSmall?.copyWith(
                                    fontSize: 13.8,
                                    color: active ? t.accent : t.ink,
                                  ),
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
                        );
                      },
                    ),
                  ),
                ),
              ],

              // Clean track list
              SliverToBoxAdapter(
                child: SectionHeader(
                  title: 'Songs',
                  padding: const EdgeInsets.fromLTRB(20, 18, 16, 6),
                  actionLabel: 'Shuffle',
                  onAction: () {
                    ref.read(settingsProvider.notifier).hapticLight();
                    final shuffled = [...lib.tracks]..shuffle();
                    ref.read(playerProvider.notifier).playQueue(shuffled);
                  },
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(6, 0, 6, player.hasTrack ? 104 : 28),
                sliver: SliverList.builder(
                  itemCount: lib.tracks.take(15).length,
                  itemBuilder: (context, index) {
                    final track = lib.tracks[index];
                    final active = player.currentTrack?.id == track.id;
                    return TrackTile(
                      track: track,
                      isActive: active,
                      isPlaying: active && player.isPlaying,
                      onTap: () => ref
                          .read(playerProvider.notifier)
                          .playQueue(lib.tracks, initialIndex: index),
                      onMore: () => showTrackOptionsSheet(context, track: track),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
