import 'package:material_ui/material_ui.dart';
import '../state/browser_controller.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.controller,
    required this.onOpenUrl,
    this.initialTab = 0,
  });

  final BrowserController controller;
  final ValueChanged<String> onOpenUrl;
  final int initialTab;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final TextEditingController _searchCtrl = TextEditingController();
  final ValueNotifier<String> _queryNotifier = ValueNotifier<String>('');

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _queryNotifier.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (_queryNotifier.value != normalized) {
      _queryNotifier.value = normalized;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Library'),
        bottom: _LibraryTabBar(
          controller: ctrl,
          tabController: _tabCtrl,
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: ValueListenableBuilder<String>(
              valueListenable: _queryNotifier,
              builder: (_, q, _) => TextField(
                controller: _searchCtrl,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Filter library...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: q.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 17),
                          onPressed: () {
                            _searchCtrl.clear();
                            _queryNotifier.value = '';
                          },
                        )
                      : null,
                ),
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _BookmarksTab(
                  controller: ctrl,
                  queryNotifier: _queryNotifier,
                  onOpenUrl: widget.onOpenUrl,
                ),
                _HistoryTab(
                  controller: ctrl,
                  queryNotifier: _queryNotifier,
                  onOpenUrl: widget.onOpenUrl,
                ),
                _ClosedTabsTab(
                  controller: ctrl,
                  queryNotifier: _queryNotifier,
                ),
                _DownloadsTab(
                  controller: ctrl,
                  queryNotifier: _queryNotifier,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryTabBar extends StatelessWidget implements PreferredSizeWidget {
  const _LibraryTabBar({
    required this.controller,
    required this.tabController,
  });

  final BrowserController controller;
  final TabController tabController;

  @override
  Size get preferredSize => const Size.fromHeight(kTextTabBarHeight);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller,
        controller.downloadsVersionNotifier,
      ]),
      builder: (_, _) => TabBar(
        controller: tabController,
        isScrollable: true,
        tabs: [
          Tab(text: 'Bookmarks (${controller.bookmarks.length})'),
          Tab(text: 'History (${controller.history.length})'),
          Tab(text: 'Closed (${controller.closedTabs.length})'),
          Tab(text: 'Downloads (${controller.downloads.length})'),
        ],
      ),
    );
  }
}

class _BookmarksTab extends StatelessWidget {
  const _BookmarksTab({
    required this.controller,
    required this.queryNotifier,
    required this.onOpenUrl,
  });

  final BrowserController controller;
  final ValueNotifier<String> queryNotifier;
  final ValueChanged<String> onOpenUrl;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, queryNotifier]),
      builder: (context, _) {
        final q = queryNotifier.value;
        final source = controller.bookmarks;
        final items = q.isEmpty
            ? source
            : source
                .where((b) =>
                    b.title.toLowerCase().contains(q) ||
                    b.url.toLowerCase().contains(q) ||
                    b.folderName.toLowerCase().contains(q))
                .toList();

        if (items.isEmpty) {
          return Center(
            child: Text(
              q.isEmpty
                  ? 'No bookmarks saved yet.'
                  : 'No bookmarks match "$q".',
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 6),
          itemBuilder: (context, index) {
            final b = items[index];
            return Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.star_rounded, size: 18),
                ),
                title: Text(
                  b.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${b.folderName} · ${b.url}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => controller.removeBookmark(b.id),
                ),
                onTap: () {
                  Navigator.pop(context);
                  onOpenUrl(b.url);
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({
    required this.controller,
    required this.queryNotifier,
    required this.onOpenUrl,
  });

  final BrowserController controller;
  final ValueNotifier<String> queryNotifier;
  final ValueChanged<String> onOpenUrl;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, queryNotifier]),
      builder: (context, _) {
        final q = queryNotifier.value;
        final source = controller.history;
        final items = q.isEmpty
            ? source
            : source
                .where((h) =>
                    h.title.toLowerCase().contains(q) ||
                    h.url.toLowerCase().contains(q))
                .toList();

        if (items.isEmpty) {
          return Center(
            child: Text(
              q.isEmpty
                  ? 'Browsing history is empty.'
                  : 'No history matches "$q".',
            ),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _confirmClearLibrary(
                    context,
                    title: 'Clear Browsing History?',
                    onConfirm: controller.clearHistory,
                  ),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                  label: const Text('Clear History'),
                ),
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final h = items[index];
                  final dt = DateTime.fromMillisecondsSinceEpoch(h.visitedAt);
                  final timeLabel =
                      '${dt.month}/${dt.day} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                  return Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.history_rounded, size: 17),
                      ),
                      title: Text(
                        h.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '$timeLabel · ${h.url}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.close_rounded, size: 17),
                        onPressed: () => controller.removeHistoryEntry(h.id),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        onOpenUrl(h.url);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Zen Library feature: Recently Closed Tabs filter!
class _ClosedTabsTab extends StatelessWidget {
  const _ClosedTabsTab({
    required this.controller,
    required this.queryNotifier,
  });

  final BrowserController controller;
  final ValueNotifier<String> queryNotifier;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, queryNotifier]),
      builder: (context, _) {
        final q = queryNotifier.value;
        final source = controller.closedTabs;
        final items = q.isEmpty
            ? source
            : source
                .where((t) =>
                    t.displayTitle.toLowerCase().contains(q) ||
                    t.url.toLowerCase().contains(q))
                .toList();

        if (items.isEmpty) {
          return Center(
            child: Text(
              q.isEmpty
                  ? 'No recently closed tabs.'
                  : 'No closed tabs match "$q".',
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 6),
          itemBuilder: (context, index) {
            final t = items[index];
            return Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.restore_rounded, size: 18),
                ),
                title: Text(
                  t.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  t.displayHost,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: const Text(
                  'Reopen',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(context);
                  controller.reopenClosedTab(t);
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _DownloadsTab extends StatelessWidget {
  const _DownloadsTab({
    required this.controller,
    required this.queryNotifier,
  });

  final BrowserController controller;
  final ValueNotifier<String> queryNotifier;

  @override
  Widget build(BuildContext context) {
    // Subscribes narrowly to downloadsVersionNotifier so download progress ticks
    // never force unrelated tabs or BrowserShell to rebuild.
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.downloadsVersionNotifier,
        queryNotifier,
      ]),
      builder: (context, _) {
        final q = queryNotifier.value;
        final source = controller.downloads;
        final items = q.isEmpty
            ? source
            : source
                .where((d) =>
                    d.filename.toLowerCase().contains(q) ||
                    d.url.toLowerCase().contains(q))
                .toList();

        if (items.isEmpty) {
          return Center(
            child: Text(
              q.isEmpty ? 'No downloads yet.' : 'No downloads match "$q".',
            ),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _confirmClearLibrary(
                    context,
                    title: 'Clear Downloads List?',
                    onConfirm: controller.clearDownloads,
                  ),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                  label: const Text('Clear Downloads'),
                ),
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final d = items[index];
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        child: Icon(
                          d.status == 'completed'
                              ? Icons.check_circle_outline_rounded
                              : d.status == 'failed'
                                  ? Icons.error_outline_rounded
                                  : Icons.downloading_rounded,
                          size: 19,
                        ),
                      ),
                      title: Text(
                        d.filename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.status == 'downloading'
                                ? 'Downloading ${d.progress}%'
                                : d.status.toUpperCase(),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          if (d.status == 'downloading') ...[
                            const SizedBox(height: 4),
                            RepaintBoundary(
                              child: LinearProgressIndicator(
                                value:
                                    d.progress > 0 ? d.progress / 100.0 : null,
                              ),
                            ),
                          ],
                        ],
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () => controller.removeDownload(d.id),
                      ),
                      onTap: d.status == 'completed'
                          ? () => controller.openDownload(d)
                          : null,
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

Future<void> _confirmClearLibrary(
  BuildContext context, {
  required String title,
  required VoidCallback onConfirm,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: const Text('This action cannot be undone.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Clear'),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    onConfirm();
  }
}
