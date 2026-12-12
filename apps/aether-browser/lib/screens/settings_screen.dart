import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';
import '../theme/aether_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final BrowserController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.settings;
        final scheme = Theme.of(context).colorScheme;

        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 32),
            children: [
              const _SectionTitle('Zen Workspace & Layout'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.fullscreen_rounded),
                      title: const Text('Compact Mode'),
                      subtitle: const Text(
                        'Hide browser chrome for maximum screen space',
                      ),
                      value: s.compactMode,
                      onChanged: (_) => controller.toggleCompactMode(),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.view_sidebar_outlined),
                      title: const Text('Sidebar on Right Side'),
                      subtitle: const Text('Position the Zen vertical sidebar on the right edge'),
                      value: s.sidebarOnRight,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(sidebarOnRight: v)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.lock_outline_rounded),
                      title: const Text('Space Lock PIN'),
                      subtitle: const Text('PIN used to unlock protected workspaces'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _showPinDialog(context, s),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.search_rounded),
                      title: const Text('Search Engine'),
                      trailing: DropdownButton<String>(
                        value: SearchEngine.builtIn
                                .any((e) => e.id == s.searchEngineId)
                            ? s.searchEngineId
                            : 'google',
                        underline: const SizedBox.shrink(),
                        items: SearchEngine.builtIn
                            .map((e) => DropdownMenuItem(
                                  value: e.id,
                                  child: Text(e.name),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            controller.selectSearchEngine(v);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),

              const _SectionTitle('YouTube Native Pro Mode (YouTube Only)'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(
                        Icons.play_circle_filled_rounded,
                        color: Color(0xFFFF3B30),
                      ),
                      title: const Text('YouTube Native App Experience'),
                      subtitle: const Text(
                        'Dedicated YouTube controls bar, sticky video player, ad & app-nag removal (affects YouTube only)',
                      ),
                      value: s.youtubeAppMode,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(youtubeAppMode: v)),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.headphones_rounded),
                      title: const Text('Background Playback'),
                      subtitle: const Text(
                        'Keep videos & audio playing in other apps or with screen off, with lock-screen controls',
                      ),
                      value: s.youtubeBackgroundPlay,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(youtubeBackgroundPlay: v)),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary:
                          const Icon(Icons.picture_in_picture_alt_rounded),
                      title: const Text('Auto Picture-in-Picture on Exit'),
                      subtitle: const Text(
                        'Automatically shrinks to a floating video-only window when leaving the app while playing',
                      ),
                      value: s.youtubeAutoPip,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(youtubeAutoPip: v)),
                    ),
                  ],
                ),
              ),

              const _SectionTitle('Aether Shield (uBlock-Class Ad Blocker)'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.shield_rounded,
                          color: Color(0xFF34D399)),
                      title: const Text('Built-in Network Ad & Tracker Blocker'),
                      subtitle: const Text(
                        'Blocks ads, trackers, telemetry & YouTube ads before download via MV2 webRequestBlocking',
                      ),
                      value: s.adBlockEnabled,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(adBlockEnabled: v)),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.cleaning_services_outlined),
                      title: const Text('Cosmetic Element Filtering'),
                      subtitle: const Text('Collapses ad placeholders and cookie nags'),
                      value: s.cosmeticAdBlock,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(cosmeticAdBlock: v)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.verified_user_outlined),
                      title: const Text('Gecko Tracking Protection'),
                      trailing: DropdownButton<String>(
                        value: s.etpLevel,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(
                              value: 'strict', child: Text('Strict')),
                          DropdownMenuItem(
                              value: 'standard', child: Text('Standard')),
                          DropdownMenuItem(value: 'off', child: Text('Off')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            controller.updateSettings(s.copyWith(etpLevel: v));
                          }
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.https_rounded),
                      title: const Text('HTTPS-Only Mode'),
                      value: s.httpsOnly,
                      onChanged: (v) =>
                          controller.updateSettings(s.copyWith(httpsOnly: v)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.dns_rounded),
                      title: const Text('Encrypted DNS (DoH)'),
                      subtitle: const Text(
                        'Faster private DNS lookups via Gecko TRR',
                      ),
                      trailing: DropdownButton<String>(
                        value: {'cloudflare', 'quad9', 'adguard', 'off'}
                                .contains(s.dohProvider)
                            ? s.dohProvider
                            : 'cloudflare',
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(
                            value: 'cloudflare',
                            child: Text('Cloudflare'),
                          ),
                          DropdownMenuItem(
                            value: 'quad9',
                            child: Text('Quad9'),
                          ),
                          DropdownMenuItem(
                            value: 'adguard',
                            child: Text('AdGuard'),
                          ),
                          DropdownMenuItem(
                            value: 'off',
                            child: Text('Off'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            controller.updateSettings(
                              s.copyWith(dohProvider: v),
                            );
                          }
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.link_off_rounded),
                      title: const Text('Copy Clean URLs'),
                      subtitle: const Text(
                          'Auto-strip utm_*, fbclid, gclid, si tracking params'),
                      value: s.stripTrackingParams,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(stripTrackingParams: v)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.cleaning_services_rounded),
                      title: const Text('Empty Cache Only'),
                      subtitle: const Text(
                        'Clears cached files & images without signing you out',
                      ),
                      onTap: controller.clearCacheOnly,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.delete_outline,
                          color: Colors.redAccent),
                      title: const Text('Clear Browsing Data'),
                      subtitle: const Text('Cache, cookies, site storage & history'),
                      onTap: () => _confirmClearData(context),
                    ),
                  ],
                ),
              ),

              const _SectionTitle('Memory Efficiency & Tab Unloader'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.bedtime_outlined),
                      title: const Text('Auto-Unload Idle Tabs'),
                      subtitle: const Text(
                        'Saves session state & frees RAM (Essentials & Pinned never unload)',
                      ),
                      trailing: DropdownButton<int>(
                        value: s.autoSleepMinutes,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('Off')),
                          DropdownMenuItem(value: 5, child: Text('5 min')),
                          DropdownMenuItem(value: 10, child: Text('10 min')),
                          DropdownMenuItem(value: 15, child: Text('15 min')),
                          DropdownMenuItem(value: 30, child: Text('30 min')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            controller.updateSettings(
                                s.copyWith(autoSleepMinutes: v));
                          }
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.memory_rounded),
                      title: const Text('Max Live Tabs in RAM'),
                      subtitle: const Text(
                        'Older background tabs auto-unload smoothly',
                      ),
                      trailing: DropdownButton<int>(
                        value: s.maxWarmTabs,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 3, child: Text('3 (Low)')),
                          DropdownMenuItem(value: 5, child: Text('5 (Opt)')),
                          DropdownMenuItem(value: 8, child: Text('8 tabs')),
                          DropdownMenuItem(value: 12, child: Text('12 tabs')),
                          DropdownMenuItem(value: 0, child: Text('Unlimited')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            controller
                                .updateSettings(s.copyWith(maxWarmTabs: v));
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),

              const _SectionTitle('Appearance & Reading'),
              Card(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.palette_outlined, size: 20),
                              const SizedBox(width: 10),
                              const Text(
                                'Theme Mode',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<String>(
                              showSelectedIcon: false,
                              style: ButtonStyle(
                                visualDensity: VisualDensity.compact,
                                padding: WidgetStateProperty.all(
                                  const EdgeInsets.symmetric(horizontal: 6),
                                ),
                              ),
                              segments: const [
                                ButtonSegment(
                                  value: 'dark',
                                  label: Text('Dark',
                                      style: TextStyle(fontSize: 12)),
                                ),
                                ButtonSegment(
                                  value: 'oled',
                                  label: Text('OLED',
                                      style: TextStyle(fontSize: 12)),
                                ),
                                ButtonSegment(
                                  value: 'light',
                                  label: Text('Light',
                                      style: TextStyle(fontSize: 12)),
                                ),
                                ButtonSegment(
                                  value: 'system',
                                  label: Text('Auto',
                                      style: TextStyle(fontSize: 12)),
                                ),
                              ],
                              selected: {
                                {'dark', 'oled', 'light', 'system'}
                                        .contains(s.themeMode)
                                    ? s.themeMode
                                    : 'dark'
                              },
                              onSelectionChanged: (selection) {
                                final mode = selection.first;
                                controller.updateSettings(
                                  s.copyWith(themeMode: mode),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                      child: Row(
                        children: [
                          Text('Accent',
                              style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant)),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: AetherTheme.accentPalette.map((c) {
                                final active = c == s.accentColorValue;
                                return GestureDetector(
                                  onTap: () => controller.updateSettings(
                                      s.copyWith(accentColorValue: c)),
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: Color(c),
                                      shape: BoxShape.circle,
                                      border: active
                                          ? Border.all(
                                              color: scheme.onSurface,
                                              width: 2.2)
                                          : null,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.dark_mode_outlined),
                      title: const Text('Smart Force Dark on Websites'),
                      value: s.forceDarkGlobal,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(forceDarkGlobal: v)),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.swap_vert_rounded),
                      title: const Text('Auto-Hide Pill Bar on Scroll'),
                      value: s.autoHideBottomBar,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(autoHideBottomBar: v)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.chrome_reader_mode_outlined),
                      title: const Text('Reader Mode Theme'),
                      trailing: DropdownButton<String>(
                        value: s.readerTheme,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 'dark', child: Text('Dark')),
                          DropdownMenuItem(value: 'oled', child: Text('OLED')),
                          DropdownMenuItem(
                              value: 'sepia', child: Text('Sepia')),
                          DropdownMenuItem(
                              value: 'light', child: Text('Light')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            controller
                                .updateSettings(s.copyWith(readerTheme: v));
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showPinDialog(BuildContext context, BrowserSettings s) {
    final pinCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set Space Lock PIN'),
        content: TextField(
          controller: pinCtrl,
          keyboardType: TextInputType.number,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New PIN (4+ digits)',
            hintText: 'Enter a new 4+ digit PIN',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final pin = pinCtrl.text.trim();
              if (pin.length >= 4) {
                controller.updateSettings(s.copyWith(spaceLockPin: pin));
                controller.showBanner('Updated Space Lock PIN');
              } else {
                controller.showBanner('PIN must be at least 4 digits');
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ).whenComplete(pinCtrl.dispose);
  }

  void _confirmClearData(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Browsing Data?'),
        content: const Text(
          'Clears cached web files, cookies, site storage, and browsing history while preserving Spaces, Essentials, Bookmarks, and Extensions.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              controller.clearAllBrowsingData();
              Navigator.pop(ctx);
            },
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 16, 6, 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
          color: scheme.primary,
        ),
      ),
    );
  }
}
