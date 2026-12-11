import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';
import '../theme/aether_theme.dart';
import '../widgets/glass_surface.dart';
import '../widgets/site_favicon.dart';

/// Calm, atmospheric Zen Start Page with Frosted Glass cards,
/// true OLED support, real website favicons, and 1-tap Search Engine picker.
class NewTabPage extends StatelessWidget {
  const NewTabPage({
    super.key,
    required this.controller,
    required this.onOpenOmnibox,
    required this.onOpenExtensions,
    required this.onOpenLibrary,
    required this.onOpenSidebar,
  });

  final BrowserController controller;
  final VoidCallback onOpenOmnibox;
  final VoidCallback onOpenExtensions;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenSidebar;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final space = controller.activeSpace;
        final spaceColor = Color(space.colorValue);
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final brightness = theme.brightness;
        final isDark = brightness == Brightness.dark;
        final isOled = controller.settings.themeMode == 'oled';
        final essentials = controller.essentialTabs;
        final dials = controller.speedDials;
        final engine = controller.settings.activeSearchEngine;
        final badgeAccent = isDark
            ? spaceColor
            : Color.lerp(spaceColor, const Color(0xFF101828), 0.26)!;

        return Container(
          decoration: BoxDecoration(
            gradient: AetherTheme.workspaceGradient(
              space,
              brightness,
              oled: isOled,
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Calm Workspace Identity + Shield/RAM Pill (overflow-safe on 360px)
                        Row(
                          children: [
                            Flexible(
                              child: GestureDetector(
                                onTap: onOpenSidebar,
                                child: GlassSurface(
                                  borderRadius: BorderRadius.circular(20),
                                  elevationShadow: false,
                                  tintColor: spaceColor.withValues(
                                    alpha: isDark ? 0.16 : 0.12,
                                  ),
                                  borderColor:
                                      spaceColor.withValues(alpha: 0.36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        AetherTheme.iconForSpace(space.iconKey),
                                        size: 15,
                                        color: badgeAccent,
                                      ),
                                      const SizedBox(width: 7),
                                      Flexible(
                                        child: Text(
                                          space.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: badgeAccent,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GlassSurface(
                              borderRadius: BorderRadius.circular(20),
                              elevationShadow: false,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.shield_rounded,
                                    size: 13.5,
                                    color: Color(0xFF10B981),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${controller.totalTrackersBlocked}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.memory_rounded,
                                    size: 13.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    '${controller.warmTabCount}W',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 28),
                        Text(
                          space.isPrivate ? 'Private Space' : 'Aether',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.1,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          space.isPrivate
                              ? 'Ephemeral session · zero trace saved'
                              : 'Calm browsing · uBlock Shield & YouTube Pro active',
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Frosted Glass Hero Search Capsule + 1-Tap Search Engine Switcher
                        GlassSurface(
                          borderRadius: BorderRadius.circular(24),
                          borderColor: spaceColor.withValues(alpha: 0.34),
                          child: Row(
                            children: [
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(24),
                              ),
                              onTap: () => _showSearchEnginePicker(context),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 11, 8, 11),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SiteFavicon(
                                      url: engine.homeUrl,
                                      fallbackText: engine.badge,
                                      accentColor: badgeAccent,
                                      size: 28,
                                      borderRadius: 9,
                                    ),
                                    const SizedBox(width: 3),
                                    Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(24),
                                ),
                                onTap: onOpenOmnibox,
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(4, 16, 16, 16),
                                  child: Text(
                                    'Search ${engine.name} or type /command',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Essentials Quick Access Strip
                    if (!space.isPrivate && essentials.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Text(
                        'ESSENTIALS',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 44,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: essentials.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final t = essentials[index];
                            return GestureDetector(
                              onTap: () => controller.activateTab(t.id),
                              child: GlassSurface(
                                borderRadius: BorderRadius.circular(16),
                                enableBlur: false,
                                elevationShadow: false,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SiteFavicon(
                                      url: t.url,
                                      faviconUrl: t.faviconUrl,
                                      fallbackText: t.monogram,
                                      accentColor: badgeAccent,
                                      size: 22,
                                      borderRadius: 6,
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      t.displayTitle,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Text(
                          'SPEED DIAL',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _showAddSpeedDialDialog(context),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.add_rounded,
                              size: 19,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Frosted Glass Speed Dial Grid with Real Website Favicons
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 114),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.94,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = dials[index];
                    final c = Color(item.colorValue);
                    return GestureDetector(
                      onTap: () => controller.navigateCurrentTab(item.url),
                      onLongPress: () => _confirmDeleteSpeedDial(context, item),
                      child: GlassSurface(
                        borderRadius: BorderRadius.circular(20),
                        elevationShadow: false,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SiteFavicon(
                              url: item.url,
                              fallbackText: item.iconText,
                              accentColor: c,
                              size: 38,
                              borderRadius: 12,
                            ),
                            const SizedBox(height: 7),
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                  childCount: dials.length,
                ),
              ),
            ),
          ],
        ),
      ),
    );
      },
    );
  }

  void _showSearchEnginePicker(BuildContext context) {
    final current = controller.settings.searchEngineId;
    final spaceColor = Color(controller.activeSpace.colorValue);

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text(
                  'Choose Search Engine',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const Divider(height: 1),
              ...SearchEngine.builtIn.map(
                (e) => ListTile(
                  leading: SiteFavicon(
                    url: e.homeUrl,
                    fallbackText: e.badge,
                    accentColor: spaceColor,
                    size: 32,
                    borderRadius: 9,
                  ),
                  title: Text(e.name,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: e.id == current
                      ? Icon(Icons.check_circle_rounded, color: spaceColor)
                      : null,
                  onTap: () {
                    controller.selectSearchEngine(e.id);
                    Navigator.pop(ctx);
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _showAddSpeedDialDialog(BuildContext context) {
    final titleCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    int selectedColor = AetherTheme.accentPalette.first;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final ringColor = Theme.of(ctx).colorScheme.onSurface;
          return AlertDialog(
            title: const Text('Add Speed Dial'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'URL',
                      hintText: 'https://example.com',
                    ),
                    keyboardType: TextInputType.url,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AetherTheme.accentPalette
                        .map((c) => GestureDetector(
                              onTap: () => setState(() => selectedColor = c),
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: Color(c),
                                  shape: BoxShape.circle,
                                  border: c == selectedColor
                                      ? Border.all(
                                          color: ringColor,
                                          width: 2.2,
                                        )
                                      : null,
                                ),
                              ),
                            ))
                        .toList(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (urlCtrl.text.trim().isNotEmpty) {
                    controller.addSpeedDial(
                      title: titleCtrl.text,
                      url: urlCtrl.text,
                      colorValue: selectedColor,
                    );
                  }
                  Navigator.pop(ctx);
                },
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      titleCtrl.dispose();
      urlCtrl.dispose();
    });
  }

  void _confirmDeleteSpeedDial(BuildContext context, SpeedDialItem item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove "${item.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              controller.removeSpeedDial(item.id);
              Navigator.pop(ctx);
            },
            child: const Text('Remove'),
          ),
        ],
      ),
    );
  }
}
