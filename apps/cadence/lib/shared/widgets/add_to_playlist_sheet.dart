import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/track.dart';
import '../../providers/library_provider.dart';
import '../../providers/settings_provider.dart';

Future<void> showAddToPlaylistSheet(
  BuildContext context, {
  required Track track,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AddToPlaylistSheet(track: track),
  );
}

class _AddToPlaylistSheet extends ConsumerWidget {
  const _AddToPlaylistSheet({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final playlists = ref.watch(libraryProvider).playlists;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Add to playlist', style: context.text.titleLarge),
            const SizedBox(height: 4),
            Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: t.accentSoft,
                  borderRadius: BorderRadius.circular(t.artworkRadius),
                ),
                child: Icon(LucideIcons.plus, color: t.accent, size: 20),
              ),
              title: Text('New playlist', style: context.text.titleMedium?.copyWith(color: t.accent)),
              onTap: () async {
                final name = await showCreatePlaylistDialog(context);
                if (name != null && name.isNotEmpty) {
                  final playlist = await ref.read(libraryProvider.notifier).createPlaylist(name);
                  await ref.read(libraryProvider.notifier).addTrackToPlaylist(playlist.id, track.id);
                  ref.read(settingsProvider.notifier).hapticLight();
                  if (context.mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Added to "${playlist.name}"')),
                    );
                  }
                }
              },
            ),
            if (playlists.isNotEmpty) const Divider(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: playlists.length,
                itemBuilder: (context, i) {
                  final p = playlists[i];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: t.surfaceElevated,
                        borderRadius: BorderRadius.circular(t.artworkRadius),
                      ),
                      child: Icon(LucideIcons.listMusic, size: 19, color: t.inkMuted),
                    ),
                    title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${p.trackCount} ${p.trackCount == 1 ? 'track' : 'tracks'}'),
                    onTap: () async {
                      await ref.read(libraryProvider.notifier).addTrackToPlaylist(p.id, track.id);
                      ref.read(settingsProvider.notifier).hapticLight();
                      if (context.mounted) {
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Added to "${p.name}"')),
                        );
                      }
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> showCreatePlaylistDialog(
  BuildContext context, {
  String title = 'New playlist',
  String initialName = '',
  String confirmLabel = 'Create',
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _PlaylistNameDialog(
      title: title,
      initialName: initialName,
      confirmLabel: confirmLabel,
      idSeed: const Uuid().v4(),
    ),
  );
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.initialName,
    required this.confirmLabel,
    required this.idSeed,
  });

  final String title;
  final String initialName;
  final String confirmLabel;
  final String idSeed;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Playlist name'),
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) Navigator.pop(context, v.trim());
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final name = _ctrl.text.trim();
            if (name.isNotEmpty) Navigator.pop(context, name);
          },
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
