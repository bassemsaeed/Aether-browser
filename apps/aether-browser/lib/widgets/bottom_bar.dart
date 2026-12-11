import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../state/browser_controller.dart';
import 'glass_surface.dart';
import 'site_favicon.dart';

/// Refined Apple/Zen Frosted Glass floating bottom capsule bar.
/// - Subscribes narrowly to `activeTabChromeNotifier`, `progressNotifier`,
///   `blockedCountNotifier`, and `activeSpaceTabCountNotifier` (zero O(N log N)
///   tab sorting and zero monolithic root `BrowserShell` rebuilds).
/// - Wraps the 2 px `LinearProgressIndicator` in its own `RepaintBoundary` so
///   page-load progress ticks never re-rasterize the `GlassSurface` shadow.
/// - Automatically morphs into a smoked-glass YouTube Native Pro Bar ONLY on YouTube.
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

  String _formatSpeed(double speed) =>
      speed == speed.roundToDouble() ? '${speed.toInt()}x' : '${speed}x';

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return RepaintBoundary(
      child: ValueListenableBuilder<ActiveTabChromeState>(
        valueListenable: ctrl.activeTabChromeNotifier,
        builder: (context, chrome, _) {
          final spaceColor = Color(chrome.spaceColorValue);
          final shieldOn = chrome.adBlockEnabled && !chrome.isSiteAllowlisted;
          final isYtPro = chrome.isYouTube && chrome.youtubeAppMode;

          final glassBorder = isYtPro
              ? const Color(0xFFFF453A).withValues(alpha: 0.55)
              : chrome.spaceIsPrivate
                  ? spaceColor.withValues(alpha: 0.58)
                  : isDark
                      ? Colors.white.withValues(alpha: 0.18)
                      : const Color(0xFF0F172A).withValues(alpha: 0.14);

          final glassTint = isYtPro ? const Color(0xF2141117) : null;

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
              if (_dragDy < -28 && _dragDy.abs() > _dragDx.abs()) {
                HapticFeedback.lightImpact();
                widget.onOpenSidebar();
                return;
              }
              if (_dragDx.abs() > 38 && _dragDx.abs() > _dragDy.abs()) {
                HapticFeedback.selectionClick();
                ctrl.switchAdjacentTab(_dragDx < 0 ? 1 : -1);
              }
            },
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: GlassSurface(
                  height: 58,
                  borderRadius: BorderRadius.circular(29),
                  tintColor: glassTint,
                  borderColor: glassBorder,
                  child: Column(
                    children: [
                      // Isolated 2px luminous progress sliver in its own RepaintBoundary
                      RepaintBoundary(
                        child: ValueListenableBuilder<int>(
                          valueListenable: ctrl.progressNotifier,
                          builder: (_, progress, _) {
                            if (!chrome.isLoading ||
                                progress >= 100 ||
                                progress <= 0) {
                              return const SizedBox(height: 2);
                            }
                            return SizedBox(
                              height: 2,
                              child: LinearProgressIndicator(
                                value: progress > 5 ? progress / 100.0 : null,
                                backgroundColor: Colors.transparent,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  isYtPro
                                      ? const Color(0xFFFF453A)
                                      : spaceColor,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      Expanded(
                        child: isYtPro
                            ? _buildYouTubeProRow(ctrl, chrome)
                            : _buildStandardGlassRow(
                                ctrl,
                                chrome,
                                scheme,
                                isDark,
                                spaceColor,
                                shieldOn,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Smoked-Glass YouTube Native Pro Bar (shown ONLY on YouTube).
  Widget _buildYouTubeProRow(
    BrowserController ctrl,
    ActiveTabChromeState chrome,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          _GlassIconBtn(
            tooltip: 'Zen Sidebar',
            icon: Icons.view_sidebar_outlined,
            color: const Color(0xFFFF5E57),
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onOpenSidebar();
            },
          ),
          _GlassIconBtn(
            tooltip: 'Back',
            icon: Icons.arrow_back_ios_new_rounded,
            size: 16,
            color: chrome.canGoBack ? Colors.white : Colors.white24,
            onTap: chrome.canGoBack ? ctrl.goBack : null,
          ),
          const SizedBox(width: 4),
          // Luminous Floating PiP Popout Capsule
          Expanded(
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    ctrl.enterPipMode();
                  },
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xFFFF453A).withValues(alpha: 0.34),
                          const Color(0xFFFF2D55).withValues(alpha: 0.24),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFFFF5E57).withValues(alpha: 0.62),
                        width: 0.9,
                      ),
                    ),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.picture_in_picture_alt_rounded,
                            size: 15.5,
                            color: Color(0xFFFF7A72),
                          ),
                          SizedBox(width: 5),
                          Text(
                            'PiP',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          // Crisp Speed Cycle Pill
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                HapticFeedback.selectionClick();
                ctrl.cycleYoutubeSpeed();
              },
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: chrome.youtubeSpeed != 1.0
                      ? const Color(0xFFFF453A).withValues(alpha: 0.26)
                      : Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: chrome.youtubeSpeed != 1.0
                        ? const Color(0xFFFF5E57).withValues(alpha: 0.55)
                        : Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: Text(
                  _formatSpeed(chrome.youtubeSpeed),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          _GlassIconBtn(
            tooltip: 'Loop Video',
            icon: Icons.repeat_one_rounded,
            color:
                chrome.youtubeLoop ? const Color(0xFFFF5E57) : Colors.white70,
            onTap: () {
              HapticFeedback.selectionClick();
              ctrl.toggleYoutubeLoop();
            },
          ),
          _GlassIconBtn(
            tooltip: 'Search / URL',
            icon: Icons.search_rounded,
            color: Colors.white70,
            onTap: widget.onOpenOmnibox,
          ),
          _GlassIconBtn(
            tooltip: 'More',
            icon: Icons.more_horiz_rounded,
            color: Colors.white70,
            onTap: widget.onOpenMenuSheet,
          ),
        ],
      ),
    );
  }

  /// Refined Apple/Zen Frosted Glass Address & Navigation Capsule.
  Widget _buildStandardGlassRow(
    BrowserController ctrl,
    ActiveTabChromeState chrome,
    ColorScheme scheme,
    bool isDark,
    Color spaceColor,
    bool shieldOn,
  ) {
    final innerPillColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFF0F172A).withValues(alpha: 0.065);
    final innerPillBorder = isDark
        ? Colors.white.withValues(alpha: 0.15)
        : const Color(0xFF0F172A).withValues(alpha: 0.11);

    final displayTitle =
        chrome.title.trim().isNotEmpty ? chrome.title.trim() : chrome.host;
    final showSubtitle = !chrome.isHomePage &&
        displayTitle.isNotEmpty &&
        displayTitle.toLowerCase() != chrome.host.toLowerCase();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          // Zen Sidebar Trigger
          _GlassIconBtn(
            tooltip: 'Zen Sidebar',
            icon: Icons.view_sidebar_outlined,
            color: isDark
                ? spaceColor
                : Color.lerp(spaceColor, const Color(0xFF101828), 0.25)!,
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onOpenSidebar();
            },
          ),

          // Built-in uBlock Shield Pill
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: widget.onOpenShieldSheet,
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      shieldOn ? Icons.shield_rounded : Icons.shield_outlined,
                      size: 16.5,
                      color: shieldOn
                          ? const Color(0xFF10B981)
                          : scheme.onSurfaceVariant,
                    ),
                    ValueListenableBuilder<int>(
                      valueListenable: ctrl.blockedCountNotifier,
                      builder: (_, count, _) {
                        if (count <= 0) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(left: 3),
                          child: Text(
                            '$count',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),

          // Center Luminous Glass Website / Search Capsule
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(21),
                onTap: widget.onOpenOmnibox,
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.fromLTRB(8, 0, 6, 0),
                  decoration: BoxDecoration(
                    color: innerPillColor,
                    borderRadius: BorderRadius.circular(21),
                    border: Border.all(color: innerPillBorder, width: 0.8),
                  ),
                  child: Row(
                    children: [
                      if (!chrome.isHomePage) ...[
                        SiteFavicon(
                          url: chrome.url,
                          faviconUrl: chrome.faviconUrl,
                          fallbackText: chrome.monogram,
                          accentColor: spaceColor,
                          size: 24,
                          borderRadius: 7,
                          isPrivate: chrome.isPrivate,
                        ),
                        const SizedBox(width: 8),
                      ] else ...[
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: spaceColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Icon(
                            Icons.search_rounded,
                            size: 14.5,
                            color: isDark ? spaceColor : scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: chrome.isHomePage
                            ? Text(
                                'Search ${chrome.searchEngineName} or /cmd',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurfaceVariant,
                                ),
                              )
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      if (chrome.isSecure)
                                        const Padding(
                                          padding: EdgeInsets.only(right: 4),
                                          child: Icon(
                                            Icons.lock_rounded,
                                            size: 11,
                                            color: Color(0xFF10B981),
                                          ),
                                        ),
                                      Expanded(
                                        child: Text(
                                          chrome.host,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: showSubtitle ? 12.5 : 13.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.2,
                                            height: 1.15,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (showSubtitle)
                                    Text(
                                      displayTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        height: 1.15,
                                        color: scheme.onSurfaceVariant
                                            .withValues(alpha: 0.85),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                      if (!chrome.isHomePage)
                        Tooltip(
                          message: chrome.isLoading
                              ? 'Stop'
                              : 'Reload (hold for Empty Cache & Hard Reload)',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ctrl.reloadOrStop();
                            },
                            onLongPress: () {
                              HapticFeedback.mediumImpact();
                              ctrl.emptyCacheAndReload();
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: Icon(
                                chrome.isLoading
                                    ? Icons.close_rounded
                                    : Icons.refresh_rounded,
                                size: 17,
                                color: scheme.onSurface.withValues(alpha: 0.78),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(width: 4),

          // Sleek Squircle Tab Count Badge (O(1) via activeSpaceTabCountNotifier)
          GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onOpenSidebar();
            },
            onLongPress: () {
              HapticFeedback.mediumImpact();
              ctrl.createTab(activate: true);
            },
            child: SizedBox(
              width: 34,
              height: 36,
              child: Center(
                child: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: chrome.spaceIsPrivate
                        ? spaceColor.withValues(alpha: 0.16)
                        : innerPillColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: chrome.spaceIsPrivate
                          ? spaceColor
                          : scheme.onSurface.withValues(alpha: 0.65),
                      width: 1.5,
                    ),
                  ),
                  child: ValueListenableBuilder<int>(
                    valueListenable: ctrl.activeSpaceTabCountNotifier,
                    builder: (_, tabCount, _) => Text(
                      tabCount > 99 ? '∞' : '$tabCount',
                      style: TextStyle(
                        fontSize: tabCount > 9 ? 10 : 11.5,
                        fontWeight: FontWeight.w800,
                        color: chrome.spaceIsPrivate
                            ? spaceColor
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Overflow Actions Button
          _GlassIconBtn(
            tooltip: 'Actions',
            icon: Icons.more_horiz_rounded,
            color: scheme.onSurface,
            onTap: widget.onOpenMenuSheet,
          ),
        ],
      ),
    );
  }
}

class _GlassIconBtn extends StatelessWidget {
  const _GlassIconBtn({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
    this.size = 20,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 36,
            child: Icon(icon, size: size, color: color),
          ),
        ),
      ),
    );
  }
}
