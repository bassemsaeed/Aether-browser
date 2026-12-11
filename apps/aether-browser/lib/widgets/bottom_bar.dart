import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../state/browser_controller.dart';

/// Zen-clean floating capsule bottom navigation bar.
/// - Swipe left/right on the capsule: switch tabs seamlessly
/// - Swipe up on the capsule: open Zen Vertical Sidebar
/// - Tap shield pill: Aether Shield (uBlock-class blocker) & Zen Boosts
/// - Tap URL pill: Zen Floating Command & URL Bar
/// - Tap tab count: Zen Sidebar | Long-press: New Tab
class AetherBottomBar extends StatefulWidget {
  const AetherBottomBar({
    super.key,
    required this.controller,
    required this.onOpenOmnibox,
    required this.onOpenSidebar,
    required this.onOpenShieldSheet,
    required this.onOpenMenuSheet,
  });

  final BrowserController controller;
  final VoidCallback onOpenOmnibox;
  final VoidCallback onOpenSidebar;
  final VoidCallback onOpenShieldSheet;
  final VoidCallback onOpenMenuSheet;

  @override
  State<AetherBottomBar> createState() => _AetherBottomBarState();
}

class _AetherBottomBarState extends State<AetherBottomBar> {
  double _dragDx = 0;
  double _dragDy = 0;

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final tab = ctrl.activeTab;
    final space = ctrl.activeSpace;
    final scheme = Theme.of(context).colorScheme;
    final spaceColor = Color(space.colorValue);
    final tabCount = ctrl.activeSpaceTabs.length;
    final shieldOn =
        ctrl.settings.adBlockEnabled && !ctrl.isSiteAllowlisted(tab.url);

    return GestureDetector(
      onPanStart: (_) {
        _dragDx = 0;
        _dragDy = 0;
      },
      onPanUpdate: (d) {
        _dragDx += d.delta.dx;
        _dragDy += d.delta.dy;
      },
      onPanEnd: (_) {
        if (_dragDy < -32 && _dragDy.abs() > _dragDx.abs()) {
          HapticFeedback.lightImpact();
          widget.onOpenSidebar();
          return;
        }
        if (_dragDx.abs() > 42 && _dragDx.abs() > _dragDy.abs()) {
          HapticFeedback.selectionClick();
          ctrl.switchAdjacentTab(_dragDx < 0 ? 1 : -1);
        }
      },
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Floating Zen Pill Container
              Container(
                height: 52,
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(
                    color: space.isPrivate
                        ? spaceColor.withValues(alpha: 0.5)
                        : scheme.outlineVariant.withValues(alpha: 0.55),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    // Subtle hairline loading progress on top of pill
                    SizedBox(
                      height: 2,
                      child: tab.isLoading
                          ? LinearProgressIndicator(
                              value: tab.progress > 5
                                  ? tab.progress / 100.0
                                  : null,
                              backgroundColor: Colors.transparent,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(spaceColor),
                            )
                          : const SizedBox.shrink(),
                    ),
                    Expanded(
                      child: Row(
                        children: [
                          const SizedBox(width: 4),
                          // Zen Sidebar Drawer Button
                          IconButton(
                            tooltip: 'Zen Sidebar',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.view_sidebar_outlined,
                              size: 20,
                              color: spaceColor,
                            ),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              widget.onOpenSidebar();
                            },
                          ),

                          // Shield / Blocked count pill
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: widget.onOpenShieldSheet,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    shieldOn
                                        ? Icons.shield_rounded
                                        : Icons.shield_outlined,
                                    size: 16,
                                    color: shieldOn
                                        ? const Color(0xFF34D399)
                                        : scheme.onSurfaceVariant,
                                  ),
                                  if (tab.trackersBlocked > 0) ...[
                                    const SizedBox(width: 3),
                                    Text(
                                      '${tab.trackersBlocked}',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF34D399),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),

                          // Clean Centered Domain / Omnibox Trigger
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.onOpenOmnibox,
                              child: Container(
                                height: 34,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest
                                      .withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(17),
                                ),
                                child: Row(
                                  children: [
                                    if (!tab.isHomePage)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(right: 6),
                                        child: Icon(
                                          tab.isSecure
                                              ? Icons.lock_outline_rounded
                                              : Icons.public_rounded,
                                          size: 13.5,
                                          color: tab.isSecure
                                              ? const Color(0xFF34D399)
                                              : scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    Expanded(
                                      child: Text(
                                        tab.isHomePage
                                            ? 'Search or /command'
                                            : tab.displayHost,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: tab.isHomePage
                                              ? FontWeight.w400
                                              : FontWeight.w600,
                                          color: tab.isHomePage
                                              ? scheme.onSurfaceVariant
                                              : scheme.onSurface,
                                        ),
                                      ),
                                    ),
                                    if (!tab.isHomePage)
                                      GestureDetector(
                                        onTap: ctrl.reloadOrStop,
                                        child: Icon(
                                          tab.isLoading
                                              ? Icons.close_rounded
                                              : Icons.refresh_rounded,
                                          size: 16,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(width: 4),
                          // Tab Counter Pill (Tap: Zen Sidebar, Long-press: New Tab)
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              widget.onOpenSidebar();
                            },
                            onLongPress: () {
                              HapticFeedback.mediumImpact();
                              ctrl.createTab(activate: true);
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              child: Container(
                                width: 24,
                                height: 24,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: space.isPrivate
                                        ? spaceColor
                                        : scheme.onSurface
                                            .withValues(alpha: 0.7),
                                    width: 1.6,
                                  ),
                                ),
                                child: Text(
                                  tabCount > 99 ? '∞' : '$tabCount',
                                  style: TextStyle(
                                    fontSize: tabCount > 9 ? 10 : 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: space.isPrivate
                                        ? spaceColor
                                        : scheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Compact Overflow Menu
                          IconButton(
                            tooltip: 'Actions',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.more_horiz_rounded, size: 20),
                            onPressed: widget.onOpenMenuSheet,
                          ),
                          const SizedBox(width: 2),
                        ],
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
  }
}
