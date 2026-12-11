import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';
import '../theme/aether_theme.dart';

/// Zen-inspired calm vertical sidebar drawer featuring:
/// - Atmospheric per-workspace gradient tint
/// - Global Essentials squircle grid
/// - Workspace Pinned Tabs (with Reset to Pinned URL)
/// - Recursive Collapsible Tab Folders with drag-and-drop
/// - Unpinned "Today" tabs with dim unloaded indicator & one-tap Sweep
/// - Locked Space PIN gate
/// - Bottom Workspace Icon Dock
class ZenSidebarDrawer extends StatefulWidget {
  const ZenSidebarDrawer({
    super.key,
    required this.controller,
    required this.onOpenExtensions,
    required this.onOpenLibrary,
    required this.onOpenSettings,
    required this.onOpenFullTabGrid,
  });

  final BrowserController controller;
  final VoidCallback onOpenExtensions;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenFullTabGrid;

  @override
  State<ZenSidebarDrawer> createState() => _ZenSidebarDrawerState();
}

class _ZenSidebarDrawerState extends State<ZenSidebarDrawer> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final space = ctrl.activeSpace;
        final spaceColor = Color(space.colorValue);
        final scheme = Theme.of(context).colorScheme;
        final brightness = Theme.of(context).brightness;
        final locked = ctrl.isSpaceCurrentlyLocked(space);

        final essentials = ctrl.essentialTabs;
        final spaceTabs = ctrl.activeSpaceTabs;
        final q = _searchCtrl.text.trim().toLowerCase();

        final pinnedTabs = spaceTabs
            .where((t) =>
                t.isPinned &&
                (q.isEmpty ||
                    t.displayTitle.toLowerCase().contains(q) ||
                    t.url.toLowerCase().contains(q)))
            .toList();
        final ungroupedTabs = spaceTabs
            .where((t) =>
                !t.isPinned &&
                t.folderId == null &&
                (q.isEmpty ||
                    t.displayTitle.toLowerCase().contains(q) ||
                    t.url.toLowerCase().contains(q)))
            .toList();
        final rootFolders = ctrl.foldersInSpace(space.id, parentFolderId: null);

        return Drawer(
          width: (MediaQuery.of(context).size.width * 0.84).clamp(285.0, 355.0),
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            decoration: BoxDecoration(
              gradient: AetherTheme.workspaceGradient(space, brightness),
              border: Border(
                right: ctrl.settings.sidebarOnRight
                    ? BorderSide.none
                    : BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                left: ctrl.settings.sidebarOnRight
                    ? BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                      )
                    : BorderSide.none,
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  // Top Calm Workspace Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: spaceColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            AetherTheme.iconForSpace(space.iconKey),
                            size: 16,
                            color: spaceColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      space.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                  ),
                                  if (space.useContainerIsolation &&
                                      !space.isPrivate)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 5),
                                      child: Tooltip(
                                        message: 'Container-isolated cookies',
                                        child: Icon(
                                          Icons.inventory_2_outlined,
                                          size: 13,
                                          color: spaceColor.withValues(alpha: 0.8),
                                        ),
                                      ),
                                    ),
                                  if (space.isLocked)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 4),
                                      child: Icon(
                                        locked
                                            ? Icons.lock_rounded
                                            : Icons.lock_open_rounded,
                                        size: 13,
                                        color: spaceColor,
                                      ),
                                    ),
                                ],
                              ),
                              Text(
                                '${ctrl.warmTabCount} warm · ${ctrl.sleepingTabCount} unloaded',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Search tabs',
                          icon: Icon(
                            _showSearch
                                ? Icons.search_off_rounded
                                : Icons.search_rounded,
                            size: 19,
                          ),
                          onPressed: () {
                            setState(() {
                              _showSearch = !_showSearch;
                              if (!_showSearch) _searchCtrl.clear();
                            });
                          },
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Visual Grid & All Views',
                          icon: const Icon(Icons.grid_view_rounded, size: 18),
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onOpenFullTabGrid();
                          },
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Compact Mode',
                          icon: Icon(
                            ctrl.settings.compactMode
                                ? Icons.fullscreen_exit_rounded
                                : Icons.fullscreen_rounded,
                            size: 19,
                            color: ctrl.settings.compactMode
                                ? spaceColor
                                : null,
                          ),
                          onPressed: () {
                            ctrl.toggleCompactMode();
                            Navigator.pop(context);
                          },
                        ),
                      ],
                    ),
                  ),

                  if (_showSearch)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
                      child: SizedBox(
                        height: 36,
                        child: TextField(
                          controller: _searchCtrl,
                          autofocus: true,
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            hintText: 'Filter workspace tabs...',
                            prefixIcon: Icon(Icons.search_rounded, size: 16),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ),

                  // Global Zen Essentials Grid (shown in non-private spaces)
                  if (!space.isPrivate && essentials.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: essentials.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.12,
                        ),
                        itemBuilder: (context, index) {
                          final tab = essentials[index];
                          final isActive = tab.id == ctrl.activeTabId;
                          return GestureDetector(
                            onTap: () {
                              ctrl.activateTab(tab.id);
                              Navigator.pop(context);
                            },
                            onLongPress: () =>
                                _showTabContextSheet(context, tab),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? spaceColor.withValues(alpha: 0.24)
                                    : scheme.surface.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isActive
                                      ? spaceColor
                                      : scheme.outlineVariant
                                          .withValues(alpha: 0.45),
                                  width: isActive ? 1.5 : 0.8,
                                ),
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        tab.monogram,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: isActive
                                              ? spaceColor
                                              : scheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4),
                                        child: Text(
                                          tab.displayTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (tab.hasDriftedFromPinned)
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: spaceColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                  // Main Scrollable Workspace Tab List (or Locked Space Gate)
                  Expanded(
                    child: locked
                        ? _buildLockedSpaceGate(context, space, spaceColor)
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(10, 2, 10, 14),
                            children: [
                              // Pinned Tabs in Workspace
                              if (pinnedTabs.isNotEmpty) ...[
                                _SectionLabel(
                                  label: 'PINNED',
                                  trailing: null,
                                ),
                                ...pinnedTabs.map(
                                  (t) => _buildZenTabRow(
                                    context,
                                    t,
                                    spaceColor,
                                  ),
                                ),
                              ],

                              // Recursive Zen Tab Folders
                              if (rootFolders.isNotEmpty ||
                                  pinnedTabs.isNotEmpty)
                                const SizedBox(height: 4),
                              ...rootFolders.map(
                                (f) => _buildZenFolderBranch(
                                  context,
                                  f,
                                  spaceColor,
                                  q,
                                  depth: 0,
                                ),
                              ),

                              // Zen Hairline Divider + Today / Sweep Header
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(4, 8, 2, 6),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Divider(
                                        color: scheme.outlineVariant
                                            .withValues(alpha: 0.55),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () =>
                                          _showFolderDialog(context),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.create_new_folder_outlined,
                                              size: 13.5,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Folder',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: ctrl.sweepUnpinnedTabs,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.cleaning_services_outlined,
                                              size: 13,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Sweep',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // + New Tab Zen Action Row
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () async {
                                  await ctrl.createTab(activate: true);
                                  if (context.mounted) Navigator.pop(context);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.add_rounded,
                                        size: 18,
                                        color: spaceColor,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        space.isPrivate
                                            ? 'New Private Tab'
                                            : 'New Tab',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const Spacer(),
                                      if (ctrl.closedTabs.isNotEmpty)
                                        GestureDetector(
                                          onTap: () {
                                            ctrl.undoCloseTab();
                                            Navigator.pop(context);
                                          },
                                          child: Text(
                                            'Undo close',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: spaceColor,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 2),

                              // Unpinned Today Tabs (Drop target to remove from folders)
                              DragTarget<String>(
                                onAcceptWithDetails: (d) {
                                  ctrl.moveTabToFolder(d.data, null);
                                },
                                builder: (ctx, _, _) => Column(
                                  children: ungroupedTabs
                                      .map((t) => _buildZenTabRow(
                                            context,
                                            t,
                                            spaceColor,
                                          ))
                                      .toList(),
                                ),
                              ),
                            ],
                          ),
                  ),

                  // Bottom Utility Strip + Zen Workspace Icon Dock
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Zen Workspace Icon Dock
                        SizedBox(
                          height: 40,
                          child: Row(
                            children: [
                              Expanded(
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: ctrl.spaces.length + 1,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 6),
                                  itemBuilder: (context, index) {
                                    if (index == ctrl.spaces.length) {
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () => _showSpaceDialog(context),
                                        child: Container(
                                          width: 36,
                                          height: 36,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: scheme.surface
                                                .withValues(alpha: 0.45),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: const Icon(Icons.add_rounded,
                                              size: 18),
                                        ),
                                      );
                                    }
                                    final sp = ctrl.spaces[index];
                                    final selected = sp.id == space.id;
                                    final c = Color(sp.colorValue);
                                    return GestureDetector(
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        ctrl.switchSpace(sp.id);
                                      },
                                      onLongPress: () => _showSpaceDialog(
                                        context,
                                        existing: sp,
                                      ),
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 180),
                                        padding: EdgeInsets.symmetric(
                                          horizontal: selected ? 12 : 9,
                                        ),
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? c.withValues(alpha: 0.24)
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: selected
                                              ? Border.all(
                                                  color: c.withValues(
                                                      alpha: 0.65),
                                                )
                                              : null,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              AetherTheme.iconForSpace(
                                                  sp.iconKey),
                                              size: 17,
                                              color: selected
                                                  ? c
                                                  : scheme.onSurfaceVariant,
                                            ),
                                            if (selected) ...[
                                              const SizedBox(width: 6),
                                              Text(
                                                sp.name,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: c,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        // Calm Minimal Utility Row (Library, Extensions, Unload RAM, Settings)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _DockBtn(
                              icon: Icons.bookmarks_outlined,
                              label: 'Library',
                              onTap: () {
                                Navigator.pop(context);
                                widget.onOpenLibrary();
                              },
                            ),
                            _DockBtn(
                              icon: Icons.extension_outlined,
                              label: 'Add-ons',
                              onTap: () {
                                Navigator.pop(context);
                                widget.onOpenExtensions();
                              },
                            ),
                            _DockBtn(
                              icon: Icons.bedtime_outlined,
                              label: 'Unload',
                              onTap: ctrl.sleepInactiveTabs,
                            ),
                            _DockBtn(
                              icon: Icons.tune_rounded,
                              label: 'Settings',
                              onTap: () {
                                Navigator.pop(context);
                                widget.onOpenSettings();
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLockedSpaceGate(
    BuildContext context,
    BrowserSpace space,
    Color spaceColor,
  ) {
    final pinCtrl = TextEditingController();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: spaceColor.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.lock_rounded, color: spaceColor, size: 26),
            ),
            const SizedBox(height: 14),
            Text(
              '${space.name} is Locked',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Enter your Space Lock PIN to reveal tabs (default: ${widget.controller.settings.spaceLockPin})',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 170,
              child: TextField(
                controller: pinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(hintText: 'PIN'),
                onSubmitted: (v) {
                  if (!widget.controller.unlockSpacesWithPin(v)) {
                    widget.controller.showBanner('Incorrect PIN');
                  }
                },
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: spaceColor),
              onPressed: () {
                if (!widget.controller.unlockSpacesWithPin(pinCtrl.text)) {
                  widget.controller.showBanner('Incorrect PIN');
                }
              },
              child: const Text('Unlock Space'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildZenFolderBranch(
    BuildContext context,
    TabFolder folder,
    Color spaceColor,
    String query, {
    required int depth,
  }) {
    final ctrl = widget.controller;
    final fc = Color(folder.colorValue);
    final scheme = Theme.of(context).colorScheme;
    final childFolders =
        ctrl.foldersInSpace(folder.spaceId, parentFolderId: folder.id);
    final directTabs = ctrl.activeSpaceTabs
        .where((t) =>
            !t.isPinned &&
            t.folderId == folder.id &&
            (query.isEmpty ||
                t.displayTitle.toLowerCase().contains(query) ||
                t.url.toLowerCase().contains(query)))
        .toList();

    return Padding(
      padding: EdgeInsets.only(left: depth * 12.0, bottom: 4),
      child: DragTarget<String>(
        onAcceptWithDetails: (d) {
          HapticFeedback.mediumImpact();
          ctrl.moveTabToFolder(d.data, folder.id);
          ctrl.showBanner('Filed into "${folder.name}"');
        },
        builder: (ctx, candidates, _) {
          final hovering = candidates.isNotEmpty;
          return Container(
            decoration: BoxDecoration(
              color: hovering
                  ? fc.withValues(alpha: 0.16)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: hovering ? Border.all(color: fc, width: 1.2) : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => ctrl.toggleFolderCollapsed(folder.id),
                  onLongPress: () => _showFolderActions(context, folder),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 7, 4, 7),
                    child: Row(
                      children: [
                        Icon(
                          folder.isCollapsed
                              ? Icons.chevron_right_rounded
                              : Icons.expand_more_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          folder.isCollapsed
                              ? Icons.folder_rounded
                              : Icons.folder_open_rounded,
                          size: 16,
                          color: fc,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            folder.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${directTabs.length}',
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _showFolderActions(context, folder),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(
                              Icons.more_horiz_rounded,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!folder.isCollapsed)
                  Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: fc.withValues(alpha: 0.35),
                            width: 1.2,
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.only(left: 6),
                      child: Column(
                        children: [
                          ...directTabs.map(
                            (t) => _buildZenTabRow(context, t, spaceColor),
                          ),
                          ...childFolders.map(
                            (cf) => _buildZenFolderBranch(
                              context,
                              cf,
                              spaceColor,
                              query,
                              depth: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildZenTabRow(
    BuildContext context,
    BrowserTab tab,
    Color spaceColor,
  ) {
    final ctrl = widget.controller;
    final isActive = tab.id == ctrl.activeTabId;
    final isSplit = tab.id == ctrl.splitTabId;
    final scheme = Theme.of(context).colorScheme;

    final row = AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: tab.isSleeping ? 0.56 : 1.0,
      child: Container(
        margin: const EdgeInsets.only(bottom: 3),
        decoration: BoxDecoration(
          color: isActive
              ? spaceColor.withValues(alpha: 0.18)
              : isSplit
                  ? spaceColor.withValues(alpha: 0.1)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: isActive
              ? Border.all(color: spaceColor.withValues(alpha: 0.45), width: 0.9)
              : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: () {
            ctrl.activateTab(tab.id);
            Navigator.pop(context);
          },
          onLongPress: () => _showTabContextSheet(context, tab),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 8, 4, 8),
            child: Row(
              children: [
                // Crisp icon / monogram badge
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isActive
                        ? spaceColor.withValues(alpha: 0.25)
                        : scheme.surface.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: tab.isSleeping
                      ? Icon(
                          Icons.bedtime_rounded,
                          size: 12,
                          color: scheme.onSurfaceVariant,
                        )
                      : tab.isHomePage
                          ? Icon(
                              Icons.home_outlined,
                              size: 13,
                              color: isActive
                                  ? spaceColor
                                  : scheme.onSurfaceVariant,
                            )
                          : Text(
                              tab.monogram,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: isActive
                                    ? spaceColor
                                    : scheme.onSurface,
                              ),
                            ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    tab.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (isSplit)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(Icons.splitscreen_rounded,
                        size: 13, color: spaceColor),
                  ),
                if (tab.hasDriftedFromPinned)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      ctrl.resetPinnedTabUrl(tab.id);
                      Navigator.pop(context);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.replay_rounded,
                          size: 15, color: spaceColor),
                    ),
                  ),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => ctrl.closeTab(tab.id),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.close_rounded,
                      size: 15,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return LongPressDraggable<String>(
      data: tab.id,
      delay: const Duration(milliseconds: 350),
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: 240,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: spaceColor),
            ),
            child: Text(
              tab.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: row),
      child: row,
    );
  }

  // --- Dialogs & Action Sheets ---

  void _showTabContextSheet(BuildContext context, BrowserTab tab) {
    final ctrl = widget.controller;
    final folders = ctrl.allFoldersInSpace(tab.spaceId);

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  tab.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  tab.displayHost,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Divider(height: 1),
              if (!tab.isPrivate && !tab.isHomePage)
                ListTile(
                  leading: Icon(
                    tab.isEssential
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                  ),
                  title: Text(tab.isEssential
                      ? 'Remove from Essentials'
                      : 'Add to Essentials (Global)'),
                  onTap: () {
                    ctrl.toggleEssentialTab(tab.id);
                    Navigator.pop(ctx);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.push_pin_outlined),
                title: Text(tab.isPinned ? 'Unpin Tab' : 'Pin Tab'),
                onTap: () {
                  ctrl.togglePinTab(tab.id);
                  Navigator.pop(ctx);
                },
              ),
              if (tab.hasDriftedFromPinned)
                ListTile(
                  leading: const Icon(Icons.replay_rounded),
                  title: const Text('Reset to Pinned URL'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.pop(context);
                    ctrl.resetPinnedTabUrl(tab.id);
                  },
                ),
              if (tab.id != ctrl.activeTabId)
                ListTile(
                  leading: const Icon(Icons.splitscreen_rounded),
                  title: const Text('Open in Split View'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.pop(context);
                    ctrl.openSplitViewWithTab(tab.id);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Rename Tab'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showRenameTabDialog(context, tab);
                },
              ),
              if (!tab.isEssential)
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: const Text('Move to Folder'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showFolderPicker(context, tab, folders);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.workspaces_outlined),
                title: const Text('Move to Space'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showSpacePicker(context, tab);
                },
              ),
              if (!tab.isHomePage && tab.id != ctrl.activeTabId)
                ListTile(
                  leading: const Icon(Icons.bedtime_outlined),
                  title: Text(tab.isSleeping ? 'Wake Tab' : 'Unload Tab (Free RAM)'),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (tab.isSleeping) {
                      ctrl.activateTab(tab.id);
                      Navigator.pop(context);
                    } else {
                      ctrl.sleepTab(tab.id);
                    }
                  },
                ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Duplicate Tab'),
                onTap: () {
                  ctrl.duplicateTab(tab.id);
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _showRenameTabDialog(BuildContext context, BrowserTab tab) {
    final nameCtrl = TextEditingController(text: tab.displayTitle);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Tab'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Custom Title (blank resets)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              widget.controller.renameTab(tab.id, nameCtrl.text);
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showFolderPicker(
    BuildContext context,
    BrowserTab tab,
    List<TabFolder> folders,
  ) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('Move to Folder',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: const Icon(Icons.layers_clear_outlined),
              title: const Text('None (Ungrouped)'),
              onTap: () {
                widget.controller.moveTabToFolder(tab.id, null);
                Navigator.pop(ctx);
              },
            ),
            ...folders.map((f) => ListTile(
                  leading:
                      Icon(Icons.folder_rounded, color: Color(f.colorValue)),
                  title: Text(f.name),
                  onTap: () {
                    widget.controller.moveTabToFolder(tab.id, f.id);
                    Navigator.pop(ctx);
                  },
                )),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('+ Create New Folder'),
              onTap: () {
                Navigator.pop(ctx);
                _showFolderDialog(context, attachTabId: tab.id);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showSpacePicker(BuildContext context, BrowserTab tab) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('Move to Workspace',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            ...widget.controller.spaces.map((s) => ListTile(
                  leading: Icon(
                    AetherTheme.iconForSpace(s.iconKey),
                    color: Color(s.colorValue),
                  ),
                  title: Text(s.name),
                  onTap: () {
                    widget.controller.moveTabToSpace(tab.id, s.id);
                    Navigator.pop(ctx);
                  },
                )),
          ],
        ),
      ),
    );
  }

  void _showFolderActions(BuildContext context, TabFolder folder) {
    final ctrl = widget.controller;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.folder_rounded, color: Color(folder.colorValue)),
              title: Text(folder.name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: const Text('New Tab in Folder'),
              onTap: () async {
                Navigator.pop(ctx);
                Navigator.pop(context);
                await ctrl.createTab(folderId: folder.id, activate: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('New Nested Sub-folder'),
              onTap: () {
                Navigator.pop(ctx);
                _showFolderDialog(context, parentFolderId: folder.id);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename / Color'),
              onTap: () {
                Navigator.pop(ctx);
                _showFolderDialog(context, existing: folder);
              },
            ),
            ListTile(
              leading: const Icon(Icons.bedtime_outlined),
              title: const Text('Unload Folder Tabs'),
              onTap: () {
                Navigator.pop(ctx);
                ctrl.sleepFolderTabs(folder.id);
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_off_outlined),
              title: const Text('Ungroup (Keep Tabs)'),
              onTap: () {
                Navigator.pop(ctx);
                ctrl.deleteFolder(folder.id, closeTabs: false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Delete Folder & Tabs',
                  style: TextStyle(color: Colors.redAccent)),
              onTap: () {
                Navigator.pop(ctx);
                ctrl.deleteFolder(folder.id, closeTabs: true);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showFolderDialog(
    BuildContext context, {
    TabFolder? existing,
    String? parentFolderId,
    String? attachTabId,
  }) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    int colorVal = existing?.colorValue ?? AetherTheme.accentPalette.first;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(existing != null
              ? 'Edit Folder'
              : parentFolderId != null
                  ? 'Nested Sub-folder'
                  : 'New Folder'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Folder Name'),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AetherTheme.accentPalette
                    .map((c) => GestureDetector(
                          onTap: () => setState(() => colorVal = c),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: c == colorVal
                                  ? Border.all(color: Colors.white, width: 2.5)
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
                if (existing != null) {
                  widget.controller.updateFolder(
                    existing.id,
                    name: nameCtrl.text.trim().isEmpty
                        ? existing.name
                        : nameCtrl.text.trim(),
                    colorValue: colorVal,
                  );
                } else {
                  final f = widget.controller.createFolder(
                    name: nameCtrl.text.trim().isEmpty
                        ? 'Folder'
                        : nameCtrl.text.trim(),
                    colorValue: colorVal,
                    parentFolderId: parentFolderId,
                  );
                  if (attachTabId != null) {
                    widget.controller.moveTabToFolder(attachTabId, f.id);
                  }
                }
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showSpaceDialog(BuildContext context, {BrowserSpace? existing}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final routeCtrl =
        TextEditingController(text: existing?.routingPattern ?? '');
    String iconKey = existing?.iconKey ?? 'compass';
    int colorVal = existing?.colorValue ?? AetherTheme.accentPalette.first;
    int bgVal = existing?.secondaryColorValue ??
        AetherTheme.gradientBackdropPalette.first;
    bool isPrivate = existing?.isPrivate ?? false;
    bool container = existing?.useContainerIsolation ?? true;
    bool locked = existing?.isLocked ?? false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(existing != null ? 'Workspace Settings' : 'New Workspace'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Space Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: routeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Auto-Route Domains (Regex)',
                    hintText: 'github.com|figma.com',
                  ),
                ),
                const SizedBox(height: 8),
                if (existing == null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Private Space'),
                    value: isPrivate,
                    onChanged: (v) => setState(() => isPrivate = v),
                  ),
                if (!isPrivate)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Container Cookie Isolation'),
                    subtitle: const Text('Separate logins from other spaces'),
                    value: container,
                    onChanged: (v) => setState(() => container = v),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Lock Space with PIN'),
                  value: locked,
                  onChanged: (v) => setState(() => locked = v),
                ),
                const SizedBox(height: 8),
                const Text('Accent & Theme Gradient',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: AetherTheme.accentPalette
                      .map((c) => GestureDetector(
                            onTap: () => setState(() => colorVal = c),
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: Color(c),
                                shape: BoxShape.circle,
                                border: c == colorVal
                                    ? Border.all(
                                        color: Colors.white, width: 2.2)
                                    : null,
                              ),
                            ),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: AetherTheme.gradientBackdropPalette
                      .map((c) => GestureDetector(
                            onTap: () => setState(() => bgVal = c),
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: Color(c),
                                borderRadius: BorderRadius.circular(7),
                                border: c == bgVal
                                    ? Border.all(
                                        color: Colors.white, width: 2.2)
                                    : null,
                              ),
                            ),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: AetherTheme.spaceIcons.entries
                      .map((e) => InkWell(
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => setState(() => iconKey = e.key),
                            child: Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: e.key == iconKey
                                    ? Color(colorVal).withValues(alpha: 0.25)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: e.key == iconKey
                                      ? Color(colorVal)
                                      : Colors.grey.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Icon(e.value, size: 17),
                            ),
                          ))
                      .toList(),
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null && widget.controller.spaces.length > 1)
              TextButton(
                onPressed: () {
                  widget.controller.deleteSpace(existing.id);
                  Navigator.pop(ctx);
                },
                child: const Text('Delete',
                    style: TextStyle(color: Colors.redAccent)),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (existing != null) {
                  widget.controller.updateSpace(
                    existing.id,
                    name: nameCtrl.text.trim().isEmpty
                        ? existing.name
                        : nameCtrl.text.trim(),
                    iconKey: iconKey,
                    colorValue: colorVal,
                    secondaryColorValue: bgVal,
                    useContainerIsolation: container,
                    isLocked: locked,
                    routingPattern: routeCtrl.text.trim(),
                  );
                } else {
                  widget.controller.createSpace(
                    name: nameCtrl.text.trim().isEmpty
                        ? 'Workspace'
                        : nameCtrl.text.trim(),
                    iconKey: iconKey,
                    colorValue: colorVal,
                    secondaryColorValue: bgVal,
                    isPrivate: isPrivate,
                    useContainerIsolation: container,
                    isLocked: locked,
                    routingPattern: routeCtrl.text.trim(),
                  );
                }
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, this.trailing});
  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 4, 4),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.9,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

class _DockBtn extends StatelessWidget {
  const _DockBtn({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: scheme.onSurfaceVariant),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
