import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';
import '../theme/aether_theme.dart';
import '../widgets/site_favicon.dart';

class TabStudioScreen extends StatefulWidget {
  const TabStudioScreen({
    super.key,
    required this.controller,
  });

  final BrowserController controller;

  @override
  State<TabStudioScreen> createState() => _TabStudioScreenState();
}

class _TabStudioScreenState extends State<TabStudioScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _searchAllSpaces = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String get _query => _searchCtrl.text.trim().toLowerCase();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final space = ctrl.activeSpace;
        final spaceColor = Color(space.colorValue);
        final scheme = Theme.of(context).colorScheme;
        final spaceLocked = ctrl.isSpaceCurrentlyLocked(space);
        final rawView = ctrl.settings.tabViewMode;
        final viewMode = (rawView == 'tree' || rawView == 'list') ? rawView : 'grid';

        final allSpaceTabs = ctrl.activeSpaceTabs;
        final pinnedTabs = allSpaceTabs.where((t) => t.isPinned).toList();
        final regularTabs = allSpaceTabs.where((t) => !t.isPinned).toList();

        List<BrowserTab> filteredTabs;
        if (_query.isNotEmpty) {
          final pool = _searchAllSpaces ? ctrl.allTabs : allSpaceTabs;
          filteredTabs = pool
              .where((t) =>
                  t.title.toLowerCase().contains(_query) ||
                  t.url.toLowerCase().contains(_query))
              .toList();
        } else {
          filteredTabs = regularTabs;
        }

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
              tooltip: 'Back to page',
              onPressed: () => Navigator.pop(context),
            ),
            title: Row(
              children: [
                Icon(
                  AetherTheme.iconForSpace(space.iconKey),
                  size: 19,
                  color: spaceColor,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '${space.name} · ${allSpaceTabs.length}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            actions: [
              if (ctrl.closedTabs.isNotEmpty)
                IconButton(
                  tooltip: 'Reopen closed tab',
                  icon: const Icon(Icons.undo_rounded, size: 20),
                  onPressed: () {
                    ctrl.undoCloseTab();
                    Navigator.pop(context);
                  },
                ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  avatar: const Icon(Icons.bedtime_outlined, size: 15),
                  label: Text(
                    '${ctrl.warmTabCount}W · ${ctrl.sleepingTabCount}Z',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Sleep inactive tabs to free RAM',
                  onPressed: ctrl.sleepInactiveTabs,
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              // Spaces Switcher Strip
              SizedBox(
                height: 46,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  scrollDirection: Axis.horizontal,
                  itemCount: ctrl.spaces.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    if (index == ctrl.spaces.length) {
                      return ActionChip(
                        avatar: const Icon(Icons.add_rounded, size: 17),
                        label: const Text('Space'),
                        onPressed: () => _showSpaceEditorDialog(context),
                      );
                    }
                    final sp = ctrl.spaces[index];
                    final selected = sp.id == space.id;
                    final c = Color(sp.colorValue);
                    final onC = AetherTheme.contrastOn(c);
                    final count = ctrl.tabsInSpace(sp.id).length;

                    return GestureDetector(
                      onLongPress: () =>
                          _showSpaceEditorDialog(context, existing: sp),
                      child: ChoiceChip(
                        selected: selected,
                        showCheckmark: false,
                        selectedColor: c,
                        avatar: Icon(
                          AetherTheme.iconForSpace(sp.iconKey),
                          size: 16,
                          color: selected ? onC : c,
                        ),
                        label: Text('${sp.name} ($count)'),
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: selected ? onC : scheme.onSurface,
                        ),
                        onSelected: (_) => ctrl.switchSpace(sp.id),
                      ),
                    );
                  },
                ),
              ),

              if (spaceLocked)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_rounded, size: 42, color: spaceColor),
                          const SizedBox(height: 12),
                          Text(
                            '${space.name} is Locked',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Unlock this space in the Zen Sidebar to manage its tabs.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                // Search + View Switcher + New Folder Controls
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 40,
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: _searchAllSpaces
                                  ? 'Search all spaces...'
                                  : 'Search tabs...',
                              prefixIcon:
                                  const Icon(Icons.search_rounded, size: 18),
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear_rounded,
                                          size: 16),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() {});
                                      },
                                    )
                                  : IconButton(
                                      tooltip: _searchAllSpaces
                                          ? 'Searching all spaces'
                                          : 'Search current space only',
                                      icon: Icon(
                                        Icons.public_rounded,
                                        size: 17,
                                        color: _searchAllSpaces
                                            ? spaceColor
                                            : scheme.onSurfaceVariant,
                                      ),
                                      onPressed: () => setState(() =>
                                          _searchAllSpaces = !_searchAllSpaces),
                                    ),
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 0),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // View Mode Toggle: Grid / Tree / List
                      Container(
                        height: 40,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final item in const [
                              ('grid', Icons.grid_view_rounded, 'Visual Grid'),
                              (
                                'tree',
                                Icons.account_tree_rounded,
                                'Folders & Tree',
                              ),
                              (
                                'list',
                                Icons.view_list_rounded,
                                'Compact Reorderable List',
                              ),
                            ])
                              Tooltip(
                                message: item.$3,
                                child: Material(
                                  color: viewMode == item.$1
                                      ? spaceColor
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(11),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(11),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      ctrl.updateSettings(
                                        ctrl.settings
                                            .copyWith(tabViewMode: item.$1),
                                      );
                                    },
                                    child: SizedBox(
                                      width: 34,
                                      height: 34,
                                      child: Icon(
                                        item.$2,
                                        size: 17,
                                        color: viewMode == item.$1
                                            ? AetherTheme.contrastOn(spaceColor)
                                            : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Pinned Tabs Dock (if any in active space and not searching)
                if (_query.isEmpty && pinnedTabs.isNotEmpty)
                  Container(
                    height: 48,
                    padding: const EdgeInsets.only(bottom: 6),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      scrollDirection: Axis.horizontal,
                      itemCount: pinnedTabs.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final t = pinnedTabs[index];
                        final isActive = t.id == ctrl.activeTabId;
                        return GestureDetector(
                          onLongPress: () => _showTabActionsSheet(context, t),
                          child: InputChip(
                            selected: isActive,
                            selectedColor: spaceColor.withValues(alpha: 0.22),
                            avatar: Icon(
                              Icons.push_pin_rounded,
                              size: 14,
                              color: spaceColor,
                            ),
                            label: Text(
                              t.title.length > 16
                                  ? '${t.title.substring(0, 16)}…'
                                  : t.title,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: () {
                              ctrl.activateTab(t.id);
                              Navigator.pop(context);
                            },
                            onDeleted: () => ctrl.togglePinTab(t.id),
                            deleteIcon:
                                const Icon(Icons.close_rounded, size: 15),
                          ),
                        );
                      },
                    ),
                  ),

                // Main Tab Content Body
                Expanded(
                  child: _query.isNotEmpty
                      ? _buildSearchResults(context, filteredTabs)
                      : viewMode == 'tree'
                          ? _buildTreeAndFoldersView(context, space)
                          : viewMode == 'list'
                              ? _buildCompactReorderableList(
                                  context, allSpaceTabs, spaceColor)
                              : _buildVisualGridView(
                                  context, regularTabs, spaceColor),
                ),
              ],
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  top: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                      ),
                      onPressed: spaceLocked
                          ? null
                          : () => _showFolderEditorDialog(context),
                      icon: const Icon(Icons.create_new_folder_outlined,
                          size: 18),
                      label: const Text(
                        'New Folder',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: spaceColor,
                        foregroundColor: AetherTheme.contrastOn(spaceColor),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                      ),
                      onPressed: spaceLocked
                          ? null
                          : () async {
                              await ctrl.createTab(activate: true);
                              if (context.mounted) Navigator.pop(context);
                            },
                      icon: const Icon(Icons.add_rounded, size: 20),
                      label: Text(
                        space.isPrivate ? 'Private Tab' : 'New Tab',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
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

  // --- Mode 1: Visual Card Grid with Smooth Drag & Drop Reordering ---

  Widget _buildVisualGridView(
    BuildContext context,
    List<BrowserTab> tabs,
    Color spaceColor,
  ) {
    final ctrl = widget.controller;
    final rootFolders = ctrl.foldersInSpace(ctrl.activeSpaceId);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        if (rootFolders.isNotEmpty)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
                scrollDirection: Axis.horizontal,
                itemCount: rootFolders.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final f = rootFolders[index];
                  final fc = Color(f.colorValue);
                  final count =
                      tabs.where((t) => t.folderId == f.id).length;
                  return DragTarget<String>(
                    onAcceptWithDetails: (details) {
                      HapticFeedback.mediumImpact();
                      ctrl.moveTabToFolder(details.data, f.id);
                      ctrl.showBanner('Moved tab into "${f.name}"');
                    },
                    builder: (ctx, candidates, _) {
                      final hovering = candidates.isNotEmpty;
                      return ActionChip(
                        backgroundColor: hovering
                            ? fc.withValues(alpha: 0.35)
                            : fc.withValues(alpha: 0.12),
                        avatar: Icon(Icons.folder_rounded, size: 16, color: fc),
                        label: Text(
                          '${f.name} ($count)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: hovering ? AetherTheme.contrastOn(fc) : null,
                          ),
                        ),
                        onPressed: () {
                          ctrl.updateSettings(
                            ctrl.settings.copyWith(tabViewMode: 'tree'),
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ),
        if (tabs.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                'No unpinned tabs in this space.\nTap + New Tab below.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.05,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final tab = tabs[index];
                  return DragTarget<String>(
                    onWillAcceptWithDetails: (d) => d.data != tab.id,
                    onAcceptWithDetails: (details) {
                      HapticFeedback.lightImpact();
                      ctrl.reorderTabById(details.data, tab.id);
                    },
                    builder: (ctx, candidates, _) {
                      return LongPressDraggable<String>(
                        data: tab.id,
                        delay: const Duration(milliseconds: 220),
                        feedback: Material(
                          color: Colors.transparent,
                          child: SizedBox(
                            width: 170,
                            height: 150,
                            child: Opacity(
                              opacity: 0.92,
                              child: _TabGridCard(
                                tab: tab,
                                isActive: tab.id == ctrl.activeTabId,
                                spaceColor: spaceColor,
                                folderName: _folderNameFor(tab.folderId),
                                folderColor: _folderColorFor(tab.folderId),
                                onTap: () {},
                                onClose: () {},
                                onMore: () {},
                              ),
                            ),
                          ),
                        ),
                        childWhenDragging: Opacity(
                          opacity: 0.35,
                          child: _TabGridCard(
                            tab: tab,
                            isActive: tab.id == ctrl.activeTabId,
                            spaceColor: spaceColor,
                            folderName: _folderNameFor(tab.folderId),
                            folderColor: _folderColorFor(tab.folderId),
                            onTap: () {},
                            onClose: () {},
                            onMore: () {},
                          ),
                        ),
                        child: AnimatedScale(
                          scale: candidates.isNotEmpty ? 1.04 : 1.0,
                          duration: const Duration(milliseconds: 120),
                          child: _TabGridCard(
                            tab: tab,
                            isActive: tab.id == ctrl.activeTabId,
                            spaceColor: spaceColor,
                            folderName: _folderNameFor(tab.folderId),
                            folderColor: _folderColorFor(tab.folderId),
                            onTap: () {
                              ctrl.activateTab(tab.id);
                              Navigator.pop(context);
                            },
                            onClose: () => ctrl.closeTab(tab.id),
                            onMore: () => _showTabActionsSheet(context, tab),
                          ),
                        ),
                      );
                    },
                  );
                },
                childCount: tabs.length,
              ),
            ),
          ),
      ],
    );
  }

  // --- Mode 2: Recursive Nested Folders & Opener Tree View ---

  Widget _buildTreeAndFoldersView(BuildContext context, BrowserSpace space) {
    final ctrl = widget.controller;
    final rootFolders = ctrl.foldersInSpace(space.id, parentFolderId: null);
    final ungroupedTabs = ctrl.activeSpaceTabs
        .where((t) => !t.isPinned && t.folderId == null)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        ...rootFolders.map(
          (f) => _buildFolderBranch(context, f, depth: 0),
        ),
        DragTarget<String>(
          onAcceptWithDetails: (details) {
            ctrl.moveTabToFolder(details.data, null);
            ctrl.showBanner('Moved tab out of folder');
          },
          builder: (ctx, candidates, _) => Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
            child: Row(
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 16,
                  color: candidates.isNotEmpty
                      ? Color(space.colorValue)
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  'Ungrouped Tabs (${ungroupedTabs.length})',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        ..._buildTabTreeRows(context, ungroupedTabs, baseDepth: 0),
      ],
    );
  }

  Widget _buildFolderBranch(
    BuildContext context,
    TabFolder folder, {
    required int depth,
  }) {
    final ctrl = widget.controller;
    final fc = Color(folder.colorValue);
    final scheme = Theme.of(context).colorScheme;
    final childFolders =
        ctrl.foldersInSpace(folder.spaceId, parentFolderId: folder.id);
    final directTabs = ctrl.activeSpaceTabs
        .where((t) => !t.isPinned && t.folderId == folder.id)
        .toList();

    return Padding(
      padding: EdgeInsets.only(left: (depth * 14.0).clamp(0.0, 32.0), bottom: 8),
      child: DragTarget<String>(
        onAcceptWithDetails: (details) {
          HapticFeedback.mediumImpact();
          ctrl.moveTabToFolder(details.data, folder.id);
          ctrl.showBanner('Moved tab into "${folder.name}"');
        },
        builder: (ctx, candidates, _) {
          final hovering = candidates.isNotEmpty;
          return Container(
            decoration: BoxDecoration(
              color: hovering ? fc.withValues(alpha: 0.16) : scheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: hovering ? fc : fc.withValues(alpha: 0.35),
                width: hovering ? 1.8 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => ctrl.toggleFolderCollapsed(folder.id),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
                    child: Row(
                      children: [
                        Icon(
                          folder.isCollapsed
                              ? Icons.keyboard_arrow_right_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: fc,
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          folder.isCollapsed
                              ? Icons.folder_rounded
                              : Icons.folder_open_rounded,
                          size: 19,
                          color: fc,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            folder.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: fc.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${directTabs.length}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: fc,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Add tab in folder',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          onPressed: () async {
                            await ctrl.createTab(
                              folderId: folder.id,
                              activate: true,
                            );
                            if (context.mounted) Navigator.pop(context);
                          },
                        ),
                        PopupMenuButton<String>(
                          iconSize: 18,
                          padding: EdgeInsets.zero,
                          onSelected: (action) {
                            switch (action) {
                              case 'subfolder':
                                _showFolderEditorDialog(
                                  context,
                                  parentFolderId: folder.id,
                                );
                                break;
                              case 'rename':
                                _showFolderEditorDialog(
                                  context,
                                  existing: folder,
                                );
                                break;
                              case 'sleep':
                                ctrl.sleepFolderTabs(folder.id);
                                break;
                              case 'ungroup':
                                ctrl.deleteFolder(folder.id, closeTabs: false);
                                break;
                              case 'delete_all':
                                ctrl.deleteFolder(folder.id, closeTabs: true);
                                break;
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'subfolder',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.create_new_folder_outlined,
                                    size: 18),
                                title: Text('New Nested Sub-folder'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'rename',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.edit_outlined, size: 18),
                                title: Text('Rename / Color'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'sleep',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.bedtime_outlined, size: 18),
                                title: Text('Sleep Folder Tabs'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'ungroup',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.folder_off_outlined, size: 18),
                                title: Text('Ungroup (Keep Tabs)'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete_all',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.delete_outline,
                                    size: 18, color: Colors.redAccent),
                                title: Text('Close Folder & Tabs'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (!folder.isCollapsed) ...[
                  if (directTabs.isEmpty && childFolders.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Text(
                        'Drag tabs here or tap + to add',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (directTabs.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: Column(
                        children: _buildTabTreeRows(
                          context,
                          directTabs,
                          baseDepth: 0,
                        ),
                      ),
                    ),
                  if (childFolders.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                      child: Column(
                        children: childFolders
                            .map((cf) => _buildFolderBranch(
                                  context,
                                  cf,
                                  depth: depth + 1,
                                ))
                            .toList(),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// Renders parent->child opener tree hierarchy cleanly with indentation.
  List<Widget> _buildTabTreeRows(
    BuildContext context,
    List<BrowserTab> tabs, {
    required int baseDepth,
  }) {
    final idsInScope = tabs.map((t) => t.id).toSet();
    final roots = tabs
        .where((t) =>
            t.parentTabId == null || !idsInScope.contains(t.parentTabId))
        .toList();

    final widgets = <Widget>[];
    final visited = <String>{};

    void emitNode(BrowserTab tab, int depth) {
      if (!visited.add(tab.id)) return;
      widgets.add(_buildDraggableTabTile(context, tab, indentDepth: depth));
      final children = tabs.where((c) => c.parentTabId == tab.id);
      for (final c in children) {
        emitNode(c, (depth + 1).clamp(0, 3));
      }
    }

    for (final r in roots) {
      emitNode(r, baseDepth);
    }
    for (final remaining in tabs) {
      if (!visited.contains(remaining.id)) {
        emitNode(remaining, baseDepth);
      }
    }
    return widgets;
  }

  Widget _buildDraggableTabTile(
    BuildContext context,
    BrowserTab tab, {
    int indentDepth = 0,
  }) {
    final ctrl = widget.controller;
    final isActive = tab.id == ctrl.activeTabId;
    final spaceColor = Color(ctrl.activeSpace.colorValue);
    final scheme = Theme.of(context).colorScheme;

    final tile = Container(
      margin: EdgeInsets.only(left: indentDepth * 18.0, bottom: 5),
      decoration: BoxDecoration(
        color: isActive
            ? spaceColor.withValues(alpha: 0.16)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: isActive
              ? spaceColor
              : scheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 10, right: 4),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (indentDepth > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.subdirectory_arrow_right_rounded,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (!tab.isSleeping && !tab.isHomePage)
                SiteFavicon(
                  url: tab.url,
                  faviconUrl: tab.faviconUrl,
                  fallbackText: tab.monogram,
                  accentColor: spaceColor,
                  size: 28,
                  borderRadius: 8,
                )
              else
                CircleAvatar(
                  radius: 14,
                  backgroundColor: tab.isSleeping
                      ? scheme.outlineVariant.withValues(alpha: 0.4)
                      : spaceColor.withValues(alpha: 0.18),
                  child: Icon(
                    tab.isSleeping
                        ? Icons.bedtime_rounded
                        : Icons.home_rounded,
                    size: 14,
                    color: tab.isSleeping ? scheme.onSurfaceVariant : spaceColor,
                  ),
                ),
            ],
          ),
          title: Text(
            tab.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              color:
                  tab.isSleeping ? scheme.onSurfaceVariant : scheme.onSurface,
            ),
          ),
          subtitle: Text(
            tab.isSleeping ? 'Sleeping · ${tab.displayHost}' : tab.displayHost,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.more_horiz_rounded, size: 18),
                onPressed: () => _showTabActionsSheet(context, tab),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => ctrl.closeTab(tab.id),
              ),
            ],
          ),
          onTap: () {
            ctrl.activateTab(tab.id);
            Navigator.pop(context);
          },
        ),
      ),
    );

    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != tab.id,
      onAcceptWithDetails: (d) {
        HapticFeedback.selectionClick();
        ctrl.reorderTabById(d.data, tab.id);
      },
      builder: (ctx, candidates, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (candidates.isNotEmpty)
            Container(
              height: 2.5,
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: spaceColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          LongPressDraggable<String>(
            data: tab.id,
            delay: const Duration(milliseconds: 220),
            feedback: Material(
              color: Colors.transparent,
              child: SizedBox(
                width: 260,
                child: Opacity(opacity: 0.9, child: tile),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.35, child: tile),
            child: tile,
          ),
        ],
      ),
    );
  }

  // --- Mode 3: Compact Reorderable List (instant drag-handle reordering!) ---

  Widget _buildCompactReorderableList(
    BuildContext context,
    List<BrowserTab> tabs,
    Color spaceColor,
  ) {
    final ctrl = widget.controller;
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: tabs.length,
      onReorderItem: (oldIndex, newIndex) {
        HapticFeedback.selectionClick();
        ctrl.reorderTabsInSpace(ctrl.activeSpaceId, oldIndex, newIndex);
      },
      itemBuilder: (context, index) {
        final tab = tabs[index];
        final isActive = tab.id == ctrl.activeTabId;
        final scheme = Theme.of(context).colorScheme;
        final folderName = _folderNameFor(tab.folderId);

        return Dismissible(
          key: ValueKey('compact_${tab.id}'),
          direction: DismissDirection.endToStart,
          onDismissed: (_) => ctrl.closeTab(tab.id),
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 18),
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.delete_outline, color: Colors.redAccent),
          ),
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: isActive
                  ? spaceColor.withValues(alpha: 0.16)
                  : scheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isActive
                    ? spaceColor
                    : scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 6, right: 4),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 19,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (!tab.isSleeping && !tab.isHomePage)
                      SiteFavicon(
                        url: tab.url,
                        faviconUrl: tab.faviconUrl,
                        fallbackText: tab.monogram,
                        accentColor: spaceColor,
                        size: 26,
                        borderRadius: 7,
                      )
                    else
                      Icon(
                        tab.isPinned
                            ? Icons.push_pin_rounded
                            : tab.isSleeping
                                ? Icons.bedtime_rounded
                                : Icons.home_outlined,
                        size: 18,
                        color: tab.isPinned
                            ? spaceColor
                            : scheme.onSurfaceVariant,
                      ),
                  ],
                ),
                title: Text(
                  tab.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                subtitle: Text(
                  [
                    tab.displayHost,
                    if (tab.isPinned) 'Pinned',
                    if (folderName != null) '📁 $folderName',
                    if (tab.isSleeping) 'Sleeping',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.more_vert_rounded, size: 18),
                  onPressed: () => _showTabActionsSheet(context, tab),
                ),
                onTap: () {
                  ctrl.activateTab(tab.id);
                  Navigator.pop(context);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSearchResults(BuildContext context, List<BrowserTab> tabs) {
    if (tabs.isEmpty) {
      return const Center(child: Text('No matching tabs found.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
      itemCount: tabs.length,
      itemBuilder: (ctx, i) => _buildDraggableTabTile(ctx, tabs[i]),
    );
  }

  String? _folderNameFor(String? folderId) {
    if (folderId == null) return null;
    for (final f in widget.controller.folders) {
      if (f.id == folderId) return f.name;
    }
    return null;
  }

  Color? _folderColorFor(String? folderId) {
    if (folderId == null) return null;
    for (final f in widget.controller.folders) {
      if (f.id == folderId) return Color(f.colorValue);
    }
    return null;
  }

  // --- Action Sheets & Dialogs ---

  void _showTabActionsSheet(BuildContext context, BrowserTab tab) {
    final ctrl = widget.controller;
    final spaceFolders = ctrl.allFoldersInSpace(tab.spaceId);

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  tab.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  tab.url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(
                  tab.isPinned
                      ? Icons.push_pin_outlined
                      : Icons.push_pin_rounded,
                ),
                title: Text(tab.isPinned ? 'Unpin Tab' : 'Pin Tab'),
                onTap: () {
                  ctrl.togglePinTab(tab.id);
                  Navigator.pop(ctx);
                },
              ),
              if (!tab.isHomePage && tab.id != ctrl.activeTabId)
                ListTile(
                  leading: Icon(
                    tab.isSleeping
                        ? Icons.wb_sunny_outlined
                        : Icons.bedtime_outlined,
                  ),
                  title: Text(tab.isSleeping
                      ? 'Wake Tab'
                      : 'Put Tab to Sleep (Save RAM)'),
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
                leading: const Icon(Icons.folder_outlined),
                title: const Text('Move to Folder'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showMoveToFolderPicker(context, tab, spaceFolders);
                },
              ),
              ListTile(
                leading: const Icon(Icons.workspaces_outlined),
                title: const Text('Move to Space'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showMoveToSpacePicker(context, tab);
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
              ListTile(
                leading: const Icon(Icons.close_rounded,
                    color: Colors.redAccent),
                title: const Text('Close Tab',
                    style: TextStyle(color: Colors.redAccent)),
                onTap: () {
                  ctrl.closeTab(tab.id);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMoveToFolderPicker(
    BuildContext context,
    BrowserTab tab,
    List<TabFolder> folders,
  ) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text(
                  'Move Tab to Folder',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.layers_clear_outlined),
                title: const Text('Ungrouped (No Folder)'),
                trailing: tab.folderId == null
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  widget.controller.moveTabToFolder(tab.id, null);
                  Navigator.pop(ctx);
                },
              ),
              ...folders.map(
                (f) => ListTile(
                  leading:
                      Icon(Icons.folder_rounded, color: Color(f.colorValue)),
                  title: Text(f.name),
                  trailing: tab.folderId == f.id
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () {
                    widget.controller.moveTabToFolder(tab.id, f.id);
                    Navigator.pop(ctx);
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: const Text('+ Create New Folder'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showFolderEditorDialog(context, attachTabId: tab.id);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _showMoveToSpacePicker(BuildContext context, BrowserTab tab) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text(
                  'Move Tab to Space',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              ...widget.controller.spaces.map(
                (s) => ListTile(
                  leading: Icon(
                    AetherTheme.iconForSpace(s.iconKey),
                    color: Color(s.colorValue),
                  ),
                  title: Text(s.name),
                  trailing: tab.spaceId == s.id
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () {
                    widget.controller.moveTabToSpace(tab.id, s.id);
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

  void _showFolderEditorDialog(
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
        builder: (ctx, setState) {
          final ringColor = Theme.of(ctx).colorScheme.onSurface;
          return AlertDialog(
            title: Text(
              existing != null
                  ? 'Edit Folder'
                  : parentFolderId != null
                      ? 'New Nested Sub-folder'
                      : 'New Tab Folder',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Folder Name',
                      hintText: 'e.g. Research, Docs, Shopping',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AetherTheme.accentPalette.map((c) {
                      return GestureDetector(
                        onTap: () => setState(() => colorVal = c),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Color(c),
                            shape: BoxShape.circle,
                            border: c == colorVal
                                ? Border.all(color: ringColor, width: 2.5)
                                : null,
                          ),
                        ),
                      );
                    }).toList(),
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
                  if (existing != null) {
                    widget.controller.updateFolder(
                      existing.id,
                      name: nameCtrl.text.trim().isEmpty
                          ? existing.name
                          : nameCtrl.text.trim(),
                      colorValue: colorVal,
                    );
                  } else {
                    final created = widget.controller.createFolder(
                      name: nameCtrl.text.trim().isEmpty
                          ? 'Group'
                          : nameCtrl.text.trim(),
                      colorValue: colorVal,
                      parentFolderId: parentFolderId,
                    );
                    if (attachTabId != null) {
                      widget.controller
                          .moveTabToFolder(attachTabId, created.id);
                    }
                  }
                  Navigator.pop(ctx);
                },
                child: Text(existing != null ? 'Save' : 'Create'),
              ),
            ],
          );
        },
      ),
    ).whenComplete(nameCtrl.dispose);
  }

  void _showSpaceEditorDialog(
    BuildContext context, {
    BrowserSpace? existing,
  }) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    String iconKey = existing?.iconKey ?? 'compass';
    int colorVal = existing?.colorValue ?? AetherTheme.accentPalette.first;
    bool isPrivate = existing?.isPrivate ?? false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final ringColor = Theme.of(ctx).colorScheme.onSurface;
          return AlertDialog(
            title: Text(existing != null ? 'Edit Space' : 'Create Workspace'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Space Name',
                      hintText: 'e.g. Dev, Media, Travel',
                    ),
                  ),
                  if (existing == null) ...[
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Private / Incognito Space'),
                      subtitle:
                          const Text('Isolated cookies, zero history saved'),
                      value: isPrivate,
                      onChanged: (v) => setState(() => isPrivate = v),
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Text('Color',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AetherTheme.accentPalette.map((c) {
                      return GestureDetector(
                        onTap: () => setState(() => colorVal = c),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Color(c),
                            shape: BoxShape.circle,
                            border: c == colorVal
                                ? Border.all(color: ringColor, width: 2.5)
                                : null,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text('Icon',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: AetherTheme.spaceIcons.entries.map((entry) {
                      final selected = entry.key == iconKey;
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => iconKey = entry.key),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: selected
                                ? Color(colorVal).withValues(alpha: 0.25)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selected
                                  ? Color(colorVal)
                                  : Colors.grey.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Icon(entry.value, size: 19),
                        ),
                      );
                    }).toList(),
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
                    );
                  } else {
                    widget.controller.createSpace(
                      name: nameCtrl.text.trim().isEmpty
                          ? 'Workspace'
                          : nameCtrl.text.trim(),
                      iconKey: iconKey,
                      colorValue: colorVal,
                      isPrivate: isPrivate,
                    );
                  }
                  Navigator.pop(ctx);
                },
                child: Text(existing != null ? 'Save' : 'Create'),
              ),
            ],
          );
        },
      ),
    ).whenComplete(nameCtrl.dispose);
  }
}

class _TabGridCard extends StatelessWidget {
  const _TabGridCard({
    required this.tab,
    required this.isActive,
    required this.spaceColor,
    required this.onTap,
    required this.onClose,
    required this.onMore,
    this.folderName,
    this.folderColor,
  });

  final BrowserTab tab;
  final bool isActive;
  final Color spaceColor;
  final String? folderName;
  final Color? folderColor;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = folderColor ?? spaceColor;

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isActive
                ? spaceColor
                : scheme.outlineVariant.withValues(alpha: 0.7),
            width: isActive ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Card top bar
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
              color: accent.withValues(alpha: isActive ? 0.18 : 0.08),
              child: Row(
                children: [
                  Icon(
                    tab.isSleeping
                        ? Icons.bedtime_rounded
                        : tab.isHomePage
                            ? Icons.home_rounded
                            : tab.isSecure
                                ? Icons.lock_rounded
                                : Icons.public_rounded,
                    size: 13.5,
                    color: tab.isSleeping ? scheme.onSurfaceVariant : accent,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      tab.displayHost,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onClose,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, size: 15),
                    ),
                  ),
                ],
              ),
            ),
            // Card body
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tab.displayTitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.28,
                        fontWeight: FontWeight.w600,
                        color: tab.isSleeping
                            ? scheme.onSurfaceVariant
                            : scheme.onSurface,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        if (folderName != null)
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                folderName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ),
                          )
                        else if (tab.isSleeping)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Sleeping',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        const Spacer(),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: onMore,
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(
                              Icons.more_horiz_rounded,
                              size: 18,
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
          ],
        ),
      ),
    );
  }
}
