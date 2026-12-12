import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';
import '../widgets/glass_surface.dart';
import '../widgets/site_favicon.dart';

/// Zen Floating Frosted Glass URL, Search Engine Switcher & Slash Command Bar.
/// - Computes suggestions only when input or search engine changes (never in `build()`).
/// - Isolates the Search Engine strip so typing never rebuilds its 7 `SiteFavicon`s.
/// - Uses bounded-height `ListView.builder(itemExtent: 56)` (no `shrinkWrap: true`).
/// - Handles IME keyboard insets internally via `MediaQuery.viewInsetsOf(context)`
///   so opening Omnibox never resizes the underlying `GeckoViewport`.
class OmniboxOverlay extends StatefulWidget {
  const OmniboxOverlay({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onCommand,
    this.targetTabId,
  });

  final BrowserController controller;
  final VoidCallback onClose;
  final ValueChanged<String> onCommand;
  final String? targetTabId;

  @override
  State<OmniboxOverlay> createState() => _OmniboxOverlayState();
}

class _OmniboxOverlayState extends State<OmniboxOverlay> {
  late final TextEditingController _textCtrl;
  final FocusNode _focusNode = FocusNode();
  late final ValueNotifier<List<OmniboxSuggestion>> _suggestionsNotifier;
  late final ValueNotifier<String> _engineIdNotifier;

  @override
  void initState() {
    super.initState();
    final tab = widget.targetTabId != null
        ? (widget.controller.allTabs.cast<BrowserTab?>().firstWhere(
              (t) => t?.id == widget.targetTabId,
              orElse: () => widget.controller.activeTab,
            ) ??
            widget.controller.activeTab)
        : widget.controller.activeTab;
    final initialText = tab.isHomePage ? '' : tab.url;
    _textCtrl = TextEditingController(text: initialText);
    _engineIdNotifier = ValueNotifier<String>(
      widget.controller.settings.searchEngineId,
    );
    _suggestionsNotifier = ValueNotifier<List<OmniboxSuggestion>>(
      widget.controller.getSuggestions(initialText),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      if (_textCtrl.text.isNotEmpty) {
        _textCtrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _textCtrl.text.length,
        );
      }
    });
  }

  @override
  void dispose() {
    _suggestionsNotifier.dispose();
    _engineIdNotifier.dispose();
    _textCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _refreshSuggestions([String? input]) {
    final query = input ?? _textCtrl.text;
    _suggestionsNotifier.value = widget.controller.getSuggestions(query);
  }

  void _submit(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return;
    if (trimmed.startsWith('/')) {
      final matches = widget.controller.getSuggestions(trimmed);
      if (matches.isNotEmpty && matches.first.commandId != null) {
        final match = matches.first;
        widget.onClose();
        if (match.commandId == 'glance' && match.url.isNotEmpty) {
          widget.controller.openGlance(match.url);
        } else {
          widget.onCommand(match.commandId!);
        }
        return;
      }
    }
    widget.onClose();
    if (widget.targetTabId != null) {
      widget.controller.navigateTab(widget.targetTabId!, trimmed);
    } else {
      widget.controller.navigateCurrentTab(trimmed);
    }
  }

  void _openInGlance(String input) {
    final trimmed = input.trim();
    widget.onClose();
    if (trimmed.isEmpty) {
      widget.controller.openGlance(
        widget.controller.settings.activeSearchEngine.homeUrl,
        title: 'Quick Lookup',
      );
    } else {
      widget.controller.openGlance(trimmed);
    }
  }

  void _insertToken(String token) {
    final text = _textCtrl.text;
    final sel = _textCtrl.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = text.replaceRange(start, end, token);
    _textCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    _refreshSuggestions(next);
  }

  void _handleSelectEngine(String engineId) {
    widget.controller.selectSearchEngine(engineId);
    _engineIdNotifier.value = engineId;
    _refreshSuggestions();
  }

  void _handleGlanceTap() => _openInGlance(_textCtrl.text);

  void _handleSlashTap() {
    _textCtrl.value = const TextEditingValue(
      text: '/',
      selection: TextSelection.collapsed(offset: 1),
    );
    _refreshSuggestions('/');
  }

  Future<void> _handlePasteAndGo() async {
    final data = await Clipboard.getData('text/plain');
    if (!mounted) return;
    final txt = data?.text?.trim() ?? '';
    if (txt.isNotEmpty) _submit(txt);
  }

  void _handleInsertDotCom() => _insertToken('.com');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final space = widget.controller.activeSpace;
    final spaceColor = Color(space.colorValue);
    final accentText = isDark
        ? spaceColor
        : Color.lerp(spaceColor, const Color(0xFF101828), 0.25)!;

    return GestureDetector(
      onTap: widget.onClose,
      child: Material(
        color: Colors.black.withValues(alpha: isDark ? 0.56 : 0.34),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 12, 14, bottomInset + 10),
            child: Column(
              children: [
                Flexible(
                  child: GestureDetector(
                    onTap: () {},
                    child: GlassSurface(
                      borderRadius: BorderRadius.circular(26),
                      borderColor: spaceColor.withValues(alpha: 0.42),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
                            child: Row(
                              children: [
                                ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: _textCtrl,
                                  builder: (_, value, _) => Icon(
                                    value.text.startsWith('/')
                                        ? Icons.terminal_rounded
                                        : Icons.search_rounded,
                                    color: accentText,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: ValueListenableBuilder<String>(
                                    valueListenable: _engineIdNotifier,
                                    builder: (_, _, _) {
                                      final engineName = widget.controller
                                          .settings.activeSearchEngine.name;
                                      return TextField(
                                        controller: _textCtrl,
                                        focusNode: _focusNode,
                                        keyboardType: TextInputType.url,
                                        textInputAction: TextInputAction.go,
                                        autocorrect: false,
                                        onChanged: _refreshSuggestions,
                                        onSubmitted: _submit,
                                        decoration: InputDecoration(
                                          filled: false,
                                          border: InputBorder.none,
                                          hintText:
                                              'Search $engineName, enter URL, or /cmd...',
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: _textCtrl,
                                  builder: (_, value, _) {
                                    final text = value.text;
                                    final trimmed = text.trim();
                                    return Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (text.isNotEmpty)
                                          IconButton(
                                            visualDensity:
                                                VisualDensity.compact,
                                            icon: const Icon(
                                                Icons.clear_rounded,
                                                size: 18),
                                            onPressed: () {
                                              _textCtrl.clear();
                                              _refreshSuggestions('');
                                            },
                                          ),
                                        if (trimmed.isNotEmpty &&
                                            !trimmed.startsWith('/'))
                                          IconButton(
                                            tooltip: 'Quick Lookup in Glance',
                                            visualDensity:
                                                VisualDensity.compact,
                                            icon: Icon(
                                              Icons.visibility_outlined,
                                              size: 19,
                                              color: accentText,
                                            ),
                                            onPressed: _handleGlanceTap,
                                          ),
                                      ],
                                    );
                                  },
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(Icons.arrow_forward_rounded,
                                      color: accentText),
                                  onPressed: () => _submit(_textCtrl.text),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          // Isolated 1-Tap Search Engine Switcher Strip (never rebuilt while typing)
                          ValueListenableBuilder<String>(
                            valueListenable: _engineIdNotifier,
                            builder: (_, engineId, _) => _SearchEngineStrip(
                              activeEngineId: engineId,
                              spaceColor: spaceColor,
                              accentText: accentText,
                              onSelectEngine: _handleSelectEngine,
                              onGlance: _handleGlanceTap,
                              onSlashCmd: _handleSlashTap,
                              onPasteAndGo: _handlePasteAndGo,
                              onInsertDotCom: _handleInsertDotCom,
                            ),
                          ),
                          // Isolated Suggestions List (bounded height + fixed itemExtent, no shrinkWrap)
                          ValueListenableBuilder<List<OmniboxSuggestion>>(
                            valueListenable: _suggestionsNotifier,
                            builder: (_, suggestions, _) {
                              if (suggestions.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              const rowExtent = 56.0;
                              final desiredHeight =
                                  suggestions.length * rowExtent + 12.0;
                              return Flexible(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Divider(height: 1),
                                    Flexible(
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxHeight: desiredHeight,
                                        ),
                                        child: ListView.builder(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 6,
                                          ),
                                          itemExtent: rowExtent,
                                          itemCount: suggestions.length,
                                          itemBuilder: (context, index) {
                                            final s = suggestions[index];
                                            return ListTile(
                                              dense: true,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              leading: Icon(
                                                _iconForType(s.type),
                                                size: 18,
                                                color: _colorForType(
                                                    s.type, accentText),
                                              ),
                                              title: Text(
                                                s.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              subtitle: Text(
                                                s.subtitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ),
                                              onTap: () {
                                                widget.onClose();
                                                if (s.commandId != null) {
                                                  if (s.commandId == 'glance' &&
                                                      s.url.isNotEmpty) {
                                                    widget.controller
                                                        .openGlance(s.url);
                                                  } else {
                                                    widget.onCommand(
                                                        s.commandId!);
                                                  }
                                                } else if (s.tabId != null) {
                                                  widget.controller
                                                      .activateTab(s.tabId!);
                                                } else {
                                                  widget.controller
                                                      .navigateCurrentTab(
                                                          s.url);
                                                }
                                              },
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static IconData _iconForType(String type) {
    switch (type) {
      case 'command':
        return Icons.terminal_rounded;
      case 'tab':
        return Icons.tab_rounded;
      case 'bookmark':
        return Icons.star_outline_rounded;
      case 'history':
        return Icons.history_rounded;
      case 'url':
        return Icons.public_rounded;
      default:
        return Icons.search_rounded;
    }
  }

  static Color _colorForType(String type, Color spaceColor) {
    switch (type) {
      case 'command':
        return const Color(0xFFC084FC);
      case 'tab':
        return const Color(0xFF34D399);
      case 'bookmark':
        return const Color(0xFFFBBF24);
      default:
        return spaceColor;
    }
  }
}

class _SearchEngineStrip extends StatelessWidget {
  const _SearchEngineStrip({
    required this.activeEngineId,
    required this.spaceColor,
    required this.accentText,
    required this.onSelectEngine,
    required this.onGlance,
    required this.onSlashCmd,
    required this.onPasteAndGo,
    required this.onInsertDotCom,
  });

  final String activeEngineId;
  final Color spaceColor;
  final Color accentText;
  final ValueChanged<String> onSelectEngine;
  final VoidCallback onGlance;
  final VoidCallback onSlashCmd;
  final VoidCallback onPasteAndGo;
  final VoidCallback onInsertDotCom;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: [
          ...SearchEngine.builtIn.map((e) {
            final active = e.id == activeEngineId;
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Center(
                child: InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => onSelectEngine(e.id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: active
                          ? spaceColor.withValues(alpha: 0.22)
                          : scheme.surfaceContainerHighest
                              .withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(11),
                      border: active
                          ? Border.all(color: accentText, width: 1)
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SiteFavicon(
                          url: e.homeUrl,
                          fallbackText: e.badge,
                          accentColor: accentText,
                          size: 16,
                          borderRadius: 4,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          e.name.split(' ').first,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w500,
                            color: active ? accentText : scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
          _HelperPill(label: 'Glance', onTap: onGlance),
          _HelperPill(label: '/cmd', onTap: onSlashCmd),
          _HelperPill(label: 'Paste & Go', onTap: onPasteAndGo),
          _HelperPill(label: '.com', onTap: onInsertDotCom),
        ],
      ),
    );
  }
}

class _HelperPill extends StatelessWidget {
  const _HelperPill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              label,
              style:
                  const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }
}
