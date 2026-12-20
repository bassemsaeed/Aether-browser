import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/download_task.dart';
import '../../providers/download_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../shared/widgets/cadence_artwork.dart';
import '../../shared/widgets/empty_state_view.dart';

class QueueScreen extends ConsumerWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final state = ref.watch(downloadProvider);
    final active = state.activeTasks;
    final finished = state.finishedTasks;
    final hasPlayer = ref.watch(playerProvider.select((p) => p.hasTrack));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
        actions: [
          if (state.logs.isNotEmpty)
            IconButton(
              icon: const Icon(LucideIcons.terminal, size: 19),
              tooltip: 'Activity logs',
              onPressed: () => _showLogsSheet(context, ref),
            ),
          if (finished.isNotEmpty)
            TextButton(
              onPressed: () => ref.read(downloadProvider.notifier).clearFinished(),
              child: Text('Clear', style: TextStyle(color: t.accent)),
            ),
        ],
      ),
      body: state.tasks.isEmpty
          ? const EmptyStateView(
              icon: LucideIcons.arrowDownToLine,
              title: 'Queue is clear',
              subtitle: 'Paste a YouTube or YouTube Music link or search to queue audio downloads.',
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, hasPlayer ? 104 : 32),
              children: [
                if (active.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                    child: Text(
                      'ACTIVE & QUEUED (${active.length})',
                      style: t.monoStyle.copyWith(letterSpacing: 1.1, fontSize: 10.5),
                    ),
                  ),
                  ...active.map((task) => _TaskCard(task: task)),
                  const SizedBox(height: 16),
                ],
                if (finished.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                    child: Text(
                      'HISTORY (${finished.length})',
                      style: t.monoStyle.copyWith(letterSpacing: 1.1, fontSize: 10.5),
                    ),
                  ),
                  ...finished.map((task) => _TaskCard(task: task)),
                ],
              ],
            ),
    );
  }

  void _showLogsSheet(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final logs = ref.watch(downloadProvider).logs;
          return DraggableScrollableSheet(
            initialChildSize: 0.65,
            maxChildSize: 0.92,
            expand: false,
            builder: (_, scrollCtrl) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                  child: Row(
                    children: [
                      Text('Download activity log', style: ctx.text.titleLarge),
                      const Spacer(),
                      TextButton(
                        onPressed: () => ref.read(downloadProvider.notifier).clearLogs(),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView.builder(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.all(16),
                    itemCount: logs.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: SelectableText(
                        logs[i],
                        style: t.monoStyle.copyWith(fontSize: 11, color: t.ink.withValues(alpha: 0.85)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TaskCard extends ConsumerWidget {
  const _TaskCard({required this.task});
  final DownloadTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final notifier = ref.read(downloadProvider.notifier);

    Color statusColor;
    switch (task.phase) {
      case DownloadPhase.completed:
        statusColor = const Color(0xFF6BA87D);
      case DownloadPhase.failed:
        statusColor = context.colors.error;
      case DownloadPhase.paused:
      case DownloadPhase.canceled:
        statusColor = t.inkMuted;
      default:
        statusColor = t.accent;
    }

    final pct = (task.progress / 100.0).clamp(0.0, 1.0);
    final metaParts = <String>[
      task.phase.label,
      task.format.toUpperCase(),
      if (task.phase.isActive && task.progress > 0) '${task.progress.toStringAsFixed(0)}%',
      if (task.phase.isActive && task.speed.isNotEmpty) task.speed,
      if (task.phase.isActive && task.etaSeconds > 0) 'ETA ${formatEta(task.etaSeconds)}',
      if (task.phase == DownloadPhase.completed && task.outputFileSize > 0)
        formatFileSize(task.outputFileSize),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(t.cardRadius),
        border: Border.all(color: t.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CadenceArtwork(
                remoteUrl: task.thumbnailUrl,
                size: 50,
                borderRadius: t.artworkRadius,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall?.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      task.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      metaParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.monoStyle.copyWith(fontSize: 10.5, color: statusColor),
                    ),
                  ],
                ),
              ),
              _trailingActions(context, ref, notifier, statusColor),
            ],
          ),
          if (task.phase.isActive || task.phase == DownloadPhase.paused) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (task.phase == DownloadPhase.preparing ||
                        task.phase == DownloadPhase.converting ||
                        task.phase == DownloadPhase.embeddingArt)
                    ? null
                    : pct,
                minHeight: 4,
                backgroundColor: t.surfaceElevated,
                color: statusColor,
              ),
            ),
          ],
          if (task.phase == DownloadPhase.failed && task.errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              task.errorMessage!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodyMedium?.copyWith(
                fontSize: 11.5,
                color: context.colors.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _trailingActions(
    BuildContext context,
    WidgetRef ref,
    DownloadNotifier notifier,
    Color statusColor,
  ) {
    final t = context.tokens;
    if (task.phase.isActive) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons.pause, size: 18, color: t.inkMuted),
            tooltip: 'Pause',
            onPressed: () => notifier.pauseTask(task.id),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons.x, size: 18, color: t.inkMuted),
            tooltip: 'Cancel',
            onPressed: () => notifier.cancelTask(task.id),
          ),
        ],
      );
    }
    if (task.phase == DownloadPhase.paused ||
        task.phase == DownloadPhase.failed ||
        task.phase == DownloadPhase.canceled) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              task.phase == DownloadPhase.paused ? LucideIcons.play : LucideIcons.rotateCw,
              size: 18,
              color: t.accent,
            ),
            tooltip: task.phase == DownloadPhase.paused ? 'Resume' : 'Retry',
            onPressed: () => notifier.retryOrResumeTask(task.id),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons.trash2, size: 17, color: t.inkMuted),
            tooltip: 'Remove',
            onPressed: () => notifier.removeTask(task.id),
          ),
        ],
      );
    }
    if (task.phase == DownloadPhase.completed) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons.play, size: 18, color: statusColor),
            tooltip: 'Play track',
            onPressed: () {
              final tracks = ref.read(libraryProvider).tracks;
              final match = tracks
                  .where((tr) => tr.filePath == task.outputFilePath)
                  .firstOrNull;
              if (match != null) {
                ref.read(playerProvider.notifier).playSingle(match);
              }
            },
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons.x, size: 16, color: t.inkMuted),
            tooltip: 'Dismiss',
            onPressed: () => notifier.removeTask(task.id),
          ),
        ],
      );
    }
    return IconButton(
      visualDensity: VisualDensity.compact,
      icon: Icon(LucideIcons.x, size: 17, color: t.inkMuted),
      tooltip: 'Cancel',
      onPressed: () => notifier.cancelTask(task.id),
    );
  }
}
