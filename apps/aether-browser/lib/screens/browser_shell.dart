import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../state/browser_controller.dart';
import '../theme/aether_theme.dart';
import '../widgets/bottom_bar.dart';
import '../widgets/gecko_viewport.dart';
import '../widgets/glass_surface.dart';
import '../widgets/shield_boost_sheet.dart';
import '../widgets/zen_sidebar_drawer.dart';
import 'extensions_screen.dart';
import 'library_screen.dart';
import 'new_tab_page.dart';
import 'omnibox_overlay.dart';
import 'settings_screen.dart';
import 'tab_studio_sheet.dart';

class BrowserShell extends StatefulWidget {
  const BrowserShell({super.key, required this.controller});

  final BrowserController controller;

  @override
  State<BrowserShell> createState() => _BrowserShellState();
}

class _BrowserShellState extends State<BrowserShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _omniboxOpen = false;
  final TextEditingController _findCtrl = TextEditingController();
  String? _shownPromptId;
  String? _shownInstallId;
  PageContextMenuEvent? _shownContextMenu;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleControllerAlerts);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerAlerts);
    _findCtrl.dispose();
    super.dispose();
  }

  void _handleControllerAlerts() {
    if (!mounted) return;
    final ctrl = widget.controller;

    final installReq = ctrl.pendingExtensionInstall;
    if (installReq != null && installReq.requestId != _shownInstallId) {
      _shownInstallId = installReq.requestId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showExtensionInstallDialog(installReq);
      });
    }

    final jsPrompt = ctrl.pendingJsPrompt;
    if (jsPrompt != null && jsPrompt.promptId != _shownPromptId) {
      _shownPromptId = jsPrompt.promptId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showJsPromptDialog(jsPrompt);
      });
    }

    final ctxMenu = ctrl.pendingContextMenu;
    if (ctxMenu != null && ctxMenu != _shownContextMenu) {
      _shownContextMenu = ctxMenu;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showPageContextMenu(ctxMenu);
      });
    }
  }

  void _openZenSidebar() {
    if (widget.controller.settings.sidebarOnRight) {
      _scaffoldKey.currentState?.openEndDrawer();
    } else {
      _scaffoldKey.currentState?.openDrawer();
    }
  }

  Future<void> _pushScreen(Widget screen) async {
    widget.controller.setEngineOverlayHidden(true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    if (mounted) {
      widget.controller.setEngineOverlayHidden(false);
    }
  }

  void _openOmnibox() {
    setState(() => _omniboxOpen = true);
    widget.controller.setEngineOverlayHidden(true);
  }

  void _closeOmnibox() {
    setState(() => _omniboxOpen = false);
    widget.controller.setEngineOverlayHidden(false);
  }

  void _openTabStudio() =>
      _pushScreen(TabStudioScreen(controller: widget.controller));

  void _openExtensions() => _pushScreen(
        ExtensionsScreen(
          controller: widget.controller,
          onOpenUrlInBrowser: (url) => widget.controller.navigateCurrentTab(url),
        ),
      );

  void _openLibrary({int initialTab = 0}) => _pushScreen(
        LibraryScreen(
          controller: widget.controller,
          initialTab: initialTab,
          onOpenUrl: (url) => widget.controller.navigateCurrentTab(url),
        ),
      );

  void _openSettings() =>
      _pushScreen(SettingsScreen(controller: widget.controller));

  void _handleSlashCommand(String commandId) {
    final ctrl = widget.controller;
    switch (commandId) {
      case 'compact':
        ctrl.toggleCompactMode();
        break;
      case 'split':
        _showSplitTabPicker(context);
        break;
      case 'sleep':
        ctrl.sleepInactiveTabs();
        break;
      case 'sweep':
        ctrl.sweepUnpinnedTabs();
        break;
      case 'zap':
        ctrl.toggleElementZapper();
        break;
      case 'reader':
        ctrl.toggleReaderMode();
        break;
      case 'dark':
        ctrl.toggleForceDarkForCurrentSite();
        break;
      case 'lock':
        ctrl.lockSpacesNow();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        if (!ctrl.initialized) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final tab = ctrl.activeTab;
        final theme = Theme.of(context);
        final bg = theme.scaffoldBackgroundColor;
        final spaceLocked = ctrl.isSpaceCurrentlyLocked(ctrl.activeSpace);

        // Pure Android Picture-in-Picture mode: crisp video-only surface with zero chrome
        if (ctrl.isInPipMode) {
          return const Scaffold(
            backgroundColor: Colors.black,
            body: RepaintBoundary(
              child: GeckoViewport(
                slot: 'primary',
                backgroundColor: Colors.black,
              ),
            ),
          );
        }

        final showWebSurface = !tab.isHomePage && !_omniboxOpen && !spaceLocked;
        final sidebar = ZenSidebarDrawer(
          controller: ctrl,
          onOpenExtensions: _openExtensions,
          onOpenLibrary: () => _openLibrary(initialTab: 0),
          onOpenSettings: _openSettings,
          onOpenFullTabGrid: _openTabStudio,
        );

        final hideBar = _omniboxOpen ||
            ctrl.isFullScreen ||
            spaceLocked ||
            (!tab.isHomePage &&
                (ctrl.bottomBarHidden || ctrl.settings.compactMode));

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: AetherTheme.overlayStyle(theme.brightness),
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) async {
              if (didPop) return;
              if (ctrl.isGlanceOpen) {
                await ctrl.closeGlance();
                return;
              }
              if (_omniboxOpen) {
                _closeOmnibox();
                return;
              }
              if (ctrl.findBarOpen) {
                ctrl.toggleFindBar(false);
                return;
              }
              if (!spaceLocked && !tab.isHomePage && tab.canGoBack) {
                await ctrl.goBack();
                return;
              }
              if (!spaceLocked && !tab.isHomePage) {
                await ctrl.navigateCurrentTab('aether://home');
                return;
              }
              await SystemNavigator.pop();
            },
            child: Scaffold(
              key: _scaffoldKey,
              resizeToAvoidBottomInset: true,
              drawer: ctrl.settings.sidebarOnRight ? null : sidebar,
              endDrawer: ctrl.settings.sidebarOnRight ? sidebar : null,
              drawerEdgeDragWidth: 32,
              onDrawerChanged: (open) => ctrl.setEngineOverlayHidden(open),
              onEndDrawerChanged: (open) => ctrl.setEngineOverlayHidden(open),
              body: Column(
                children: [
                  if (ctrl.findBarOpen && !tab.isHomePage && !spaceLocked)
                    _buildFindBar(context, ctrl),

                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Primary Viewport, Locked Space Shield, or True Zen Split View
                        if (spaceLocked)
                          _buildLockedWorkspaceScreen(context, ctrl)
                        else if (ctrl.isSplitViewActive)
                          _buildSplitViewWorkspace(context, ctrl, bg)
                        else
                          Stack(
                            fit: StackFit.expand,
                            children: [
                              // SafeArea keeps web pages cleanly below Android status bar
                              Offstage(
                                offstage:
                                    !showWebSurface || ctrl.engineOverlayHidden,
                                child: SafeArea(
                                  top: !ctrl.isFullScreen && !ctrl.findBarOpen,
                                  bottom: false,
                                  child: RepaintBoundary(
                                    child: GeckoViewport(
                                      slot: 'primary',
                                      backgroundColor: bg,
                                    ),
                                  ),
                                ),
                              ),
                              if (tab.isHomePage)
                                NewTabPage(
                                  controller: ctrl,
                                  onOpenOmnibox: _openOmnibox,
                                  onOpenExtensions: _openExtensions,
                                  onOpenLibrary: () =>
                                      _openLibrary(initialTab: 0),
                                  onOpenSidebar: _openZenSidebar,
                                ),
                            ],
                          ),

                        // Subtle Mid-Screen Zen Sidebar Pull Handle (avoids Android edge-back conflict)
                        if (!_omniboxOpen &&
                            !ctrl.isFullScreen &&
                            !ctrl.isGlanceOpen)
                          _buildSidebarPullHandle(context, ctrl),

                        // Zen Frosted Glass Bottom Capsule Bar (or YouTube Native Pro Bar)
                        if (!hideBar)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: AetherBottomBar(
                              controller: ctrl,
                              onOpenOmnibox: _openOmnibox,
                              onOpenSidebar: _openZenSidebar,
                              onOpenShieldSheet: () =>
                                  _showShieldSheet(context),
                              onOpenMenuSheet: () => _showMenuSheet(context),
                            ),
                          ),

                        // Compact Mode / Auto-hidden Frosted Glass Reveal Pill
                        if (hideBar &&
                            !spaceLocked &&
                            !_omniboxOpen &&
                            !ctrl.isFullScreen &&
                            !ctrl.isGlanceOpen)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: MediaQuery.of(context).padding.bottom + 10,
                            child: Center(
                              child: GestureDetector(
                                onTap: () {
                                  if (ctrl.settings.compactMode) {
                                    _openZenSidebar();
                                  } else {
                                    ctrl.setBottomBarHidden(false);
                                  }
                                },
                                onLongPress: () => ctrl.toggleCompactMode(),
                                child: GlassSurface(
                                  borderRadius: BorderRadius.circular(20),
                                  blurSigma: 18,
                                  borderColor:
                                      Color(ctrl.activeSpace.colorValue)
                                          .withValues(alpha: 0.45),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 15,
                                    vertical: 7,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: Color(
                                              ctrl.activeSpace.colorValue),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Text(
                                        tab.displayHost,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                        // Zen Glance Floating Preview Modal
                        if (ctrl.isGlanceOpen)
                          _buildZenGlanceModal(context, ctrl, bg),

                        // Zen Floating Spotlight / Command URL Bar
                        if (_omniboxOpen)
                          OmniboxOverlay(
                            controller: ctrl,
                            onClose: _closeOmnibox,
                            onCommand: _handleSlashCommand,
                          ),

                        // Transient Frosted Glass Status Pill
                        if (ctrl.statusBanner != null)
                          Positioned(
                            top: MediaQuery.of(context).padding.top + 10,
                            left: 20,
                            right: 20,
                            child: IgnorePointer(
                              child: Center(
                                child: GlassSurface(
                                  borderRadius: BorderRadius.circular(24),
                                  blurSigma: 18,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 9,
                                  ),
                                  child: Text(
                                    ctrl.statusBanner!,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.onSurface,
                                    ),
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
          ),
        );
      },
    );
  }

  Widget _buildLockedWorkspaceScreen(
    BuildContext context,
    BrowserController ctrl,
  ) {
    final space = ctrl.activeSpace;
    final spaceColor = Color(space.colorValue);
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        gradient: AetherTheme.workspaceGradient(
          space,
          theme.brightness,
          oled: ctrl.settings.themeMode == 'oled',
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(26),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: spaceColor.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.lock_rounded, color: spaceColor, size: 28),
                ),
                const SizedBox(height: 16),
                Text(
                  '${space.name} is Locked',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Open the Zen Sidebar to enter your PIN or switch workspaces.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _openZenSidebar,
                  icon: const Icon(Icons.lock_open_rounded, size: 18),
                  label: const Text('Unlock Space'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- Mid-Screen Zen Sidebar Pull Handle (conflict-free with Android edge-back) ---

  Widget _buildSidebarPullHandle(
    BuildContext context,
    BrowserController ctrl,
  ) {
    final onRight = ctrl.settings.sidebarOnRight;
    final spaceColor = Color(ctrl.activeSpace.colorValue);
    final scheme = Theme.of(context).colorScheme;

    return Positioned(
      left: onRight ? null : 0,
      right: onRight ? 0 : null,
      top: 0,
      bottom: 110,
      child: Center(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {
            HapticFeedback.selectionClick();
            _openZenSidebar();
          },
          onHorizontalDragEnd: (details) {
            final v = details.primaryVelocity ?? 0;
            if ((!onRight && v > 140) || (onRight && v < -140)) {
              HapticFeedback.selectionClick();
              _openZenSidebar();
            }
          },
          child: SizedBox(
            width: 24,
            height: 76,
            child: Align(
              alignment: onRight ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 4.5,
                height: 44,
                margin: EdgeInsets.only(
                  left: onRight ? 0 : 2.5,
                  right: onRight ? 2.5 : 0,
                ),
                decoration: BoxDecoration(
                  color: spaceColor.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.surface.withValues(alpha: 0.35),
                    width: 0.5,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- True Zen Split View (Stacked Top/Bottom or Side-by-Side) ---

  Widget _buildSplitViewWorkspace(
    BuildContext context,
    BrowserController ctrl,
    Color bg,
  ) {
    final primary = ctrl.activeTab;
    final secondary = ctrl.splitTab!;
    final spaceColor = Color(ctrl.activeSpace.colorValue);
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isRow = ctrl.splitSideBySide;
          final totalExtent =
              isRow ? constraints.maxWidth : constraints.maxHeight;
          const dividerSize = 32.0;
          final usable = (totalExtent - dividerSize).clamp(120.0, 4000.0);
          final firstSize = usable * ctrl.splitRatio;
          final secondSize = usable - firstSize;

          final pane1 = SizedBox(
            width: isRow ? firstSize : constraints.maxWidth,
            height: isRow ? constraints.maxHeight : firstSize,
            child: primary.isHomePage
                ? NewTabPage(
                    controller: ctrl,
                    onOpenOmnibox: _openOmnibox,
                    onOpenExtensions: _openExtensions,
                    onOpenLibrary: () => _openLibrary(initialTab: 0),
                    onOpenSidebar: _openZenSidebar,
                  )
                : GeckoViewport(slot: 'primary', backgroundColor: bg),
          );

          final dividerBar = GestureDetector(
            onPanUpdate: (details) {
              final delta = isRow ? details.delta.dx : details.delta.dy;
              ctrl.setSplitRatio(ctrl.splitRatio + delta / usable);
            },
            child: Container(
              width: isRow ? dividerSize : constraints.maxWidth,
              height: isRow ? constraints.maxHeight : dividerSize,
              color: scheme.surface,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: isRow
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                          onPressed: ctrl.swapSplitPanes,
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.splitscreen_rounded, size: 17),
                          onPressed: ctrl.toggleSplitOrientation,
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close_rounded, size: 17),
                          onPressed: ctrl.closeSplitView,
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: spaceColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${primary.displayHost}  |  ${secondary.displayHost}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Swap Panes',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.swap_vert_rounded, size: 17),
                          onPressed: ctrl.swapSplitPanes,
                        ),
                        IconButton(
                          tooltip: 'Side-by-Side / Stacked',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.view_column_outlined, size: 17),
                          onPressed: ctrl.toggleSplitOrientation,
                        ),
                        IconButton(
                          tooltip: 'Close Split View',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close_rounded, size: 17),
                          onPressed: ctrl.closeSplitView,
                        ),
                      ],
                    ),
            ),
          );

          final pane2 = SizedBox(
            width: isRow ? secondSize : constraints.maxWidth,
            height: isRow ? constraints.maxHeight : secondSize,
            child: secondary.isHomePage
                ? Center(
                    child: FilledButton(
                      onPressed: _openOmnibox,
                      child: const Text('Load page in Split Pane'),
                    ),
                  )
                : GeckoViewport(slot: 'secondary', backgroundColor: bg),
          );

          return isRow
              ? Row(children: [pane1, dividerBar, pane2])
              : Column(children: [pane1, dividerBar, pane2]);
        },
      ),
    );
  }

  // --- Zen Glance Floating Modal Preview ---

  Widget _buildZenGlanceModal(
    BuildContext context,
    BrowserController ctrl,
    Color bg,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final spaceColor = Color(ctrl.activeSpace.colorValue);

    return GestureDetector(
      onTap: ctrl.closeGlance,
      child: Container(
        color: Colors.black.withValues(alpha: 0.58),
        padding: EdgeInsets.fromLTRB(
          14,
          MediaQuery.of(context).padding.top + 16,
          14,
          MediaQuery.of(context).padding.bottom + 24,
        ),
        child: GestureDetector(
          onTap: () {},
          child: Container(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: spaceColor.withValues(alpha: 0.45),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 32,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                // Glance Slim Toolbar
                Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  color: scheme.surface,
                  child: Row(
                    children: [
                      Icon(Icons.visibility_outlined,
                          size: 16, color: spaceColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ctrl.glanceTitle.isNotEmpty
                              ? ctrl.glanceTitle
                              : ctrl.hostOf(ctrl.glanceUrl ?? ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (ctrl.glanceLoading)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      const SizedBox(width: 6),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: ctrl.promoteGlanceToFullTab,
                        icon: const Icon(Icons.open_in_full_rounded, size: 15),
                        label: const Text('Expand',
                            style: TextStyle(fontSize: 12)),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Close Glance',
                        icon: const Icon(Icons.close_rounded, size: 19),
                        onPressed: ctrl.closeGlance,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: GeckoViewport(slot: 'glance', backgroundColor: bg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFindBar(BuildContext context, BrowserController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      bottom: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
        color: scheme.surface,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _findCtrl,
                autofocus: true,
                onChanged: (v) => ctrl.findInPage(v),
                onSubmitted: (v) => ctrl.findInPage(v),
                decoration: const InputDecoration(
                  hintText: 'Find in page...',
                  isDense: true,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.keyboard_arrow_up_rounded),
              onPressed: () => ctrl.findInPage(_findCtrl.text, backwards: true),
            ),
            IconButton(
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              onPressed: () =>
                  ctrl.findInPage(_findCtrl.text, backwards: false),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _findCtrl.clear();
                ctrl.toggleFindBar(false);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showShieldSheet(BuildContext context) {
    final ctrl = widget.controller;
    ctrl.setEngineOverlayHidden(true);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ShieldBoostSheet(controller: ctrl),
    ).whenComplete(() => ctrl.setEngineOverlayHidden(false));
  }

  void _showMenuSheet(BuildContext context) {
    final ctrl = widget.controller;
    final tab = ctrl.activeTab;
    final bookmarked = ctrl.isBookmarked(tab.url);

    ctrl.setEngineOverlayHidden(true);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _QuickActionTile(
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    enabled: tab.canGoBack,
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.goBack();
                    },
                  ),
                  _QuickActionTile(
                    icon: Icons.arrow_forward_rounded,
                    label: 'Forward',
                    enabled: tab.canGoForward,
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.goForward();
                    },
                  ),
                  _QuickActionTile(
                    icon: bookmarked
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    label: bookmarked ? 'Saved' : 'Bookmark',
                    enabled: !tab.isHomePage,
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.toggleBookmarkForActiveTab();
                    },
                  ),
                  _QuickActionTile(
                    icon: Icons.link_rounded,
                    label: 'Clean URL',
                    enabled: !tab.isHomePage,
                    onTap: () {
                      final cleaned = ctrl.cleanUrl(tab.url);
                      Clipboard.setData(ClipboardData(text: cleaned));
                      Navigator.pop(ctx);
                      ctrl.showBanner('Copied clean URL (trackers stripped)');
                    },
                  ),
                  _QuickActionTile(
                    icon: Icons.home_outlined,
                    label: 'Start',
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.navigateCurrentTab('aether://home');
                    },
                  ),
                ],
              ),
              const Divider(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _MenuChip(
                    icon: Icons.splitscreen_rounded,
                    label: ctrl.isSplitViewActive ? 'Close Split' : 'Split View',
                    onTap: () {
                      Navigator.pop(ctx);
                      if (ctrl.isSplitViewActive) {
                        ctrl.closeSplitView();
                      } else {
                        _showSplitTabPicker(context);
                      }
                    },
                  ),
                  _MenuChip(
                    icon: ctrl.settings.compactMode
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                    label: ctrl.settings.compactMode
                        ? 'Exit Compact'
                        : 'Compact Mode',
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.toggleCompactMode();
                    },
                  ),
                  _MenuChip(
                    icon: Icons.extension_outlined,
                    label: 'Extensions (${ctrl.extensions.length})',
                    onTap: () {
                      Navigator.pop(ctx);
                      _openExtensions();
                    },
                  ),
                  _MenuChip(
                    icon: Icons.bookmarks_outlined,
                    label: 'Library',
                    onTap: () {
                      Navigator.pop(ctx);
                      _openLibrary(initialTab: 0);
                    },
                  ),
                  if (!tab.isHomePage) ...[
                    if (ctrl.isMediaPlaying || tab.isYouTube)
                      _MenuChip(
                        icon: Icons.picture_in_picture_alt_rounded,
                        label: 'PiP Video',
                        onTap: () {
                          Navigator.pop(ctx);
                          ctrl.enterPipMode();
                        },
                      ),
                    _MenuChip(
                      icon: Icons.star_border_rounded,
                      label: tab.isEssential
                          ? 'Unpin Essential'
                          : 'Add Essential',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.toggleEssentialTab(tab.id);
                      },
                    ),
                    _MenuChip(
                      icon: Icons.bolt_rounded,
                      label: 'Element Zapper',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.toggleElementZapper();
                      },
                    ),
                    _MenuChip(
                      icon: Icons.chrome_reader_mode_outlined,
                      label: tab.isReaderMode ? 'Exit Reader' : 'Reader Mode',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.toggleReaderMode();
                      },
                    ),
                    _MenuChip(
                      icon: Icons.find_in_page_outlined,
                      label: 'Find in Page',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.toggleFindBar(true);
                      },
                    ),
                  ],
                  _MenuChip(
                    icon: Icons.bedtime_outlined,
                    label: 'Unload Tabs',
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.sleepInactiveTabs();
                    },
                  ),
                  _MenuChip(
                    icon: Icons.tune_rounded,
                    label: 'Settings',
                    onTap: () {
                      Navigator.pop(ctx);
                      _openSettings();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => ctrl.setEngineOverlayHidden(false));
  }

  void _showSplitTabPicker(BuildContext context) {
    final ctrl = widget.controller;
    final candidates =
        ctrl.allTabs.where((t) => t.id != ctrl.activeTabId && !t.isHomePage).toList();

    ctrl.setEngineOverlayHidden(true);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              leading: Icon(Icons.splitscreen_rounded),
              title: Text('Choose Second Tab for Split View',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            if (candidates.isEmpty)
              ListTile(
                leading: const Icon(Icons.public_rounded),
                title: const Text('Open Google in Split Pane'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.openUrlInSplitView('https://www.google.com');
                },
              )
            else
              ...candidates.take(8).map((t) => ListTile(
                    title: Text(t.displayTitle,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(t.displayHost),
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.openSplitViewWithTab(t.id);
                    },
                  )),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ).whenComplete(() => ctrl.setEngineOverlayHidden(false));
  }

  void _showExtensionInstallDialog(PendingExtensionInstall req) {
    final ctrl = widget.controller;
    ctrl.setEngineOverlayHidden(true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.extension_rounded),
            const SizedBox(width: 10),
            Expanded(child: Text('Install ${req.name}?')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (req.version.isNotEmpty)
                Text('Version ${req.version}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              if (req.permissions.isNotEmpty) ...[
                const Text('Permissions:',
                    style:
                        TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 6),
                ...req.permissions.take(12).map((p) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text('• $p', style: const TextStyle(fontSize: 12)),
                    )),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ctrl.respondExtensionInstall(false);
            },
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              ctrl.respondExtensionInstall(true);
            },
            child: const Text('Install'),
          ),
        ],
      ),
    ).whenComplete(() => ctrl.setEngineOverlayHidden(false));
  }

  void _showJsPromptDialog(PendingJsPrompt prompt) {
    final ctrl = widget.controller;
    final inputCtrl = TextEditingController(text: prompt.defaultValue);
    ctrl.setEngineOverlayHidden(true);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        if (prompt.type == 'choice' && prompt.choices.isNotEmpty) {
          return SimpleDialog(
            title:
                Text(prompt.title.isNotEmpty ? prompt.title : 'Choose option'),
            children: [
              for (int i = 0; i < prompt.choices.length; i++)
                SimpleDialogOption(
                  onPressed: () {
                    Navigator.pop(ctx);
                    ctrl.respondJsPrompt(confirmed: true, choiceIndex: i);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(prompt.choices[i]),
                  ),
                ),
              const Divider(height: 8),
              SimpleDialogOption(
                onPressed: () {
                  Navigator.pop(ctx);
                  ctrl.respondJsPrompt(confirmed: false);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return AlertDialog(
          title: Text(prompt.title.isNotEmpty ? prompt.title : 'Page Message'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (prompt.message.isNotEmpty) Text(prompt.message),
              if (prompt.type == 'text') ...[
                const SizedBox(height: 12),
                TextField(controller: inputCtrl, autofocus: true),
              ],
            ],
          ),
          actions: [
            if (prompt.type != 'alert')
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  ctrl.respondJsPrompt(confirmed: false);
                },
                child: const Text('Cancel'),
              ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                ctrl.respondJsPrompt(
                  confirmed: true,
                  textValue: prompt.type == 'text' ? inputCtrl.text : null,
                );
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    ).whenComplete(() {
      inputCtrl.dispose();
      ctrl.setEngineOverlayHidden(false);
    });
  }

  void _showPageContextMenu(PageContextMenuEvent event) {
    final ctrl = widget.controller;
    if (event.linkUrl.isEmpty && event.imageUrl.isEmpty) {
      ctrl.clearContextMenu();
      return;
    }

    ctrl.setEngineOverlayHidden(true);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                event.title.isNotEmpty
                    ? event.title
                    : (event.linkUrl.isNotEmpty
                        ? event.linkUrl
                        : event.imageUrl),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
            const Divider(height: 1),
            if (event.linkUrl.isNotEmpty) ...[
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('Glance Preview (Floating)'),
                subtitle: const Text('Peek without cluttering tabs'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.openGlance(event.linkUrl, title: event.title);
                },
              ),
              ListTile(
                leading: const Icon(Icons.splitscreen_rounded),
                title: const Text('Open in Split View'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.openUrlInSplitView(event.linkUrl);
                },
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: const Text('Open in New Tab'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.openUrlInNewTab(
                    event.linkUrl,
                    activate: true,
                    openerTabId: event.tabId,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.tab_unselected_rounded),
                title: const Text('Open in Background Tab'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.openUrlInNewTab(
                    event.linkUrl,
                    activate: false,
                    openerTabId: event.tabId,
                  );
                  ctrl.showBanner('Opened in background');
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy Clean Link'),
                onTap: () {
                  Clipboard.setData(
                    ClipboardData(text: ctrl.cleanUrl(event.linkUrl)),
                  );
                  Navigator.pop(ctx);
                  ctrl.showBanner('Copied clean URL');
                },
              ),
            ],
            if (event.imageUrl.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.download_rounded),
                title: const Text('Download Image'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.startDownload(event.imageUrl);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ).whenComplete(() {
      ctrl.clearContextMenu();
      ctrl.setEngineOverlayHidden(false);
    });
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 21,
              color: enabled
                  ? scheme.onSurface
                  : scheme.onSurface.withValues(alpha: 0.28),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: enabled
                    ? scheme.onSurfaceVariant
                    : scheme.onSurfaceVariant.withValues(alpha: 0.35),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuChip extends StatelessWidget {
  const _MenuChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: Icon(icon, size: 16),
      label: Text(label,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      onPressed: onTap,
    );
  }
}
