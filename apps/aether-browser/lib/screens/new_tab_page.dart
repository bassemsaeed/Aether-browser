import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';
import '../theme/aether_theme.dart';

/// Zen-clean, calm, atmospheric Start Page with workspace gradient,
/// Essentials row, floating search pill, and minimal Speed Dial grid.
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
    final space = controller.activeSpace;
    final spaceColor = Color(space.colorValue);
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final essentials = controller.essentialTabs;

    return Container(
      decoration: BoxDecoration(
        gradient: AetherTheme.workspaceGradient(space, brightness),
      ),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Calm Workspace Identity Row
                    Row(
                      children: [
                        GestureDetector(
                          onTap: onOpenSidebar,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: spaceColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: spaceColor.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  AetherTheme.iconForSpace(space.iconKey),
                                  size: 15,
                                  color: spaceColor,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  space.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: spaceColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        // Subtle Shield & RAM pill
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color:
                                  scheme.outlineVariant.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.shield_rounded,
                                size: 13.5,
                                color: Color(0xFF34D399),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${controller.totalTrackersBlocked}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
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

                    const SizedBox(height: 36),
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
                          : 'Calm browsing · uBlock Shield & Firefox add-ons active',
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 22),

                    // Zen Translucent Hero Search Bar
                    InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: onOpenOmnibox,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surface.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: spaceColor.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.search_rounded,
                                color: spaceColor, size: 21),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Search ${controller.settings.activeSearchEngine.name} or type /command',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Essentials Quick Access Strip
                    if (!space.isPrivate && essentials.isNotEmpty) ...[
                      const SizedBox(height: 24),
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
                        height: 46,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: essentials.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final t = essentials[index];
                            return ActionChip(
                              backgroundColor:
                                  scheme.surface.withValues(alpha: 0.7),
                              avatar: Text(
                                t.monogram,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: spaceColor,
                                ),
                              ),
                              label: Text(
                                t.displayTitle,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () => controller.activateTab(t.id),
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 26),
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

            // Minimal Calm Speed Dial Tiles
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 100),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.12,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = controller.speedDials[index];
                    final c = Color(item.colorValue);
                    return GestureDetector(
                      onTap: () => controller.navigateCurrentTab(item.url),
                      onLongPress: () => _confirmDeleteSpeedDial(context, item),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: scheme.surface.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color:
                                scheme.outlineVariant.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: c.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Text(
                                item.iconText,
                                style: TextStyle(
                                  fontSize: item.iconText.length > 2 ? 11 : 14,
                                  fontWeight: FontWeight.w800,
                                  color: c,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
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
                  childCount: controller.speedDials.length,
                ),
              ),
            ),
          ],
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
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Add Speed Dial'),
          content: Column(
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
                                  ? Border.all(color: Colors.white, width: 2.2)
                                  : null,
                            ),
                          ),
                        ))
                    .toList(),
              ),
            ],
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
                    title: titleCtrl.text.trim().isEmpty
                        ? urlCtrl.text.trim()
                        : titleCtrl.text.trim(),
                    url: urlCtrl.text.trim(),
                    colorValue: selectedColor,
                  );
                }
                Navigator.pop(ctx);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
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
