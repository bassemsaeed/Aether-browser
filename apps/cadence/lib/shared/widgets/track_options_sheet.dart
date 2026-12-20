import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/track.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import 'add_to_playlist_sheet.dart';
import 'cadence_artwork.dart';

Future<void> showTrackOptionsSheet(
  BuildContext context, {
  required Track track,
  String? removeFromPlaylistId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _TrackOptionsSheet(
      track: track,
      removeFromPlaylistId: removeFromPlaylistId,
    ),
  );
}

class _TrackOptionsSheet extends ConsumerWidget {
  const _TrackOptionsSheet({
    required this.track,
    this.removeFromPlaylistId,
  });

  final Track track;
  final String? removeFromPlaylistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final current = ref.watch(libraryProvider).tracks.where((x) => x.id == track.id).firstOrNull ?? track;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Row(
                children: [
                  CadenceArtwork(
                    localPath: current.artworkPath,
                    remoteUrl: current.artworkUrl,
                    size: 54,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${current.displayArtist}${current.album.isNotEmpty ? ' · ${current.album}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodyMedium,
                        ),
                        if (current.fileSizeBytes > 0) ...[
                          const SizedBox(height: 3),
                          Text(
                            '${current.codec.toUpperCase()} · ${formatFileSize(current.fileSizeBytes)}',
                            style: t.monoStyle.copyWith(fontSize: 10.5),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            _ActionRow(
              icon: LucideIcons.listStart,
              label: 'Play next',
              onTap: () async {
                Navigator.pop(context);
                await ref.read(playerProvider.notifier).playNext(current);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Queued to play next')),
                  );
                }
              },
            ),
            _ActionRow(
              icon: LucideIcons.listPlus,
              label: 'Add to queue',
              onTap: () async {
                Navigator.pop(context);
                await ref.read(playerProvider.notifier).addToQueue(current);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Added to queue')),
                  );
                }
              },
            ),
            _ActionRow(
              icon: current.isFavorite ? LucideIcons.heartOff : LucideIcons.heart,
              label: current.isFavorite ? 'Remove from favorites' : 'Add to favorites',
              iconColor: current.isFavorite ? t.accent : null,
              onTap: () async {
                Navigator.pop(context);
                ref.read(settingsProvider.notifier).hapticLight();
                await ref.read(libraryProvider.notifier).toggleFavorite(current.id);
              },
            ),
            _ActionRow(
              icon: LucideIcons.listMusic,
              label: 'Add to playlist',
              onTap: () {
                Navigator.pop(context);
                showAddToPlaylistSheet(context, track: current);
              },
            ),
            _ActionRow(
              icon: LucideIcons.pencil,
              label: 'Edit details',
              onTap: () {
                Navigator.pop(context);
                showEditTrackDialog(context, current);
              },
            ),
            _ActionRow(
              icon: LucideIcons.share2,
              label: 'Share audio file',
              onTap: () async {
                Navigator.pop(context);
                if (!current.filePath.startsWith('content://') &&
                    File(current.filePath).existsSync()) {
                  await SharePlus.instance.share(
                    ShareParams(
                      files: [XFile(current.filePath)],
                      text: '${current.displayArtist} — ${current.title}',
                    ),
                  );
                } else if (current.sourceUrl != null && current.sourceUrl!.isNotEmpty) {
                  await SharePlus.instance.share(ShareParams(text: current.sourceUrl!));
                }
              },
            ),
            if (removeFromPlaylistId != null)
              _ActionRow(
                icon: LucideIcons.circleMinus,
                label: 'Remove from playlist',
                onTap: () async {
                  Navigator.pop(context);
                  await ref
                      .read(libraryProvider.notifier)
                      .removeTrackFromPlaylist(removeFromPlaylistId!, current.id);
                },
              ),
            _ActionRow(
              icon: LucideIcons.trash2,
              label: 'Delete track',
              iconColor: context.colors.error,
              textColor: context.colors.error,
              onTap: () async {
                Navigator.pop(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete track?'),
                    content: Text(
                      'Remove "${current.title}" from Cadence and delete the local audio file from storage?',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: ctx.colors.error),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await ref.read(libraryProvider.notifier).deleteTrack(current.id, deleteFile: true);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
    this.textColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(icon, size: 19, color: iconColor ?? t.ink),
      title: Text(
        label,
        style: context.text.bodyLarge?.copyWith(color: textColor ?? t.ink, fontSize: 14.5),
      ),
      onTap: onTap,
    );
  }
}

Future<void> showEditTrackDialog(BuildContext context, Track track) {
  return showDialog<void>(
    context: context,
    builder: (_) => _EditTrackDialog(track: track),
  );
}

class _EditTrackDialog extends ConsumerStatefulWidget {
  const _EditTrackDialog({required this.track});
  final Track track;

  @override
  ConsumerState<_EditTrackDialog> createState() => _EditTrackDialogState();
}

class _EditTrackDialogState extends ConsumerState<_EditTrackDialog> {
  late final TextEditingController _title;
  late final TextEditingController _artist;
  late final TextEditingController _album;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.track.title);
    _artist = TextEditingController(text: widget.track.artist);
    _album = TextEditingController(text: widget.track.album);
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _album.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit track details'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _artist,
              decoration: const InputDecoration(labelText: 'Artist'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _album,
              decoration: const InputDecoration(labelText: 'Album'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final title = _title.text.trim();
            if (title.isEmpty) return;
            await ref.read(libraryProvider.notifier).updateTrackMetadata(
                  id: widget.track.id,
                  title: title,
                  artist: _artist.text.trim().isEmpty ? 'Unknown Artist' : _artist.text.trim(),
                  album: _album.text.trim(),
                );
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
