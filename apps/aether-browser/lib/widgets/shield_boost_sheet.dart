import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';

/// uBlock Origin-inspired Aether Shield + Zen Boosts + Element Zapper sheet.
class ShieldBoostSheet extends StatefulWidget {
  const ShieldBoostSheet({
    super.key,
    required this.controller,
  });

  final BrowserController controller;

  @override
  State<ShieldBoostSheet> createState() => _ShieldBoostSheetState();
}

class _ShieldBoostSheetState extends State<ShieldBoostSheet> {
  int _segment = 0; // 0 = Shield (uBlock), 1 = Zen Boosts
  final TextEditingController _filterCtrl = TextEditingController();
  final TextEditingController _cssCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final host = widget.controller.hostOf(widget.controller.activeTab.url);
    _cssCtrl.text = widget.controller.boostForHost(host).customCss;
  }

  @override
  void dispose() {
    _filterCtrl.dispose();
    _cssCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final tab = ctrl.activeTab;
        final host = ctrl.hostOf(tab.url);
        final scheme = Theme.of(context).colorScheme;

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              12,
              18,
              MediaQuery.of(context).viewInsets.bottom + 18,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: scheme.outlineVariant,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(
                        value: 0,
                        icon: Icon(Icons.shield_outlined, size: 16),
                        label: Text('Aether Shield'),
                      ),
                      ButtonSegment(
                        value: 1,
                        icon: Icon(Icons.auto_fix_high_rounded, size: 16),
                        label: Text('Zen Boosts'),
                      ),
                    ],
                    selected: {_segment},
                    onSelectionChanged: (s) =>
                        setState(() => _segment = s.first),
                  ),
                  const SizedBox(height: 16),
                  if (_segment == 0)
                    _buildShieldTab(context, ctrl, tab, host)
                  else
                    _buildBoostsTab(context, ctrl, tab, host),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildShieldTab(
    BuildContext context,
    BrowserController ctrl,
    BrowserTab tab,
    String host,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final paused = ctrl.isSiteAllowlisted(tab.url);
    final shieldActive = ctrl.settings.adBlockEnabled && !paused;
    final zappedList = ctrl.zappedSelectors[host] ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // uBlock Origin-style Big Power Button + Stats
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () {
                  if (host.isNotEmpty) {
                    ctrl.toggleAdBlockerForSite(tab.url);
                  } else {
                    ctrl.updateSettings(
                      ctrl.settings.copyWith(
                        adBlockEnabled: !ctrl.settings.adBlockEnabled,
                      ),
                    );
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: shieldActive
                        ? const Color(0xFF34D399).withValues(alpha: 0.18)
                        : scheme.surface,
                    border: Border.all(
                      color: shieldActive
                          ? const Color(0xFF34D399)
                          : scheme.outlineVariant,
                      width: 2.5,
                    ),
                  ),
                  child: Icon(
                    Icons.power_settings_new_rounded,
                    size: 32,
                    color: shieldActive
                        ? const Color(0xFF34D399)
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      host.isEmpty ? 'Global Shield' : host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      shieldActive
                          ? 'Network + Cosmetic blocking active'
                          : paused
                              ? 'Paused on this site'
                              : 'Ad blocker disabled',
                      style: TextStyle(
                        fontSize: 12,
                        color: shieldActive
                            ? const Color(0xFF34D399)
                            : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${tab.trackersBlocked} on page · ${ctrl.totalTrackersBlocked} total blocked',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Quick Controls Row: Element Zapper, Cosmetic, Reader, Desktop
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!tab.isHomePage)
              ActionChip(
                avatar: const Icon(Icons.bolt_rounded, size: 16),
                label: const Text('Element Zapper'),
                onPressed: () {
                  Navigator.pop(context);
                  ctrl.toggleElementZapper();
                },
              ),
            if (zappedList.isNotEmpty)
              ActionChip(
                avatar: const Icon(Icons.restore_rounded, size: 16),
                label: Text('Restore ${zappedList.length} Zapped'),
                onPressed: () => ctrl.clearZappedForHost(host),
              ),
            FilterChip(
              selected: ctrl.settings.cosmeticAdBlock,
              label: const Text('Cosmetic Rules'),
              onSelected: (v) => ctrl.updateSettings(
                ctrl.settings.copyWith(cosmeticAdBlock: v),
              ),
            ),
            FilterChip(
              selected: ctrl.settings.httpsOnly,
              label: const Text('HTTPS-Only'),
              onSelected: (v) => ctrl.updateSettings(
                ctrl.settings.copyWith(httpsOnly: v),
              ),
            ),
          ],
        ),

        // Blocked Domains Log on Current Page
        if (tab.blockedDomains.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Blocked Requests (${tab.blockedDomains.length} hosts)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 100),
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: tab.blockedDomains
                    .map((d) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            d,
                            style: const TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ))
                    .toList(),
              ),
            ),
          ),
        ],

        // Custom uBlock-style Filter Rule Input
        const SizedBox(height: 14),
        Text(
          'Custom Filter Rules (uBlock syntax: ||domain.com^ or ##.selector)',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _filterCtrl,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                decoration: const InputDecoration(
                  hintText: '||ads.example.com^ or ##.banner',
                  isDense: true,
                ),
                onSubmitted: (v) {
                  ctrl.addCustomFilterRule(v);
                  _filterCtrl.clear();
                },
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () {
                ctrl.addCustomFilterRule(_filterCtrl.text);
                _filterCtrl.clear();
              },
              child: const Text('Add'),
            ),
          ],
        ),
        if (ctrl.customFilterRules.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: ctrl.customFilterRules
                .map((r) => InputChip(
                      label: Text(r,
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                      onDeleted: () => ctrl.removeCustomFilterRule(r),
                    ))
                .toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildBoostsTab(
    BuildContext context,
    BrowserController ctrl,
    BrowserTab tab,
    String host,
  ) {
    final boost = ctrl.boostForHost(host);
    final darkOn = ctrl.isForceDarkForUrl(tab.url);
    const allowedFonts = {
      'default',
      'system-ui, sans-serif',
      'Georgia, serif',
      'monospace',
    };
    final safeFont =
        allowedFonts.contains(boost.fontFamily) ? boost.fontFamily : 'default';

    if (tab.isHomePage) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Text(
          'Open any website to customize its appearance with Zen Boosts (font, brightness, contrast, Force Dark, and custom CSS).',
          textAlign: TextAlign.center,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilterChip(
              selected: darkOn,
              avatar: const Icon(Icons.dark_mode_outlined, size: 16),
              label: const Text('Force Dark'),
              onSelected: (_) => ctrl.toggleForceDarkForCurrentSite(),
            ),
            FilterChip(
              selected: tab.isReaderMode,
              avatar: const Icon(Icons.chrome_reader_mode_outlined, size: 16),
              label: const Text('Reader Mode'),
              onSelected: (_) {
                Navigator.pop(context);
                ctrl.toggleReaderMode();
              },
            ),
            FilterChip(
              selected: tab.isDesktopMode,
              avatar: const Icon(Icons.desktop_windows_outlined, size: 16),
              label: const Text('Desktop Site'),
              onSelected: (_) => ctrl.toggleDesktopMode(),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Enable Zen Boost on $host',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          value: boost.enabled,
          onChanged: (v) => ctrl.saveBoostForHost(
            host,
            boost.copyWith(enabled: v, customCss: _cssCtrl.text),
          ),
        ),
        Row(
          children: [
            const Text('Font', style: TextStyle(fontSize: 13)),
            const Spacer(),
            DropdownButton<String>(
              value: safeFont,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: 'default', child: Text('Site Default')),
                DropdownMenuItem(
                    value: 'system-ui, sans-serif', child: Text('Clean Sans')),
                DropdownMenuItem(
                    value: 'Georgia, serif', child: Text('Editorial Serif')),
                DropdownMenuItem(value: 'monospace', child: Text('Monospace')),
              ],
              onChanged: (v) {
                if (v != null) {
                  ctrl.saveBoostForHost(
                    host,
                    boost.copyWith(
                      enabled: true,
                      fontFamily: v,
                      customCss: _cssCtrl.text,
                    ),
                  );
                }
              },
            ),
          ],
        ),
        _SliderRow(
          label: 'Text Size',
          value: boost.fontScale.toDouble(),
          min: 80,
          max: 140,
          suffix: '%',
          onChangeEnd: (v) => ctrl.saveBoostForHost(
            host,
            boost.copyWith(
              enabled: true,
              fontScale: v.round(),
              customCss: _cssCtrl.text,
            ),
          ),
        ),
        _SliderRow(
          label: 'Brightness',
          value: boost.brightness.toDouble(),
          min: 60,
          max: 130,
          suffix: '%',
          onChangeEnd: (v) => ctrl.saveBoostForHost(
            host,
            boost.copyWith(
              enabled: true,
              brightness: v.round(),
              customCss: _cssCtrl.text,
            ),
          ),
        ),
        _SliderRow(
          label: 'Contrast',
          value: boost.contrast.toDouble(),
          min: 70,
          max: 140,
          suffix: '%',
          onChangeEnd: (v) => ctrl.saveBoostForHost(
            host,
            boost.copyWith(
              enabled: true,
              contrast: v.round(),
              customCss: _cssCtrl.text,
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _cssCtrl,
          maxLines: 3,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Custom CSS for this site',
            hintText: 'header { display: none !important; }',
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: TextButton(
                onPressed: () {
                  _cssCtrl.clear();
                  ctrl.saveBoostForHost(host, const SiteBoost(enabled: false));
                },
                child: const Text(
                  'Reset Boost',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FilledButton(
                onPressed: () => ctrl.saveBoostForHost(
                  host,
                  boost.copyWith(enabled: true, customCss: _cssCtrl.text),
                ),
                child: const Text(
                  'Apply Boost',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SliderRow extends StatefulWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.suffix,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String suffix;
  final ValueChanged<double> onChangeEnd;

  @override
  State<_SliderRow> createState() => _SliderRowState();
}

class _SliderRowState extends State<_SliderRow> {
  double? _draggingValue;

  @override
  Widget build(BuildContext context) {
    final current = (_draggingValue ?? widget.value).clamp(widget.min, widget.max);
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(widget.label, style: const TextStyle(fontSize: 12.5)),
        ),
        Expanded(
          child: Slider(
            value: current,
            min: widget.min,
            max: widget.max,
            onChanged: (v) => setState(() => _draggingValue = v),
            onChangeEnd: (v) {
              setState(() => _draggingValue = null);
              widget.onChangeEnd(v);
            },
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '${current.round()}${widget.suffix}',
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
