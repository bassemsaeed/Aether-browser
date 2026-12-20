import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/media_info.dart';
import '../../providers/download_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/cadence_artwork.dart';

Future<bool?> showMediaInspectSheet(BuildContext context, MediaInfo info) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _MediaInspectSheet(info: info),
  );
}

class _MediaInspectSheet extends ConsumerStatefulWidget {
  const _MediaInspectSheet({required this.info});
  final MediaInfo info;

  @override
  ConsumerState<_MediaInspectSheet> createState() => _MediaInspectSheetState();
}

class _MediaInspectSheetState extends ConsumerState<_MediaInspectSheet> {
  late AudioFormatOption _selectedFormat;
  late bool _embedThumbnail;
  late bool _embedMetadata;
  late Set<String> _selectedIds;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _selectedFormat = AudioFormatOption.fromFormat(
      settings.defaultFormat,
      settings.defaultBitrateKbps,
    );
    _embedThumbnail = settings.autoEmbedThumbnail;
    _embedMetadata = settings.autoEmbedMetadata;
    _selectedIds = widget.info.entries.map((e) => e.id).toSet();
  }

  Future<void> _startDownload() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    ref.read(settingsProvider.notifier).hapticLight();

    final notifier = ref.read(downloadProvider.notifier);
    if (widget.info.isPlaylist && widget.info.entries.isNotEmpty) {
      final chosen = widget.info.entries
          .where((e) => _selectedIds.contains(e.id))
          .toList(growable: false);
      if (chosen.isEmpty) {
        setState(() => _submitting = false);
        return;
      }
      await notifier.enqueueBatch(
        entries: chosen,
        formatOption: _selectedFormat,
        embedThumbnail: _embedThumbnail,
        embedMetadata: _embedMetadata,
      );
    } else {
      await notifier.enqueueMedia(
        url: widget.info.url,
        title: sanitizeTitleForDisplay(widget.info.title),
        artist: widget.info.artist,
        album: widget.info.album,
        thumbnailUrl: widget.info.thumbnailUrl,
        sourceId: widget.info.id,
        durationSeconds: widget.info.durationSeconds,
        formatOption: _selectedFormat,
        embedThumbnail: _embedThumbnail,
        embedMetadata: _embedMetadata,
      );
    }

    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final info = widget.info;
    final isPlaylist = info.isPlaylist && info.entries.isNotEmpty;

    return DraggableScrollableSheet(
      initialChildSize: isPlaylist ? 0.85 : 0.62,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Media preview header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CadenceArtwork(
                    remoteUrl: info.thumbnailUrl,
                    size: 78,
                    borderRadius: t.artworkRadius + 2,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          info.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium?.copyWith(fontSize: 16.5),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          info.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodyMedium,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (isPlaylist)
                              _MetaPill(label: '${info.entries.length} TRACKS', t: t)
                            else if (info.durationSeconds > 0)
                              _MetaPill(label: formatDurationSeconds(info.durationSeconds), t: t),
                            if (info.estimatedBestKbps > 0)
                              _MetaPill(label: 'SRC ~${info.estimatedBestKbps}K', t: t),
                            if (info.uploadYear != null)
                              _MetaPill(label: '${info.uploadYear}', t: t),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(),
              const SizedBox(height: 14),

              // Format selector
              Text('AUDIO FORMAT', style: t.monoStyle.copyWith(letterSpacing: 1.1, fontSize: 10.5)),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: AudioFormatOption.presets.map((preset) {
                    final selected = preset.id == _selectedFormat.id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          ref.read(settingsProvider.notifier).hapticSelection();
                          setState(() => _selectedFormat = preset);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: selected ? t.accentSoft : t.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected ? t.accent : t.hairline,
                              width: selected ? 1.4 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                preset.label,
                                style: context.text.titleSmall?.copyWith(
                                  fontSize: 13,
                                  color: selected ? t.accent : t.ink,
                                ),
                              ),
                              Text(
                                preset.subtitle,
                                style: context.text.bodyMedium?.copyWith(fontSize: 10.5),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 14),

              // Tagging toggles
              Row(
                children: [
                  Expanded(
                    child: _TogglePill(
                      icon: LucideIcons.image,
                      label: 'Cover art',
                      value: _embedThumbnail,
                      onChanged: (v) => setState(() => _embedThumbnail = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TogglePill(
                      icon: LucideIcons.tag,
                      label: 'Metadata tags',
                      value: _embedMetadata,
                      onChanged: (v) => setState(() => _embedMetadata = v),
                    ),
                  ),
                ],
              ),

              if (isPlaylist) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text(
                      'PLAYLIST TRACKS (${_selectedIds.length}/${info.entries.length})',
                      style: t.monoStyle.copyWith(letterSpacing: 1.0, fontSize: 10.5),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          if (_selectedIds.length == info.entries.length) {
                            _selectedIds.clear();
                          } else {
                            _selectedIds = info.entries.map((e) => e.id).toSet();
                          }
                        });
                      },
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: t.accent,
                      ),
                      child: Text(
                        _selectedIds.length == info.entries.length ? 'Clear all' : 'Select all',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: info.entries.length,
                    itemBuilder: (context, index) {
                      final entry = info.entries[index];
                      final checked = _selectedIds.contains(entry.id);
                      return CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: checked,
                        activeColor: t.accent,
                        onChanged: (val) {
                          setState(() {
                            if (val == true) {
                              _selectedIds.add(entry.id);
                            } else {
                              _selectedIds.remove(entry.id);
                            }
                          });
                        },
                        title: Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall?.copyWith(fontSize: 13.5),
                        ),
                        subtitle: Text(
                          '${entry.artist}${entry.durationSeconds > 0 ? ' · ${formatDurationSeconds(entry.durationSeconds)}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodyMedium?.copyWith(fontSize: 11.5),
                        ),
                      );
                    },
                  ),
                ),
              ] else
                const Spacer(),

              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_submitting || (isPlaylist && _selectedIds.isEmpty))
                      ? null
                      : _startDownload,
                  icon: _submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(LucideIcons.arrowDownToLine, size: 18),
                  label: Text(
                    isPlaylist
                        ? 'Download ${_selectedIds.length} ${_selectedIds.length == 1 ? 'track' : 'tracks'}'
                        : 'Download ${_selectedFormat.label}',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.label, required this.t});
  final String label;
  final CadenceTokens t;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: t.surfaceElevated,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(label, style: t.monoStyle.copyWith(fontSize: 10)),
    );
  }
}

class _TogglePill extends StatelessWidget {
  const _TogglePill({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: value ? t.accentSoft.withValues(alpha: 0.6) : t.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: value ? t.accent.withValues(alpha: 0.5) : t.hairline),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: value ? t.accent : t.inkMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium?.copyWith(
                  color: value ? t.ink : t.inkMuted,
                  fontWeight: FontWeight.w500,
                  fontSize: 12.5,
                ),
              ),
            ),
            Icon(
              value ? LucideIcons.check : LucideIcons.x,
              size: 14,
              color: value ? t.accent : t.inkMuted.withValues(alpha: 0.5),
            ),
          ],
        ),
      ),
    );
  }
}
