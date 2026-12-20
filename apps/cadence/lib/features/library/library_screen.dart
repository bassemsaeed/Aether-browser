import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/track.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/add_to_playlist_sheet.dart';
import '../../shared/widgets/cadence_artwork.dart';
import '../../shared/widgets/empty_state_view.dart';
import '../../shared/widgets/track_options_sheet.dart';
import '../../shared/widgets/track_tile.dart';

enum _LibraryTab { tracks, playlists, albums, artists, favorites }

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  _LibraryTab _tab = _LibraryTab.tracks;
  final TextEditingController _searchCtrl = TextEditingController();
  bool _searching = false;
  String _filter = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _importFiles() async {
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
    }
  }

  void _showSortSheet() {
    final current = ref.read(settingsProvider).librarySort;
    final options = const [
      ('added_desc', 'Recently added'),
      ('title_asc', 'Title (A–Z)'),
      ('artist_asc', 'Artist (A–Z)'),
      ('duration_desc', 'Longest first'),
      ('plays_desc', 'Most played'),
      ('size_desc', 'Largest file'),
    ];
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sort library', style: ctx.text.titleLarge),
              const SizedBox(height: 12),
              ...options.map((opt) {
                final selected = opt.$1 == current;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    opt.$2,
                    style: ctx.text.bodyLarge?.copyWith(
                      color: selected ? ctx.tokens.accent : ctx.tokens.ink,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  trailing: selected ? Icon(LucideIcons.check, size: 18, color: ctx.tokens.accent) : null,
                  onTap: () {
                    ref.read(settingsProvider.notifier).setLibrarySort(opt.$1);
                    Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  List<Track> _applyFilter(List<Track> input) {
    final q = _filter.trim().toLowerCase();
    if (q.isEmpty) return input;
    return input
        .where((t) =>
            t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q) ||
            t.album.toLowerCase().contains(q))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lib = ref.watch(libraryProvider);
    final player = ref.watch(playerProvider);
    final bottomPad = player.hasTrack ? 104.0 : 28.0;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: _searching
                  ? TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      onChanged: (v) => setState(() => _filter = v),
                      decoration: InputDecoration(
                        hintText: 'Filter tracks, artists, albums...',
                        prefixIcon: const Icon(LucideIcons.search, size: 18),
                        suffixIcon: IconButton(
                          icon: const Icon(LucideIcons.x, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {
                              _filter = '';
                              _searching = false;
                            });
                          },
                        ),
                      ),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: Text('Library', style: context.text.headlineMedium),
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.search, size: 20),
                          tooltip: 'Filter library',
                          onPressed: () => setState(() => _searching = true),
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.arrowUpDown, size: 19),
                          tooltip: 'Sort',
                          onPressed: _showSortSheet,
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.plus, size: 21),
                          tooltip: 'Create playlist or import',
                          onPressed: () => _showQuickCreateSheet(),
                        ),
                      ],
                    ),
            ),

            // Segmented horizontal filter pills
            SizedBox(
              height: 44,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                scrollDirection: Axis.horizontal,
                children: [
                  _TabPill('Tracks', _tab == _LibraryTab.tracks, () => setState(() => _tab = _LibraryTab.tracks)),
                  _TabPill('Playlists', _tab == _LibraryTab.playlists, () => setState(() => _tab = _LibraryTab.playlists)),
                  _TabPill('Albums', _tab == _LibraryTab.albums, () => setState(() => _tab = _LibraryTab.albums)),
                  _TabPill('Artists', _tab == _LibraryTab.artists, () => setState(() => _tab = _LibraryTab.artists)),
                  _TabPill('Favorites', _tab == _LibraryTab.favorites, () => setState(() => _tab = _LibraryTab.favorites)),
                ],
              ),
            ),
            const SizedBox(height: 6),

            // Animated tab content
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                child: KeyedSubtree(
                  key: ValueKey(_tab),
                  child: _buildTabContent(context, lib, player, bottomPad, t),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabContent(
    BuildContext context,
    LibraryState lib,
    PlayerViewState player,
    double bottomPad,
    CadenceTokens t,
  ) {
    switch (_tab) {
      case _LibraryTab.tracks:
        final tracks = _applyFilter(lib.tracks);
        if (tracks.isEmpty) {
          return EmptyStateView(
            icon: LucideIcons.music2,
            title: _filter.isNotEmpty ? 'No matches' : 'No tracks yet',
            subtitle: _filter.isNotEmpty
                ? 'Try another search term.'
                : 'Download music from YouTube or import local audio files.',
            primaryLabel: _filter.isEmpty ? 'Explore music' : null,
            onPrimary: _filter.isEmpty ? () => context.go('/download') : null,
            secondaryLabel: _filter.isEmpty ? 'Scan phone' : null,
            onSecondary: _filter.isEmpty ? _scanDevice : null,
          );
        }
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(6, 4, 6, bottomPad),
          itemCount: tracks.length,
          itemBuilder: (context, index) {
            final track = tracks[index];
            final active = player.currentTrack?.id == track.id;
            return TrackTile(
              track: track,
              isActive: active,
              isPlaying: active && player.isPlaying,
              onTap: () => ref.read(playerProvider.notifier).playQueue(tracks, initialIndex: index),
              onMore: () => showTrackOptionsSheet(context, track: track),
            );
          },
        );

      case _LibraryTab.favorites:
        final favs = _applyFilter(lib.favorites);
        if (favs.isEmpty) {
          return const EmptyStateView(
            icon: LucideIcons.heart,
            title: 'No favorites yet',
            subtitle: 'Tap the heart on any song to keep it close.',
          );
        }
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(6, 4, 6, bottomPad),
          itemCount: favs.length,
          itemBuilder: (context, index) {
            final track = favs[index];
            final active = player.currentTrack?.id == track.id;
            return TrackTile(
              track: track,
              isActive: active,
              isPlaying: active && player.isPlaying,
              onTap: () => ref.read(playerProvider.notifier).playQueue(favs, initialIndex: index),
              onMore: () => showTrackOptionsSheet(context, track: track),
            );
          },
        );

      case _LibraryTab.playlists:
        final playlists = lib.playlists
            .where((p) => _filter.isEmpty || p.name.toLowerCase().contains(_filter.toLowerCase()))
            .toList(growable: false);
        if (playlists.isEmpty) {
          return EmptyStateView(
            icon: LucideIcons.listMusic,
            title: 'No playlists yet',
            subtitle: 'Group your favorite downloads and local files into custom playlists.',
            primaryLabel: 'Create playlist',
            onPrimary: () async {
              final name = await showCreatePlaylistDialog(context);
              if (name != null && name.isNotEmpty) {
                await ref.read(libraryProvider.notifier).createPlaylist(name);
              }
            },
          );
        }
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 16,
            crossAxisSpacing: 14,
            childAspectRatio: 0.80,
          ),
          itemCount: playlists.length,
          itemBuilder: (context, index) {
            final pl = playlists[index];
            return InkWell(
              borderRadius: BorderRadius.circular(t.cardRadius),
              onTap: () => context.push('/library/playlist/${pl.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, c) => PlaylistMosaicArtwork(
                        paths: pl.previewArtworkPaths,
                        size: c.maxWidth,
                        borderRadius: t.cardRadius,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    pl.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall?.copyWith(fontSize: 14),
                  ),
                  Text(
                    '${pl.trackCount} ${pl.trackCount == 1 ? 'track' : 'tracks'}',
                    style: context.text.bodyMedium?.copyWith(fontSize: 12),
                  ),
                ],
              ),
            );
          },
        );

      case _LibraryTab.albums:
        final grouped = lib.albumsGrouped;
        final keys = grouped.keys
            .where((k) => _filter.isEmpty || k.toLowerCase().contains(_filter.toLowerCase()))
            .toList(growable: false);
        if (keys.isEmpty) {
          return const EmptyStateView(
            icon: LucideIcons.disc3,
            title: 'No albums yet',
            subtitle: 'Albums appear automatically as tracks are added.',
          );
        }
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 16,
            crossAxisSpacing: 14,
            childAspectRatio: 0.80,
          ),
          itemCount: keys.length,
          itemBuilder: (context, index) {
            final albumName = keys[index];
            final items = grouped[albumName]!;
            final lead = items.first;
            return InkWell(
              borderRadius: BorderRadius.circular(t.cardRadius),
              onTap: () =>
                  context.push('/library/collection/album/${Uri.encodeComponent(albumName)}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, c) => CadenceArtwork(
                        localPath: lead.artworkPath,
                        remoteUrl: lead.artworkUrl,
                        size: c.maxWidth,
                        borderRadius: t.cardRadius,
                        iconSize: 36,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    albumName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall?.copyWith(fontSize: 14),
                  ),
                  Text(
                    '${lead.displayArtist} · ${items.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyMedium?.copyWith(fontSize: 12),
                  ),
                ],
              ),
            );
          },
        );

      case _LibraryTab.artists:
        final grouped = lib.artistsGrouped;
        final keys = grouped.keys
            .where((k) => _filter.isEmpty || k.toLowerCase().contains(_filter.toLowerCase()))
            .toList(growable: false);
        if (keys.isEmpty) {
          return const EmptyStateView(
            icon: LucideIcons.user,
            title: 'No artists yet',
            subtitle: 'Artists appear automatically as tracks are added.',
          );
        }
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(12, 4, 12, bottomPad),
          itemCount: keys.length,
          itemBuilder: (context, index) {
            final artistName = keys[index];
            final items = grouped[artistName]!;
            final lead = items.first;
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              leading: CadenceArtwork(
                localPath: lead.artworkPath,
                remoteUrl: lead.artworkUrl,
                size: 50,
                borderRadius: 25,
                iconSize: 20,
              ),
              title: Text(artistName, style: context.text.titleSmall?.copyWith(fontSize: 14.5)),
              subtitle: Text('${items.length} ${items.length == 1 ? 'track' : 'tracks'}'),
              trailing: Icon(LucideIcons.chevronRight, size: 17, color: t.inkMuted),
              onTap: () =>
                  context.push('/library/collection/artist/${Uri.encodeComponent(artistName)}'),
            );
          },
        );
    }
  }

  void _showQuickCreateSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.listPlus),
                title: const Text('Create playlist'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final name = await showCreatePlaylistDialog(context);
                  if (name != null && name.isNotEmpty) {
                    await ref.read(libraryProvider.notifier).createPlaylist(name);
                    setState(() => _tab = _LibraryTab.playlists);
                  }
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.smartphone),
                title: const Text('Scan phone music'),
                onTap: () {
                  Navigator.pop(ctx);
                  _scanDevice();
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.folderPlus),
                title: const Text('Pick audio files'),
                onTap: () {
                  Navigator.pop(ctx);
                  _importFiles();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill(this.label, this.selected, this.onTap);

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? t.ink : t.surface,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: selected ? t.ink : t.hairline),
          ),
          child: Center(
            child: Text(
              label,
              style: context.text.labelMedium?.copyWith(
                color: selected ? t.canvas : t.inkMuted,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 12.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
