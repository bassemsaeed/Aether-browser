import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';
import '../state/browser_controller.dart';

class ExtensionsScreen extends StatefulWidget {
  const ExtensionsScreen({
    super.key,
    required this.controller,
    required this.onOpenUrlInBrowser,
  });

  final BrowserController controller;
  final ValueChanged<String> onOpenUrlInBrowser;

  @override
  State<ExtensionsScreen> createState() => _ExtensionsScreenState();
}

class _ExtensionsScreenState extends State<ExtensionsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final Set<String> _installingIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    widget.controller.refreshExtensions();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Extensions & Scripts'),
            actions: [
              IconButton(
                tooltip: 'Install .xpi from URL',
                icon: const Icon(Icons.add_link_rounded),
                onPressed: () => _showInstallXpiUrlDialog(context),
              ),
              IconButton(
                tooltip: 'Browse Firefox Add-ons (AMO)',
                icon: const Icon(Icons.storefront_outlined),
                onPressed: () {
                  Navigator.pop(context);
                  widget.onOpenUrlInBrowser(
                    'https://addons.mozilla.org/android/',
                  );
                },
              ),
            ],
            bottom: TabBar(
              controller: _tabController,
              tabs: [
                Tab(text: 'Installed (${ctrl.extensions.length})'),
                const Tab(text: 'Store'),
                Tab(text: 'Scripts (${ctrl.userscripts.length})'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabController,
            children: [
              _buildInstalledTab(context, ctrl),
              _buildStoreTab(context, ctrl),
              _buildUserscriptsTab(context, ctrl),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInstalledTab(BuildContext context, BrowserController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final extensions = ctrl.extensions;
    if (extensions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.extension_outlined,
                size: 52,
                color: scheme.primary.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 14),
              const Text(
                'No WebExtensions Installed Yet',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Install real Firefox add-ons (.xpi) like uBlock Origin, Dark Reader, or SponsorBlock from the Store tab, or paste any .xpi URL.',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () => _tabController.animateTo(1),
                    icon: const Icon(Icons.explore_rounded, size: 18),
                    label: const Text('Explore Add-ons'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showInstallXpiUrlDialog(context),
                    icon: const Icon(Icons.add_link_rounded, size: 18),
                    label: const Text('Install .xpi URL'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: extensions.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final ext = extensions[index];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor:
                          scheme.primary.withValues(alpha: 0.16),
                      child: Icon(Icons.extension_rounded,
                          color: scheme.primary, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ext.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'v${ext.version}',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: ext.enabled,
                      onChanged: (v) => ctrl.setExtensionEnabled(ext.id, v),
                    ),
                  ],
                ),
                if (ext.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    ext.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      selected: ext.allowedInPrivate,
                      label: const Text('Private Spaces',
                          style: TextStyle(fontSize: 12)),
                      avatar: const Icon(Icons.shield_outlined, size: 15),
                      onSelected: (v) =>
                          ctrl.setExtensionPrivateAllowed(ext.id, v),
                    ),
                    if (ext.hasAction)
                      TextButton.icon(
                        onPressed: () {
                          ctrl.triggerExtensionAction(ext.id);
                          Navigator.pop(context);
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('Popup'),
                      )
                    else if (ext.optionsPageUrl.isNotEmpty)
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onOpenUrlInBrowser(ext.optionsPageUrl);
                        },
                        icon: const Icon(Icons.tune_rounded, size: 16),
                        label: const Text('Options'),
                      ),
                    IconButton(
                      tooltip: 'Uninstall',
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent, size: 20),
                      onPressed: () => ctrl.uninstallExtension(ext.id),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStoreTab(BuildContext context, BrowserController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final installedIds = ctrl.extensions.map((e) => e.id).toSet();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          color: scheme.primary.withValues(alpha: 0.12),
          child: ListTile(
            leading: Icon(Icons.bolt_rounded, color: scheme.primary),
            title: const Text(
              'Real Firefox WebExtensions',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            subtitle: const Text(
              'Direct .xpi installs from Mozilla Add-ons (AMO). You can also browse addons.mozilla.org and install any Android-compatible extension.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 12),
        ...RecommendedExtension.curated.map((ext) {
          final isInstalled = installedIds.contains(ext.id);
          final isInstalling = _installingIds.contains(ext.id);
          final color = Color(ext.colorValue);

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: color.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        ext.badge,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ext.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${ext.author} · ${ext.category}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            ext.description,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: isInstalled
                                ? OutlinedButton.icon(
                                    onPressed: () =>
                                        _tabController.animateTo(0),
                                    icon: const Icon(Icons.check_rounded,
                                        size: 16),
                                    label: const Text('Installed'),
                                  )
                                : FilledButton.icon(
                                    onPressed: isInstalling
                                        ? null
                                        : () async {
                                            setState(() =>
                                                _installingIds.add(ext.id));
                                            await ctrl.installExtensionFromUrl(
                                              ext.xpiUrl,
                                            );
                                            if (mounted) {
                                              setState(() => _installingIds
                                                  .remove(ext.id));
                                            }
                                          },
                                    icon: isInstalling
                                        ? const SizedBox(
                                            width: 15,
                                            height: 15,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.download_rounded,
                                            size: 16),
                                    label: Text(isInstalling
                                        ? 'Installing...'
                                        : 'Install'),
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
        }),
      ],
    );
  }

  Widget _buildUserscriptsTab(BuildContext context, BrowserController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final userscripts = ctrl.userscripts;
    return Scaffold(
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 88),
        itemCount: userscripts.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final rule = userscripts[index];
          return Card(
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              title: Text(
                rule.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (rule.description.isNotEmpty)
                    Text(
                      rule.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    children: [
                      _CodeTag(label: rule.matchPattern),
                      if (rule.css.trim().isNotEmpty)
                        const _CodeTag(label: 'CSS'),
                      if (rule.js.trim().isNotEmpty)
                        const _CodeTag(label: 'JS'),
                    ],
                  ),
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: rule.enabled,
                    onChanged: (_) => ctrl.toggleUserscript(rule.id),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 19),
                    onPressed: () =>
                        _showUserscriptEditor(context, existing: rule),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        onPressed: () => _showUserscriptEditor(context),
        icon: const Icon(Icons.code_rounded),
        label: const Text('New Script / CSS'),
      ),
    );
  }

  void _showInstallXpiUrlDialog(BuildContext context) {
    final urlCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Install Firefox Extension (.xpi)'),
        content: TextField(
          controller: urlCtrl,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Signed .xpi URL',
            hintText: 'https://addons.mozilla.org/.../latest.xpi',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final u = urlCtrl.text.trim();
              Navigator.pop(ctx);
              if (u.isNotEmpty) {
                widget.controller.installExtensionFromUrl(u);
              }
            },
            child: const Text('Install'),
          ),
        ],
      ),
    ).whenComplete(urlCtrl.dispose);
  }

  void _showUserscriptEditor(BuildContext context, {UserscriptRule? existing}) {
    final base = existing ?? widget.controller.createEmptyUserscript();
    final nameCtrl = TextEditingController(text: base.name);
    final descCtrl = TextEditingController(text: base.description);
    final matchCtrl = TextEditingController(text: base.matchPattern);
    final cssCtrl = TextEditingController(text: base.css);
    final jsCtrl = TextEditingController(text: base.js);
    String runAt = base.runAt;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.viewInsetsOf(ctx).bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      existing != null
                          ? 'Edit Userscript / CSS'
                          : 'New Userscript / CSS',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    if (existing != null)
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.redAccent),
                        onPressed: () {
                          widget.controller.deleteUserscript(existing.id);
                          Navigator.pop(ctx);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Rule Name',
                    hintText: 'e.g. Clean Hacker News',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Description (optional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: matchCtrl,
                  decoration: const InputDecoration(
                    labelText: 'URL Match Pattern (wildcards or domain)',
                    hintText: '*://*.example.com/* or example.com',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: runAt,
                  decoration:
                      const InputDecoration(labelText: 'Injection Timing'),
                  items: const [
                    DropdownMenuItem(
                      value: 'document_start',
                      child: Text('Document Start (fastest)'),
                    ),
                    DropdownMenuItem(
                      value: 'document_end',
                      child: Text('Document Ready (DOM loaded)'),
                    ),
                  ],
                  onChanged: (v) => setState(() => runAt = v ?? 'document_end'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: cssCtrl,
                  maxLines: 4,
                  style:
                      const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'Custom CSS',
                    hintText: 'body { font-family: sans-serif !important; }',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: jsCtrl,
                  maxLines: 5,
                  style:
                      const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'Custom JavaScript',
                    hintText: 'console.log("Hello from Aether!");',
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () {
                    final rule = base.copyWith(
                      name: nameCtrl.text.trim().isEmpty
                          ? 'Untitled Script'
                          : nameCtrl.text.trim(),
                      description: descCtrl.text.trim(),
                      matchPattern: matchCtrl.text.trim().isEmpty
                          ? '*://*/*'
                          : matchCtrl.text.trim(),
                      css: cssCtrl.text,
                      js: jsCtrl.text,
                      runAt: runAt,
                    );
                    widget.controller.addOrUpdateUserscript(rule);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save & Apply Live'),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      nameCtrl.dispose();
      descCtrl.dispose();
      matchCtrl.dispose();
      cssCtrl.dispose();
      jsCtrl.dispose();
    });
  }
}

class _CodeTag extends StatelessWidget {
  const _CodeTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 10.5,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
