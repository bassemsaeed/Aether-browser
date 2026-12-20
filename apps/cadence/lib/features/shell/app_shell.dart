import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/url_parser.dart';
import '../../providers/core_providers.dart';
import '../../providers/download_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../download/media_inspect_sheet.dart';
import 'mini_player.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  StreamSubscription<String>? _shareSub;

  @override
  void initState() {
    super.initState();
    final shareService = ref.read(shareIntentServiceProvider);
    _shareSub = shareService.stream.listen(_handleIncomingShare);
    Future.microtask(() async {
      final initial = await shareService.consumeInitialSharedText();
      if (initial != null && mounted) {
        _handleIncomingShare(initial);
      }
    });
  }

  Future<void> _handleIncomingShare(String rawText) async {
    final parsed = UrlParser.classify(rawText);
    if (!parsed.isUrl || parsed.extractedUrl == null) return;
    widget.navigationShell.goBranch(2);
    final info = await ref.read(searchProvider.notifier).submitInput(parsed.extractedUrl!);
    if (info != null && mounted) {
      await showMediaInspectSheet(context, info);
    }
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasTrack = ref.watch(playerProvider.select((p) => p.hasTrack));
    final pendingDownloads = ref.watch(downloadProvider.select((d) => d.pendingBadgeCount));
    final currentIndex = widget.navigationShell.currentIndex;

    return Scaffold(
      body: Stack(
        children: [
          widget.navigationShell,
          // Docked/floating mini player seamlessly anchored above bottom nav
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              offset: hasTrack ? Offset.zero : const Offset(0, 1.3),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: hasTrack ? 1.0 : 0.0,
                child: const MiniPlayer(),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: t.canvas,
          border: Border(top: BorderSide(color: t.hairline)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: Row(
              children: [
                _NavItem(
                  icon: LucideIcons.house,
                  label: 'Home',
                  selected: currentIndex == 0,
                  onTap: () => _switchTab(0),
                ),
                _NavItem(
                  icon: LucideIcons.library,
                  label: 'Library',
                  selected: currentIndex == 1,
                  onTap: () => _switchTab(1),
                ),
                _NavItem(
                  icon: LucideIcons.search,
                  label: 'Search',
                  selected: currentIndex == 2,
                  badgeCount: pendingDownloads,
                  onTap: () => _switchTab(2),
                ),
                _NavItem(
                  icon: LucideIcons.slidersHorizontal,
                  label: 'Settings',
                  selected: currentIndex == 3,
                  onTap: () => _switchTab(3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _switchTab(int index) {
    ref.read(settingsProvider.notifier).hapticSelection();
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = selected ? t.accent : t.inkMuted;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                  decoration: BoxDecoration(
                    color: selected ? t.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Icon(icon, size: 20, color: color),
                ),
                if (badgeCount > 0)
                  Positioned(
                    right: 4,
                    top: -2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 16),
                      decoration: BoxDecoration(
                        color: t.accent,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        badgeCount > 9 ? '9+' : '$badgeCount',
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.2,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              style: context.text.labelSmall!.copyWith(
                fontSize: 10.5,
                color: color,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                letterSpacing: 0.1,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}
