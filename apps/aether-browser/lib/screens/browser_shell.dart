import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';
import '../theme/aether_theme.dart';
import '../widgets/bottom_bar.dart';
import '../widgets/gecko_viewport.dart';
import '../widgets/glass_surface.dart';
import '../widgets/shield_boost_sheet.dart';
import '../widgets/site_favicon.dart';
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

  // Persistent keys ensure primary & secondary GeckoViewports are NEVER destroyed/recreated
  // across Split View, orientation flips, Space Lock, Start Page, or PiP transitions.
  final GlobalKey _primaryGeckoKey = GlobalKey();
  final GlobalKey _secondaryGeckoKey = GlobalKey();

  // Transform-only split divider drag preview (0 PlatformView resizes per frame).
  final ValueNotifier<double?> _splitDragRatioNotifier =
      ValueNotifier<double?>(null);

  bool _omniboxOpen = false;
  String? _omniboxTargetTabId;
  final TextEditingController _findCtrl = TextEditingController();
  Timer? _findDebounce;
  String? _shownPromptId;
  String? _shownInstallId;
  PageContextMenuEvent? _shownContextMenu;

  @override
  void initState() {
    super.initState();
    widget.controller.alertsVersionNotifier.addListener(_handleControllerAlerts);
    _handleControllerAlerts();
  }

  @override
  void dispose() {
    widget.controller.alertsVersionNotifier
        .removeListener(_handleControllerAlerts);
    _findDebounce?.cancel();
    _findCtrl.dispose();
    _splitDragRatioNotifier.dispose();
    super.dispose();
  }

  static Color? _parseHexColor(String hex) {
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    } else if (clean.length == 8) {
      final val = int.tryParse(clean, radix: 16);
      if (val != null) return Color(val);
    }
    return null;
  }

  void _handleControllerAlerts() {
    if (!mounted) return;
    final ctrl = widget.controller;

    final installReq = ctrl.pendingExtensionInstall;
    if (installReq == null) {
      _shownInstallId = null;
    } else if (installReq.requestId != _shownInstallId) {
      _shownInstallId = installReq.requestId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showExtensionInstallDialog(installReq);
      });
    }

    final jsPrompt = ctrl.pendingJsPrompt;
    if (jsPrompt == null) {
      _shownPromptId = null;
    } else if (jsPrompt.promptId != _shownPromptId) {
      _shownPromptId = jsPrompt.promptId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showJsPromptDialog(jsPrompt);
      });
    }

    final ctxMenu = ctrl.pendingContextMenu;
    if (ctxMenu == null) {
      _shownContextMenu = null;
    } else if (ctxMenu != _shownContextMenu) {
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

  void _openOmnibox({String? targetTabId}) {
    if (_omniboxOpen && _omniboxTargetTabId == targetTabId) return;
    setState(() {
      _omniboxOpen = true;
      _omniboxTargetTabId = targetTabId;
    });
  }

  void _closeOmnibox() {
    if (!_omniboxOpen) return;
    setState(() {
      _omniboxOpen = false;
      _omniboxTargetTabId = null;
    });
  }

  void _openTabStudio() =>
      _pushScreen(TabStudioScreen(controller: widget.controller));

  void _openExtensions() => _pushScreen(
        ExtensionsScreen(
          controller: widget.controller,
          onOpenUrlInBrowser: widget.controller.navigateCurrentTab,
        ),
      );

  void _openLibraryDefault() => _openLibrary(initialTab: 0);

  void _openLibrary({int initialTab = 0}) => _pushScreen(
        LibraryScreen(
          controller: widget.controller,
          initialTab: initialTab,
          onOpenUrl: widget.controller.navigateCurrentTab,
        ),
      );

  void _openSettings() =>
      _pushScreen(SettingsScreen(controller: widget.controller));

  void _openShieldSheet() => _showShieldSheet(context);

  void _openMenuSheet() => _showMenuSheet(context);

  void _handleSlashCommand(String commandId) {
    final ctrl = widget.controller;
    switch (commandId) {
      case 'glance':
        ctrl.openGlance(
          ctrl.settings.activeSearchEngine.homeUrl,
          title: 'Quick Lookup',
        );
        break;
      case 'pdf':
        ctrl.saveCurrentPageAsPdf();
        break;
      case 'print':
        ctrl.printCurrentPage();
        break;
      case 'share':
        ctrl.shareCurrentPage();
        break;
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
    final ctrl = widget.controller;
    final theme = Theme.of(context);
    final bg = theme.scaffoldBackgroundColor;
    final padding = MediaQuery.paddingOf(context);
    final topInset = padding.top;
    final bottomInset = padding.bottom;

    return ValueListenableBuilder<LayoutModeState>(
      valueListenable: ctrl.layoutModeNotifier,
      builder: (context, layout, _) {
        if (!layout.initialized) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final isPip = layout.isPipMode;
        final spaceLocked = layout.isSpaceLocked;
        final sidebar = ZenSidebarDrawer(
          controller: ctrl,
          onOpenExtensions: _openExtensions,
          onOpenLibrary: _openLibraryDefault,
          onOpenSettings: _openSettings,
          onOpenFullTabGrid: _openTabStudio,
        );

        final shellScaffold = PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final scaffoldState = _scaffoldKey.currentState;
            if (scaffoldState != null) {
              if (scaffoldState.isDrawerOpen) {
                scaffoldState.closeDrawer();
                return;
              }
              if (scaffoldState.isEndDrawerOpen) {
                scaffoldState.closeEndDrawer();
                return;
              }
            }
            if (ctrl.isExtensionPopupOpen) {
              await ctrl.closeExtensionPopup();
              return;
            }
            if (ctrl.isFullScreen) {
              await ctrl.exitFullScreen();
              return;
            }
            if (ctrl.isGlanceOpen) {
              if (ctrl.glanceCanGoBack) {
                await ctrl.goBackInGlance();
              } else {
                await ctrl.closeGlance();
              }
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
            final tab = ctrl.activeTab;
            final lockedNow = ctrl.isSpaceCurrentlyLocked(ctrl.activeSpace);
            if (!lockedNow && tab.isReaderMode) {
              await ctrl.toggleReaderMode();
              return;
            }
            if (!lockedNow && !tab.isHomePage && tab.canGoBack) {
              await ctrl.goBack();
              return;
            }
            if (!lockedNow &&
                !tab.isHomePage &&
                tab.parentTabId != null &&
                ctrl.hasTab(tab.parentTabId!)) {
              await ctrl.closeTab(tab.id);
              return;
            }
            if (!lockedNow && !tab.isHomePage) {
              await ctrl.navigateCurrentTab('aether://home');
              return;
            }
            await SystemNavigator.pop();
          },
          child: Scaffold(
            key: _scaffoldKey,
            backgroundColor: isPip ? Colors.black : bg,
            // Prevent Omnibox IME keyboard animation from resizing GeckoViewport!
            resizeToAvoidBottomInset: !_omniboxOpen,
            drawer: isPip || layout.sidebarOnRight ? null : sidebar,
            endDrawer: isPip || !layout.sidebarOnRight ? null : sidebar,
            drawerScrimColor: Colors.black.withValues(alpha: 0.34),
            drawerEdgeDragWidth: 28,
            body: Column(
              children: [
                if (!isPip &&
                    layout.isFindBarOpen &&
                    !layout.isHomePage &&
                    !spaceLocked)
                  _buildFindBar(context, ctrl),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Persistent GeckoViewport Stage (primary NEVER unmounts across
                      // Normal, Split View, Orientation Flip, Space Lock, Home, or PiP!)
                      _buildPersistentViewportStage(
                        context,
                        ctrl,
                        layout,
                        bg,
                        topInset,
                      ),

                      // Subtle Mid-Screen Zen Sidebar Pull Handle (avoids Android edge-back conflict)
                      if (!isPip && !_omniboxOpen && !layout.isFullscreen)
                        ValueListenableBuilder<GlanceOverlayState>(
                          valueListenable: ctrl.glanceNotifier,
                          builder: (context, glance, _) {
                            if (glance.isOpen) return const SizedBox.shrink();
                            return _buildSidebarPullHandle(
                                context, ctrl, layout);
                          },
                        ),

                      // Transform-Only Bottom Capsule Bar + Reveal Pill + Background Media Pill
                      _buildChromeOverlays(
                        context,
                        ctrl,
                        layout,
                        bottomInset,
                      ),

                      // Zen Glance Floating Preview Modal (scoped to glanceNotifier)
                      if (!isPip)
                        ValueListenableBuilder<GlanceOverlayState>(
                          valueListenable: ctrl.glanceNotifier,
                          builder: (context, glance, _) {
                            if (!glance.isOpen) {
                              return const SizedBox.shrink();
                            }
                            return _buildZenGlanceModal(
                              context,
                              ctrl,
                              glance,
                              bg,
                              topInset,
                              bottomInset,
                            );
                          },
                        ),

                      // Zen Floating Spotlight / Command URL Bar
                      if (!isPip && _omniboxOpen)
                        OmniboxOverlay(
                          controller: ctrl,
                          targetTabId: _omniboxTargetTabId,
                          onClose: _closeOmnibox,
                          onCommand: _handleSlashCommand,
                        ),

                      // Isolated Transient Status Pill (zero root BrowserShell rebuilds)
                      if (!isPip)
                        Positioned(
                          top: topInset + 10,
                          left: 20,
                          right: 20,
                          child: IgnorePointer(
                            child: ValueListenableBuilder<String?>(
                              valueListenable: ctrl.bannerNotifier,
                              builder: (_, banner, _) {
                                if (banner == null) {
                                  return const SizedBox.shrink();
                                }
                                return Center(
                                  child: GlassSurface(
                                    borderRadius: BorderRadius.circular(24),
                                    tintColor: const Color(0xF5151924),
                                    borderColor:
                                        Colors.white.withValues(alpha: 0.20),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 9,
                                    ),
                                    child: Text(
                                      banner,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

        // Single clean AnnotatedRegion driven narrowly by activeTabChromeNotifier.
        // Passing shellScaffold as `child` guarantees themeColor changes NEVER rebuild Scaffold!
        return ValueListenableBuilder<ActiveTabChromeState>(
          valueListenable: ctrl.activeTabChromeNotifier,
          child: shellScaffold,
          builder: (_, chrome, child) {
            final pageTopColor = (!isPip && !chrome.isHomePage && !spaceLocked)
                ? _parseHexColor(chrome.themeColorHex)
                : null;
            final effectiveTopColor =
                isPip ? Colors.black : (pageTopColor ?? bg);
            final topBarBrightness =
                ThemeData.estimateBrightnessForColor(effectiveTopColor);
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: AetherTheme.overlayStyle(topBarBrightness),
              child: child!,
            );
          },
        );
      },
    );
  }

  /// Stable viewport stage keeping primary `GeckoViewport` mounted at index 0
  /// across EVERY layout transition (Normal, Split, Row/Column flip, Lock, Home, PiP).
  ///
  /// PiP safety invariant: when `layout.isPipMode == true`, primary `GeckoViewport`
  /// is guaranteed full-bleed `(0, 0, maxW, maxH)` with `Offstage(offstage: false)`.
  Widget _buildPersistentViewportStage(
    BuildContext context,
    BrowserController ctrl,
    LayoutModeState layout,
    Color bg,
    double topInset,
  ) {
    final isPip = layout.isPipMode;
    final spaceLocked = layout.isSpaceLocked;
    final secondaryTab = layout.isSplitView ? ctrl.splitTab : null;
    final isSplit = !isPip && !spaceLocked && secondaryTab != null;
    final isRow = layout.splitHorizontal;
    final showTopStatusStrip = !isPip &&
        layout.showStatusStrip &&
        !layout.isFullscreen &&
        !layout.isFindBarOpen &&
        !layout.isHomePage &&
        !spaceLocked &&
        !isSplit;
    final stripH = (showTopStatusStrip && topInset > 0) ? topInset : 0.0;

    // PiP MUST ALWAYS keep the primary GeckoViewport visible and full-bleed!
    final showPrimaryWeb = isPip ||
        (!layout.isHomePage && !spaceLocked && !layout.engineOverlayHidden);

    return ValueListenableBuilder<double>(
      valueListenable: ctrl.splitRatioNotifier,
      builder: (context, splitRatio, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final maxH = constraints.maxHeight;

            double p1Left = 0;
            double p1Top = stripH;
            double p1Width = maxW;
            double p1Height = (maxH - stripH).clamp(0.0, 10000.0);

            double divLeft = 0;
            double divTop = 0;
            double divWidth = 0;
            double divHeight = 0;

            double p2Left = 0;
            double p2Top = 0;
            double p2Width = 0;
            double p2Height = 0;

            const double dividerSize = 32.0;
            double splitTop = 0;
            double splitH = maxH;
            double usable = 120.0;

            if (isSplit) {
              splitTop = topInset;
              splitH = (maxH - splitTop).clamp(120.0, 4000.0);
              final totalExtent = isRow ? maxW : splitH;
              usable = (totalExtent - dividerSize).clamp(120.0, 4000.0);
              final clampedRatio = splitRatio.clamp(0.22, 0.78);
              final firstSize = usable * clampedRatio;
              final secondSize = (usable - firstSize).clamp(40.0, 4000.0);

              if (isRow) {
                p1Left = 0;
                p1Top = splitTop;
                p1Width = firstSize;
                p1Height = splitH;

                divLeft = firstSize;
                divTop = splitTop;
                divWidth = dividerSize;
                divHeight = splitH;

                p2Left = firstSize + dividerSize;
                p2Top = splitTop;
                p2Width = secondSize;
                p2Height = splitH;
              } else {
                p1Left = 0;
                p1Top = splitTop;
                p1Width = maxW;
                p1Height = firstSize;

                divLeft = 0;
                divTop = splitTop + firstSize;
                divWidth = maxW;
                divHeight = dividerSize;

                p2Left = 0;
                p2Top = splitTop + firstSize + dividerSize;
                p2Width = maxW;
                p2Height = secondSize;
              }
            }

            final showSecondaryWeb =
                isSplit && !secondaryTab.isHomePage && !layout.engineOverlayHidden;

            return Stack(
              fit: StackFit.expand,
              children: [
                // 0. Persistent Primary GeckoViewport — ALWAYS child 0, NEVER unmounts!
                Positioned(
                  left: p1Left,
                  top: p1Top,
                  width: p1Width,
                  height: p1Height,
                  child: Offstage(
                    offstage: !showPrimaryWeb,
                    child: GeckoViewport(
                      key: _primaryGeckoKey,
                      slot: 'primary',
                      backgroundColor: isPip ? Colors.black : bg,
                    ),
                  ),
                ),

                // 1. Primary Start Page overlay (when on aether://home)
                if (!isPip && !spaceLocked && layout.isHomePage)
                  Positioned(
                    left: p1Left,
                    top: p1Top,
                    width: p1Width,
                    height: p1Height,
                    child: NewTabPage(
                      controller: ctrl,
                      onOpenOmnibox: _openOmnibox,
                      onOpenExtensions: _openExtensions,
                      onOpenLibrary: _openLibraryDefault,
                      onOpenSidebar: _openZenSidebar,
                    ),
                  ),

                // 2. Isolated Top Status Strip in dedicated RepaintBoundary
                if (stripH > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: stripH,
                    child: RepaintBoundary(
                      child: ValueListenableBuilder<ActiveTabChromeState>(
                        valueListenable: ctrl.activeTabChromeNotifier,
                        builder: (_, chrome, _) {
                          final effectiveTopColor =
                              _parseHexColor(chrome.themeColorHex) ?? bg;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            color: effectiveTopColor,
                          );
                        },
                      ),
                    ),
                  ),

                // 3. Split View Secondary Pane (keyed so Row<->Column flip never unmounts it)
                if (isSplit)
                  Positioned(
                    left: p2Left,
                    top: p2Top,
                    width: p2Width,
                    height: p2Height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Offstage(
                          offstage: !showSecondaryWeb,
                          child: GeckoViewport(
                            key: _secondaryGeckoKey,
                            slot: 'secondary',
                            backgroundColor: bg,
                          ),
                        ),
                        if (secondaryTab.isHomePage)
                          Center(
                            child: FilledButton(
                              onPressed: () =>
                                  _openOmnibox(targetTabId: secondaryTab.id),
                              child: const Text('Load page in Split Pane'),
                            ),
                          ),
                      ],
                    ),
                  ),

                // 4. Split View Divider Bar (drag drives transform-only preview; commits onPanEnd)
                if (isSplit)
                  Positioned(
                    left: divLeft,
                    top: divTop,
                    width: divWidth,
                    height: divHeight,
                    child: _buildSplitDividerBar(
                      context,
                      ctrl,
                      layout,
                      secondaryTab,
                      isRow: isRow,
                      usableExtent: usable,
                    ),
                  ),

                // 5. Transform-Only Split Drag Visual Guide Overlay (0 PlatformView resizes during drag!)
                if (isSplit)
                  ValueListenableBuilder<double?>(
                    valueListenable: _splitDragRatioNotifier,
                    builder: (_, dragRatio, _) {
                      if (dragRatio == null) return const SizedBox.shrink();
                      final guidePos = usable * dragRatio;
                      final spaceColor = Color(layout.activeSpaceColorValue);
                      return IgnorePointer(
                        child: RepaintBoundary(
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Transform.translate(
                              offset: isRow
                                  ? Offset(guidePos, splitTop)
                                  : Offset(0, splitTop + guidePos),
                              child: Container(
                                width: isRow ? dividerSize : maxW,
                                height: isRow ? splitH : dividerSize,
                                alignment: Alignment.center,
                                color: spaceColor.withValues(alpha: 0.22),
                                child: Container(
                                  width: isRow ? 3 : 48,
                                  height: isRow ? 48 : 3,
                                  decoration: BoxDecoration(
                                    color: spaceColor,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                // 6. Locked Space Shield Screen (sits above offstage GeckoViewport)
                if (!isPip && spaceLocked)
                  Positioned.fill(
                    child: _buildLockedWorkspaceScreen(context, ctrl),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildSplitDividerBar(
    BuildContext context,
    BrowserController ctrl,
    LayoutModeState layout,
    BrowserTab secondary, {
    required bool isRow,
    required double usableExtent,
  }) {
    final spaceColor = Color(layout.activeSpaceColorValue);
    final scheme = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) {
        _splitDragRatioNotifier.value = ctrl.splitRatioNotifier.value;
      },
      onPanUpdate: (details) {
        final delta = isRow ? details.delta.dx : details.delta.dy;
        final current =
            _splitDragRatioNotifier.value ?? ctrl.splitRatioNotifier.value;
        _splitDragRatioNotifier.value =
            (current + delta / usableExtent).clamp(0.22, 0.78);
      },
      onPanEnd: (_) {
        final committed = _splitDragRatioNotifier.value;
        _splitDragRatioNotifier.value = null;
        if (committed != null) {
          ctrl.updateSplitRatio(committed, persist: true);
        }
      },
      onPanCancel: () {
        final committed = _splitDragRatioNotifier.value;
        _splitDragRatioNotifier.value = null;
        if (committed != null) {
          ctrl.updateSplitRatio(committed, persist: true);
        }
      },
      child: Container(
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
                    child: ValueListenableBuilder<ActiveTabChromeState>(
                      valueListenable: ctrl.activeTabChromeNotifier,
                      builder: (_, chrome, _) => Text(
                        '${chrome.host}  |  ${secondary.displayHost}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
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
  }

  /// Transform-only Bottom Bar + Reveal Pill + Background Media Pill.
  /// Keeps AetherBottomBar and Reveal Pill mounted in separate RepaintBoundarys
  /// so scroll direction flips only animate a GPU TransformLayer (zero unmount/remount!).
  Widget _buildChromeOverlays(
    BuildContext context,
    BrowserController ctrl,
    LayoutModeState layout,
    double bottomInset,
  ) {
    final isPip = layout.isPipMode;
    final spaceLocked = layout.isSpaceLocked;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<bool>(
      valueListenable: ctrl.bottomBarHiddenNotifier,
      builder: (context, scrollHidden, _) {
        final hideBar = isPip ||
            _omniboxOpen ||
            layout.isFullscreen ||
            spaceLocked ||
            (!layout.isHomePage && (scrollHidden || layout.isCompactMode));

        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. Transform-Only Bottom Capsule Bar (never unmounts on scroll!)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: hideBar,
                child: ExcludeSemantics(
                  excluding: hideBar,
                  child: AnimatedSlide(
                    offset: hideBar ? const Offset(0, 1.5) : Offset.zero,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: Offstage(
                      offstage: isPip,
                      child: AetherBottomBar(
                        controller: ctrl,
                        onOpenOmnibox: _openOmnibox,
                        onOpenSidebar: _openZenSidebar,
                        onOpenShieldSheet: _openShieldSheet,
                        onOpenMenuSheet: _openMenuSheet,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // 2. Transform-Only Compact / Auto-Hidden Reveal Pill (never unmounts on scroll!)
            Positioned(
              left: 0,
              right: 0,
              bottom: bottomInset + 12,
              child: ValueListenableBuilder<GlanceOverlayState>(
                valueListenable: ctrl.glanceNotifier,
                builder: (_, glance, _) {
                  final showReveal = hideBar &&
                      !isPip &&
                      !spaceLocked &&
                      !_omniboxOpen &&
                      !layout.isFullscreen &&
                      !glance.isOpen;
                  return IgnorePointer(
                    ignoring: !showReveal,
                    child: ExcludeSemantics(
                      excluding: !showReveal,
                      child: AnimatedSlide(
                        offset:
                            showReveal ? Offset.zero : const Offset(0, 3.0),
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: Offstage(
                          offstage: isPip || layout.isHomePage,
                          child: RepaintBoundary(
                            child: Center(
                              child: _CompactRevealPill(
                                controller: ctrl,
                                isDark: isDark,
                                isCompactMode: layout.isCompactMode,
                                onOpenOmnibox: _openOmnibox,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // 3. Global Background Media Mini-Player (scoped to mediaNotifier)
            if (!isPip && !hideBar && !_omniboxOpen)
              Positioned(
                left: 14,
                right: 14,
                bottom: bottomInset + 76,
                child: ValueListenableBuilder<GlanceOverlayState>(
                  valueListenable: ctrl.glanceNotifier,
                  builder: (_, glance, _) {
                    if (glance.isOpen) return const SizedBox.shrink();
                    return ValueListenableBuilder<BackgroundMediaState>(
                      valueListenable: ctrl.mediaNotifier,
                      builder: (_, media, _) {
                        if (!media.isPlaying || !media.isBackground) {
                          return const SizedBox.shrink();
                        }
                        return _buildBackgroundMediaPill(
                          ctrl,
                          media,
                          Color(layout.activeSpaceColorValue),
                        );
                      },
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildBackgroundMediaPill(
    BrowserController ctrl,
    BackgroundMediaState media,
    Color spaceColor,
  ) {
    final label =
        media.title.isNotEmpty ? media.title : 'Playing in background';
    return GlassSurface(
      height: 44,
      borderRadius: BorderRadius.circular(22),
      tintColor: const Color(0xF2151924),
      borderColor: spaceColor.withValues(alpha: 0.45),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.graphic_eq_rounded,
              size: 15,
              color: Color(0xFF10B981),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                if (media.tabId.isNotEmpty) {
                  ctrl.activateTab(media.tabId);
                }
              },
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: media.isMuted ? 'Unmute' : 'Mute',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            icon: Icon(
              media.isMuted
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_rounded,
              size: 18,
              color: media.isMuted ? Colors.amberAccent : Colors.white70,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              ctrl.mediaControl('toggleMute');
            },
          ),
          IconButton(
            tooltip: media.isPlaying ? 'Pause' : 'Play',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            icon: Icon(
              media.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              size: 20,
              color: Colors.white,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              ctrl.mediaControl('togglePlayPause');
            },
          ),
          IconButton(
            tooltip: 'Stop Media',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 30, height: 34),
            icon: const Icon(
              Icons.close_rounded,
              size: 17,
              color: Colors.white60,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              ctrl.mediaControl('stop');
            },
          ),
        ],
      ),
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
    LayoutModeState layout,
  ) {
    final onRight = layout.sidebarOnRight;
    final spaceColor = Color(layout.activeSpaceColorValue);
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

  // --- Zen Glance Floating Modal Preview ---

  Widget _buildZenGlanceModal(
    BuildContext context,
    BrowserController ctrl,
    GlanceOverlayState glance,
    Color bg,
    double topInset,
    double bottomInset,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final spaceColor = Color(ctrl.activeSpace.colorValue);

    return GestureDetector(
      onTap: ctrl.closeGlance,
      child: Container(
        color: Colors.black.withValues(alpha: 0.58),
        padding: EdgeInsets.fromLTRB(
          14,
          topInset + 16,
          14,
          bottomInset + 24,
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
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            clipBehavior: Clip.hardEdge,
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
                          glance.title.isNotEmpty
                              ? glance.title
                              : ctrl.hostOf(glance.url),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (glance.isLoading)
                        const RepaintBoundary(
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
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
                onChanged: (v) {
                  _findDebounce?.cancel();
                  _findDebounce = Timer(const Duration(milliseconds: 150), () {
                    if (mounted) ctrl.findInPage(v);
                  });
                },
                onSubmitted: (v) {
                  _findDebounce?.cancel();
                  ctrl.findInPage(v);
                },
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
                _findDebounce?.cancel();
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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ShieldBoostSheet(controller: ctrl),
    );
  }

  void _showMenuSheet(BuildContext context) {
    final ctrl = widget.controller;
    final tab = ctrl.activeTab;
    final bookmarked = ctrl.isBookmarked(tab.url);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _QuickActionTile(
                      icon: Icons.arrow_back_rounded,
                      label: 'Back',
                      enabled: tab.canGoBack,
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.goBack();
                      },
                    ),
                  ),
                  Expanded(
                    child: _QuickActionTile(
                      icon: Icons.arrow_forward_rounded,
                      label: 'Forward',
                      enabled: tab.canGoForward,
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.goForward();
                      },
                    ),
                  ),
                  Expanded(
                    child: _QuickActionTile(
                      icon: tab.isLoading
                          ? Icons.close_rounded
                          : Icons.refresh_rounded,
                      label: tab.isLoading ? 'Stop' : 'Reload',
                      enabled: !tab.isHomePage,
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.reloadOrStop();
                      },
                    ),
                  ),
                  Expanded(
                    child: _QuickActionTile(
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
                  ),
                  Expanded(
                    child: _QuickActionTile(
                      icon: Icons.home_outlined,
                      label: 'Start',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.navigateCurrentTab('aether://home');
                      },
                    ),
                  ),
                ],
              ),
              if (!tab.isHomePage) ...[
                const SizedBox(height: 12),
                ValueListenableBuilder<ActiveTabChromeState>(
                  valueListenable: ctrl.activeTabChromeNotifier,
                  builder: (context, chrome, _) {
                    final zoom = chrome.zoomLevel;
                    final scheme = Theme.of(context).colorScheme;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest
                            .withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.text_fields_rounded,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Page Zoom',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Zoom Out',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                                width: 34, height: 32),
                            icon: const Icon(Icons.remove_rounded, size: 17),
                            onPressed: zoom > 70
                                ? () => ctrl.adjustCurrentSiteZoom(-10)
                                : null,
                          ),
                          GestureDetector(
                            onTap: zoom != 100
                                ? ctrl.resetCurrentSiteZoom
                                : null,
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                '$zoom%',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: zoom == 100
                                      ? scheme.onSurface
                                      : scheme.primary,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Zoom In',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                                width: 34, height: 32),
                            icon: const Icon(Icons.add_rounded, size: 17),
                            onPressed: zoom < 170
                                ? () => ctrl.adjustCurrentSiteZoom(10)
                                : null,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              const Divider(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!tab.isHomePage) ...[
                    _MenuChip(
                      icon: Icons.share_rounded,
                      label: 'Share Clean',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.shareCurrentPage();
                      },
                    ),
                    _MenuChip(
                      icon: Icons.picture_as_pdf_outlined,
                      label: 'Save PDF',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.saveCurrentPageAsPdf();
                      },
                    ),
                    _MenuChip(
                      icon: Icons.print_outlined,
                      label: 'Print',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.printCurrentPage();
                      },
                    ),
                    _MenuChip(
                      icon: Icons.sync_rounded,
                      label: 'Hard Reload',
                      onTap: () {
                        Navigator.pop(ctx);
                        ctrl.emptyCacheAndReload();
                      },
                    ),
                    _MenuChip(
                      icon: Icons.link_rounded,
                      label: 'Clean URL',
                      onTap: () {
                        final cleaned = ctrl.cleanUrl(tab.url);
                        Clipboard.setData(ClipboardData(text: cleaned));
                        Navigator.pop(ctx);
                        ctrl.showBanner('Copied clean URL (trackers stripped)');
                      },
                    ),
                  ],
                  _MenuChip(
                    icon: Icons.visibility_outlined,
                    label: 'Quick Glance',
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.openGlance(
                        ctrl.settings.activeSearchEngine.homeUrl,
                        title: 'Quick Lookup',
                      );
                    },
                  ),
                  _MenuChip(
                    icon: Icons.cleaning_services_rounded,
                    label: 'Empty Cache',
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.clearCacheOnly();
                    },
                  ),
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
    );
  }

  void _showSplitTabPicker(BuildContext context) {
    final ctrl = widget.controller;
    final activeIsPrivate = ctrl.activeSpace.isPrivate;
    final candidates = ctrl.allTabs.where((t) {
      if (t.id == ctrl.activeTabId || t.isHomePage) return false;
      if (t.isPrivate != activeIsPrivate) return false;
      final sp = ctrl.spaces.firstWhere(
        (s) => s.id == t.spaceId,
        orElse: () => ctrl.activeSpace,
      );
      if (ctrl.isSpaceCurrentlyLocked(sp)) return false;
      return true;
    }).toList();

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
    bool responded = false;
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
              responded = true;
              Navigator.pop(ctx);
              ctrl.respondExtensionInstall(false);
            },
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              responded = true;
              Navigator.pop(ctx);
              ctrl.respondExtensionInstall(true);
            },
            child: const Text('Install'),
          ),
        ],
      ),
    ).whenComplete(() {
      if (!responded) {
        ctrl.respondExtensionInstall(false);
      }
      ctrl.setEngineOverlayHidden(false);
    });
  }

  void _showJsPromptDialog(PendingJsPrompt prompt) {
    final ctrl = widget.controller;
    final inputCtrl = TextEditingController(text: prompt.defaultValue);
    bool responded = false;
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
                    responded = true;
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
                  responded = true;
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
                  responded = true;
                  Navigator.pop(ctx);
                  ctrl.respondJsPrompt(confirmed: false);
                },
                child: const Text('Cancel'),
              ),
            FilledButton(
              onPressed: () {
                responded = true;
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
      if (!responded) {
        ctrl.respondJsPrompt(confirmed: false);
      }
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

class _CompactRevealPill extends StatelessWidget {
  const _CompactRevealPill({
    required this.controller,
    required this.isDark,
    required this.isCompactMode,
    required this.onOpenOmnibox,
  });

  final BrowserController controller;
  final bool isDark;
  final bool isCompactMode;
  final VoidCallback onOpenOmnibox;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ActiveTabChromeState>(
      valueListenable: controller.activeTabChromeNotifier,
      builder: (_, chrome, _) {
        final spaceColor = Color(chrome.spaceColorValue);
        return GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            if (isCompactMode) {
              onOpenOmnibox();
            } else {
              controller.setBottomBarHidden(false, syncEngine: true);
            }
          },
          onLongPress: () {
            HapticFeedback.mediumImpact();
            controller.toggleCompactMode();
          },
          child: GlassSurface(
            borderRadius: BorderRadius.circular(22),
            tintColor:
                isDark ? const Color(0xF5151924) : const Color(0xF7111827),
            borderColor: isDark
                ? Colors.white.withValues(alpha: 0.24)
                : Colors.white.withValues(alpha: 0.18),
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!chrome.isHomePage)
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: SiteFavicon(
                      url: chrome.url,
                      faviconUrl: chrome.faviconUrl,
                      fallbackText: chrome.monogram,
                      accentColor: spaceColor,
                      size: 16,
                      borderRadius: 5,
                      isPrivate: chrome.isPrivate,
                    ),
                  )
                else
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(right: 7),
                    decoration: BoxDecoration(
                      color: spaceColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: Text(
                    chrome.host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: 15,
                  color: Colors.white70,
                ),
              ],
            ),
          ),
        );
      },
    );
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
