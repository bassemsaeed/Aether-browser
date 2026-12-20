import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/accent_palettes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/app_settings.dart';
import '../../domain/models/media_info.dart';
import '../../providers/core_providers.dart';
import '../../providers/download_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final dl = ref.watch(downloadProvider);
    final lib = ref.watch(libraryProvider);
    final hasPlayer = ref.watch(playerProvider.select((p) => p.hasTrack));

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, hasPlayer ? 108 : 36),
          children: [
            Text('Settings', style: context.text.headlineMedium?.copyWith(fontSize: 28, fontWeight: FontWeight.w800)),
            const SizedBox(height: 18),

            // --- APPEARANCE ---
            const _GroupLabel('APPEARANCE'),
            _SettingsCard(
              children: [
                _SegmentedTile<ThemeMode>(
                  title: 'Theme',
                  value: s.themeMode,
                  items: const [
                    (ThemeMode.system, 'System'),
                    (ThemeMode.dark, 'Dark'),
                    (ThemeMode.light, 'Light'),
                  ],
                  onChanged: (v) {
                    n.hapticSelection();
                    n.setThemeMode(v);
                  },
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  title: const Text('True black (AMOLED)'),
                  subtitle: const Text('Pure #000000 dark background'),
                  value: s.amoledBlack,
                  activeThumbColor: t.accent,
                  onChanged: (v) {
                    n.hapticSelection();
                    n.setAmoledBlack(v);
                  },
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Accent color source', style: context.text.titleSmall?.copyWith(fontSize: 14)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Album art'),
                            selected: s.accentSource == AccentSourceMode.albumArt,
                            onSelected: (_) => n.setAccentSource(AccentSourceMode.albumArt),
                          ),
                          ChoiceChip(
                            label: const Text('System'),
                            selected: s.accentSource == AccentSourceMode.systemDynamic,
                            onSelected: (_) => n.setAccentSource(AccentSourceMode.systemDynamic),
                          ),
                          ChoiceChip(
                            label: const Text('Preset'),
                            selected: s.accentSource == AccentSourceMode.preset,
                            onSelected: (_) => n.setAccentSource(AccentSourceMode.preset),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: AccentPalette.all.map((palette) {
                          final selected = s.accentSource == AccentSourceMode.preset &&
                              s.accentId == palette.id;
                          final color = palette.primaryFor(Theme.of(context).brightness);
                          return GestureDetector(
                            onTap: () {
                              n.hapticSelection();
                              n.setAccentId(palette.id);
                            },
                            child: Column(
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: color,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: selected ? t.ink : Colors.transparent,
                                      width: 2.5,
                                    ),
                                  ),
                                  child: selected
                                      ? Icon(
                                          LucideIcons.check,
                                          size: 16,
                                          color: color.computeLuminance() > 0.52
                                              ? const Color(0xFF111113)
                                              : Colors.white,
                                        )
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  palette.label,
                                  style: context.text.labelSmall?.copyWith(fontSize: 9.5),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                _SegmentedTile<AppCornerStyle>(
                  title: 'Shape style',
                  value: s.cornerStyle,
                  items: const [
                    (AppCornerStyle.soft, 'Soft'),
                    (AppCornerStyle.balanced, 'Balanced'),
                    (AppCornerStyle.sharp, 'Sharp'),
                  ],
                  onChanged: (v) {
                    n.hapticSelection();
                    n.setCornerStyle(v);
                  },
                ),
                const Divider(),
                _SegmentedTile<MiniPlayerStyle>(
                  title: 'Mini player',
                  value: s.miniPlayerStyle,
                  items: const [
                    (MiniPlayerStyle.floating, 'Floating'),
                    (MiniPlayerStyle.docked, 'Docked'),
                  ],
                  onChanged: (v) {
                    n.hapticSelection();
                    n.setMiniPlayerStyle(v);
                  },
                ),
              ],
            ),

            const SizedBox(height: 22),

            // --- MOTION & PLAYBACK ---
            const _GroupLabel('PLAYBACK & MOTION'),
            _SettingsCard(
              children: [
                _SegmentedTile<ArtworkMotionStyle>(
                  title: 'Now Playing artwork',
                  value: s.artworkMotion,
                  items: const [
                    (ArtworkMotionStyle.breathe, 'Breathe'),
                    (ArtworkMotionStyle.vinyl, 'Vinyl'),
                    (ArtworkMotionStyle.staticArt, 'Static'),
                  ],
                  onChanged: (v) {
                    n.hapticSelection();
                    n.setArtworkMotion(v);
                  },
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  title: const Text('Audio quality badges'),
                  subtitle: const Text('Show codec & bitrate tags on rows and player'),
                  value: s.showQualityBadges,
                  activeThumbColor: t.accent,
                  onChanged: n.setShowQualityBadges,
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  title: const Text('Haptic feedback'),
                  subtitle: const Text('Subtle tactile taps on controls'),
                  value: s.hapticsEnabled,
                  activeThumbColor: t.accent,
                  onChanged: n.setHapticsEnabled,
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  title: const Text('Reduce motion'),
                  subtitle: const Text('Minimize continuous animations'),
                  value: s.reduceMotion,
                  activeThumbColor: t.accent,
                  onChanged: n.setReduceMotion,
                ),
              ],
            ),

            const SizedBox(height: 22),

            // --- DOWNLOADS ---
            const _GroupLabel('DOWNLOADS'),
            _SettingsCard(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  title: const Text('Default format'),
                  subtitle: Text(
                    AudioFormatOption.fromFormat(s.defaultFormat, s.defaultBitrateKbps).subtitle,
                  ),
                  trailing: Text(
                    AudioFormatOption.fromFormat(s.defaultFormat, s.defaultBitrateKbps).label,
                    style: t.monoStyle.copyWith(color: t.accent, fontWeight: FontWeight.w600),
                  ),
                  onTap: () => _pickDefaultFormat(context, ref),
                ),
                const Divider(),
                _SegmentedTile<int>(
                  title: 'Concurrent downloads',
                  value: s.maxConcurrentDownloads,
                  items: const [(1, '1'), (2, '2'), (3, '3')],
                  onChanged: (v) {
                    n.hapticSelection();
                    n.setMaxConcurrentDownloads(v);
                  },
                ),
                const Divider(),
                _SegmentedTile<int>(
                  title: 'Auto-retry attempts',
                  value: s.autoRetryCount,
                  items: const [(0, 'Off'), (2, '2'), (3, '3'), (5, '5')],
                  onChanged: (v) {
                    n.hapticSelection();
                    n.setAutoRetryCount(v);
                  },
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  title: const Text('Embed cover art'),
                  value: s.autoEmbedThumbnail,
                  activeThumbColor: t.accent,
                  onChanged: n.setAutoEmbedThumbnail,
                ),
              ],
            ),

            const SizedBox(height: 22),

            // --- ENGINE ---
            const _GroupLabel('ENGINE'),
            _SettingsCard(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  title: const Text('Stream extractor'),
                  subtitle: Text(dl.engineReady ? 'Native Android · OkHttp' : 'Ready'),
                  trailing: Text(dl.ytDlpVersion, style: t.monoStyle.copyWith(color: t.ink)),
                ),
                const Divider(),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  leading: Icon(LucideIcons.broom, size: 18, color: t.inkMuted),
                  title: const Text('Clear cache'),
                  onTap: () async {
                    await ref.read(ytDlpServiceProvider).clearStagingCache();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Cache cleared')),
                      );
                    }
                  },
                ),
              ],
            ),

            const SizedBox(height: 22),

            // --- DATA & ABOUT ---
            const _GroupLabel('DATA & ABOUT'),
            _SettingsCard(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  leading: const Icon(LucideIcons.download, size: 18),
                  title: const Text('Export library backup'),
                  subtitle: Text(
                    '${lib.tracks.length} tracks · ${lib.playlists.length} playlists · ${formatFileSize(lib.totalStorageBytes)}',
                  ),
                  onTap: () => _exportBackup(context, ref),
                ),
                const Divider(),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  leading: const Icon(LucideIcons.upload, size: 18),
                  title: const Text('Import library backup'),
                  subtitle: const Text('Restore playlists and existing tracks from JSON'),
                  onTap: () => _importBackup(context, ref),
                ),
                const Divider(),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  leading: Image.asset(
                    'assets/icon/cadence_mark.png',
                    width: 24,
                    height: 24,
                    color: context.isDark ? null : t.ink,
                    colorBlendMode: context.isDark ? null : BlendMode.srcIn,
                    errorBuilder: (_, _, _) => Icon(LucideIcons.disc3, size: 20, color: t.accent),
                  ),
                  title: const Text('${AppConstants.appName} ${AppConstants.appVersion}'),
                  subtitle: const Text(AppConstants.appTagline),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: AppConstants.appName,
                    applicationVersion: AppConstants.appVersion,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _pickDefaultFormat(BuildContext context, WidgetRef ref) {
    final s = ref.read(settingsProvider);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Default audio format', style: ctx.text.titleLarge),
              const SizedBox(height: 12),
              ...AudioFormatOption.presets.map((p) {
                final selected = p.format == s.defaultFormat && p.bitrateKbps == s.defaultBitrateKbps;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.label),
                  subtitle: Text(p.subtitle),
                  trailing: selected ? Icon(LucideIcons.check, color: ctx.tokens.accent) : null,
                  onTap: () {
                    ref.read(settingsProvider.notifier).setDefaultFormat(p.format, p.bitrateKbps);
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

  Future<void> _exportBackup(BuildContext context, WidgetRef ref) async {
    try {
      final json = await ref.read(libraryProvider.notifier).exportBackup();
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'cadence_backup.json'));
      await file.writeAsString(json);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'Cadence library backup',
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    }
  }

  Future<void> _importBackup(BuildContext context, WidgetRef ref) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      final path = file?.path;
      if (path == null) return;
      final content = await File(path).readAsString();
      final count = await ref.read(libraryProvider.notifier).importBackup(content);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Restored $count available tracks')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import failed: $e')));
      }
    }
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        text,
        style: context.tokens.monoStyle.copyWith(fontSize: 10.5, letterSpacing: 1.2),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(t.cardRadius),
        border: Border.all(color: t.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _SegmentedTile<T> extends StatelessWidget {
  const _SegmentedTile({
    required this.title,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String title;
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.text.titleSmall?.copyWith(fontSize: 14)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: t.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: items.map((item) {
                final selected = item.$1 == value;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => onChanged(item.$1),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        color: selected ? t.surface : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                        boxShadow: selected
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.14),
                                  blurRadius: 6,
                                ),
                              ]
                            : null,
                      ),
                      child: Center(
                        child: Text(
                          item.$2,
                          style: context.text.labelMedium?.copyWith(
                            color: selected ? t.accent : t.inkMuted,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
