import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../state/browser_controller.dart';

/// Zen Floating Translucent URL & Slash Command Bar.
class OmniboxOverlay extends StatefulWidget {
  const OmniboxOverlay({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onCommand,
  });

  final BrowserController controller;
  final VoidCallback onClose;
  final ValueChanged<String> onCommand;

  @override
  State<OmniboxOverlay> createState() => _OmniboxOverlayState();
}

class _OmniboxOverlayState extends State<OmniboxOverlay> {
  late final TextEditingController _textCtrl;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    final tab = widget.controller.activeTab;
    _textCtrl = TextEditingController(text: tab.isHomePage ? '' : tab.url);
    WidgetsBinding.instance.addPostFrameCallback((_) {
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
    _textCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return;
    if (trimmed.startsWith('/')) {
      final matches = widget.controller.getSuggestions(trimmed);
      if (matches.isNotEmpty && matches.first.commandId != null) {
        widget.onClose();
        widget.onCommand(matches.first.commandId!);
        return;
      }
    }
    widget.onClose();
    widget.controller.navigateCurrentTab(trimmed);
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
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final space = widget.controller.activeSpace;
    final spaceColor = Color(space.colorValue);
    final suggestions = widget.controller.getSuggestions(_textCtrl.text);

    return GestureDetector(
      onTap: widget.onClose,
      child: Material(
        color: Colors.black.withValues(alpha: 0.62),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
            child: Column(
              children: [
                // Floating Spotlight Card
                GestureDetector(
                  onTap: () {},
                  child: Container(
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: spaceColor.withValues(alpha: 0.45),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 30,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Input Row
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 10, 6),
                          child: Row(
                            children: [
                              Icon(
                                _textCtrl.text.startsWith('/')
                                    ? Icons.terminal_rounded
                                    : Icons.search_rounded,
                                color: spaceColor,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _textCtrl,
                                  focusNode: _focusNode,
                                  keyboardType: TextInputType.url,
                                  textInputAction: TextInputAction.go,
                                  autocorrect: false,
                                  onChanged: (_) => setState(() {}),
                                  onSubmitted: _submit,
                                  decoration: InputDecoration(
                                    filled: false,
                                    border: InputBorder.none,
                                    hintText:
                                        'Search, enter URL, or type / for Zen commands...',
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                              if (_textCtrl.text.isNotEmpty)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon:
                                      const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    _textCtrl.clear();
                                    setState(() {});
                                  },
                                ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(Icons.arrow_forward_rounded,
                                    color: spaceColor),
                                onPressed: () => _submit(_textCtrl.text),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        // Quick Helper Chips
                        SizedBox(
                          height: 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            children: [
                              _HelperPill(
                                label: '/commands',
                                onTap: () {
                                  _textCtrl.text = '/';
                                  _textCtrl.selection =
                                      const TextSelection.collapsed(offset: 1);
                                  setState(() {});
                                },
                              ),
                              _HelperPill(
                                label: 'Paste & Go',
                                onTap: () async {
                                  final data =
                                      await Clipboard.getData('text/plain');
                                  final txt = data?.text?.trim() ?? '';
                                  if (txt.isNotEmpty) _submit(txt);
                                },
                              ),
                              _HelperPill(
                                  label: '.com',
                                  onTap: () => _insertToken('.com')),
                              _HelperPill(
                                  label: '.org',
                                  onTap: () => _insertToken('.org')),
                              _HelperPill(
                                  label: '.dev',
                                  onTap: () => _insertToken('.dev')),
                              _HelperPill(
                                  label: '/', onTap: () => _insertToken('/')),
                            ],
                          ),
                        ),
                        if (suggestions.isNotEmpty) ...[
                          const Divider(height: 1),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight:
                                  MediaQuery.of(context).size.height * 0.44,
                            ),
                            child: ListView.builder(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              itemCount: suggestions.length,
                              itemBuilder: (context, index) {
                                final s = suggestions[index];
                                return ListTile(
                                  dense: true,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  leading: Icon(
                                    _iconForType(s.type),
                                    size: 18,
                                    color: _colorForType(s.type, spaceColor),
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
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  onTap: () {
                                    widget.onClose();
                                    if (s.commandId != null) {
                                      widget.onCommand(s.commandId!);
                                    } else if (s.tabId != null) {
                                      widget.controller.activateTab(s.tabId!);
                                    } else {
                                      widget.controller
                                          .navigateCurrentTab(s.url);
                                    }
                                  },
                                );
                              },
                            ),
                          ),
                        ],
                      ],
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

  IconData _iconForType(String type) {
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

  Color _colorForType(String type, Color spaceColor) {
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
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }
}
