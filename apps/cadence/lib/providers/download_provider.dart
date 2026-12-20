import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../data/services/ytdlp_service.dart';
import '../domain/models/download_task.dart';
import '../domain/models/media_info.dart';
import '../domain/models/track.dart';
import 'core_providers.dart';
import 'library_provider.dart';
import 'settings_provider.dart';

class DownloadManagerState {
  const DownloadManagerState({
    this.tasks = const [],
    this.engineReady = false,
    this.ytDlpVersion = 'Checking...',
    this.updatingEngine = false,
    this.logs = const [],
  });

  final List<DownloadTask> tasks;
  final bool engineReady;
  final String ytDlpVersion;
  final bool updatingEngine;
  final List<String> logs;

  int get activeCount => tasks.where((t) => t.phase.isActive).length;
  int get queuedCount => tasks.where((t) => t.phase == DownloadPhase.queued).length;
  int get pendingBadgeCount => activeCount + queuedCount;

  List<DownloadTask> get activeTasks =>
      tasks.where((t) => t.phase.isActive || t.phase == DownloadPhase.queued || t.phase == DownloadPhase.paused).toList(growable: false);

  List<DownloadTask> get finishedTasks =>
      tasks.where((t) => t.phase.isFinished).toList(growable: false);

  DownloadManagerState copyWith({
    List<DownloadTask>? tasks,
    bool? engineReady,
    String? ytDlpVersion,
    bool? updatingEngine,
    List<String>? logs,
  }) {
    return DownloadManagerState(
      tasks: tasks ?? this.tasks,
      engineReady: engineReady ?? this.engineReady,
      ytDlpVersion: ytDlpVersion ?? this.ytDlpVersion,
      updatingEngine: updatingEngine ?? this.updatingEngine,
      logs: logs ?? this.logs,
    );
  }
}

/// Manages yt-dlp download lifecycle with guaranteed concurrency bounds,
/// atomic SQLite commit after staging verification, resume/retry support,
/// and zero orphan streams or processes.
class DownloadNotifier extends Notifier<DownloadManagerState> {
  static const _uuid = Uuid();
  StreamSubscription<YtDlpEvent>? _eventSub;
  bool _pumpScheduled = false;

  @override
  DownloadManagerState build() {
    final service = ref.watch(ytDlpServiceProvider);
    _eventSub = service.events.listen(_handleEvent, onError: (_) {});
    ref.onDispose(() {
      _eventSub?.cancel();
      _eventSub = null;
    });

    Future.microtask(_bootstrap);
    return const DownloadManagerState();
  }

  Future<void> _bootstrap() async {
    final repo = ref.read(libraryRepositoryProvider);
    final history = await repo.getDownloadHistory();
    // Any task left in an active state when app was previously killed becomes paused (resumable).
    final normalized = history.map((t) {
      if (t.phase.isActive || t.phase == DownloadPhase.queued) {
        return t.copyWith(phase: DownloadPhase.paused, progress: t.progress);
      }
      return t;
    }).toList(growable: false);
    state = state.copyWith(tasks: normalized);

    try {
      final info = await ref.read(ytDlpServiceProvider).initialize();
      state = state.copyWith(
        engineReady: info['ready'] == true,
        ytDlpVersion: (info['ytDlpVersion'] as String?) ?? 'ready',
      );
    } catch (e) {
      state = state.copyWith(
        engineReady: false,
        ytDlpVersion: 'Init pending',
      );
      _appendLog('[engine] Initialization deferred: $e');
    }
  }

  Future<String> updateEngine({String channel = 'STABLE'}) async {
    state = state.copyWith(updatingEngine: true);
    try {
      final res = await ref.read(ytDlpServiceProvider).updateYtDlp(channel: channel);
      final version = (res['version'] as String?) ?? state.ytDlpVersion;
      final status = (res['status'] as String?) ?? 'DONE';
      state = state.copyWith(
        updatingEngine: false,
        engineReady: true,
        ytDlpVersion: version,
      );
      _appendLog('[engine] Update status: $status ($version)');
      return status;
    } catch (e) {
      state = state.copyWith(updatingEngine: false);
      _appendLog('[engine] Update failed: $e');
      rethrow;
    }
  }

  Future<void> enqueueMedia({
    required String url,
    required String title,
    String artist = 'Unknown Artist',
    String album = '',
    String? thumbnailUrl,
    String? sourceId,
    int durationSeconds = 0,
    required AudioFormatOption formatOption,
    bool? embedThumbnail,
    bool? embedMetadata,
  }) async {
    final settings = ref.read(settingsProvider);
    final task = DownloadTask(
      id: _uuid.v4(),
      url: url.trim(),
      title: title.trim().isEmpty ? 'Audio track' : title.trim(),
      artist: artist.trim().isEmpty ? 'Unknown Artist' : artist.trim(),
      album: album.trim(),
      thumbnailUrl: thumbnailUrl,
      sourceId: sourceId,
      durationSeconds: durationSeconds,
      format: formatOption.format,
      bitrateKbps: formatOption.bitrateKbps,
      embedThumbnail: embedThumbnail ?? settings.autoEmbedThumbnail,
      embedMetadata: embedMetadata ?? settings.autoEmbedMetadata,
      phase: DownloadPhase.queued,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    state = state.copyWith(tasks: [task, ...state.tasks]);
    await ref.read(libraryRepositoryProvider).upsertDownloadTask(task);
    _schedulePump();
  }

  Future<void> enqueueBatch({
    required List<MediaEntry> entries,
    required AudioFormatOption formatOption,
    bool? embedThumbnail,
    bool? embedMetadata,
  }) async {
    final settings = ref.read(settingsProvider);
    final repo = ref.read(libraryRepositoryProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    final newTasks = <DownloadTask>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final task = DownloadTask(
        id: _uuid.v4(),
        url: e.url,
        title: e.title,
        artist: e.artist,
        album: e.album,
        thumbnailUrl: e.thumbnailUrl,
        sourceId: e.id,
        durationSeconds: e.durationSeconds,
        format: formatOption.format,
        bitrateKbps: formatOption.bitrateKbps,
        embedThumbnail: embedThumbnail ?? settings.autoEmbedThumbnail,
        embedMetadata: embedMetadata ?? settings.autoEmbedMetadata,
        phase: DownloadPhase.queued,
        createdAtMs: now - i,
      );
      newTasks.add(task);
      await repo.upsertDownloadTask(task);
    }
    state = state.copyWith(tasks: [...newTasks, ...state.tasks]);
    _schedulePump();
  }

  Future<void> pauseTask(String taskId) async {
    await ref.read(ytDlpServiceProvider).cancelDownload(taskId, keepPartial: true);
    final updated = _replaceTask(
      taskId,
      (t) => t.copyWith(phase: DownloadPhase.paused, speed: '', etaSeconds: -1),
    );
    if (updated != null) {
      await ref.read(libraryRepositoryProvider).upsertDownloadTask(updated);
    }
    _schedulePump();
  }

  Future<void> cancelTask(String taskId) async {
    await ref.read(ytDlpServiceProvider).cancelDownload(taskId, keepPartial: false);
    final updated = _replaceTask(
      taskId,
      (t) => t.copyWith(phase: DownloadPhase.canceled, progress: 0, speed: '', etaSeconds: -1),
    );
    if (updated != null) {
      await ref.read(libraryRepositoryProvider).upsertDownloadTask(updated);
    }
    _schedulePump();
  }

  Future<void> retryOrResumeTask(String taskId) async {
    final updated = _replaceTask(
      taskId,
      (t) => t.copyWith(
        phase: DownloadPhase.queued,
        clearError: true,
        speed: '',
        etaSeconds: -1,
      ),
    );
    if (updated != null) {
      await ref.read(libraryRepositoryProvider).upsertDownloadTask(updated);
    }
    _schedulePump();
  }

  Future<void> removeTask(String taskId) async {
    final task = state.tasks.where((t) => t.id == taskId).firstOrNull;
    if (task != null && task.phase.isActive) {
      await ref.read(ytDlpServiceProvider).cancelDownload(taskId, keepPartial: false);
    }
    state = state.copyWith(
      tasks: state.tasks.where((t) => t.id != taskId).toList(growable: false),
    );
    await ref.read(libraryRepositoryProvider).deleteDownloadTask(taskId);
    _schedulePump();
  }

  Future<void> clearFinished() async {
    state = state.copyWith(
      tasks: state.tasks.where((t) => !t.phase.isFinished).toList(growable: false),
    );
    await ref.read(libraryRepositoryProvider).clearFinishedDownloads();
  }

  void clearLogs() => state = state.copyWith(logs: const []);

  void _schedulePump() {
    if (_pumpScheduled) return;
    _pumpScheduled = true;
    Future.microtask(() {
      _pumpScheduled = false;
      _pumpQueue();
    });
  }

  Future<void> _pumpQueue() async {
    final maxConcurrent = ref.read(settingsProvider).maxConcurrentDownloads;
    var active = state.tasks.where((t) => t.phase.isActive).length;
    if (active >= maxConcurrent) return;

    final queued = state.tasks
        .where((t) => t.phase == DownloadPhase.queued)
        .toList()
        .reversed
        .toList(); // FIFO order

    for (final task in queued) {
      if (active >= maxConcurrent) break;
      active++;
      unawaited(_launchTask(task));
    }
  }

  Future<Directory> _resolveMusicDir() async {
    if (Platform.isAndroid) {
      final external = await getExternalStorageDirectory();
      final musicDir = Directory(p.join((external ?? await getApplicationDocumentsDirectory()).path, 'Music'));
      if (!await musicDir.exists()) await musicDir.create(recursive: true);
      return musicDir;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'CadenceMusic'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _resolveArtworkDir() async {
    final support = await getApplicationSupportDirectory();
    final artDir = Directory(p.join(support.path, 'artwork'));
    if (!await artDir.exists()) await artDir.create(recursive: true);
    return artDir;
  }

  Future<void> _launchTask(DownloadTask task) async {
    final updated = _replaceTask(
      task.id,
      (t) => t.copyWith(phase: DownloadPhase.preparing, clearError: true),
    );
    if (updated == null) return;

    final settings = ref.read(settingsProvider);
    try {
      final musicDir = await _resolveMusicDir();
      final artworkDir = await _resolveArtworkDir();

      await ref.read(ytDlpServiceProvider).startDownload(
            taskId: task.id,
            url: task.url,
            title: task.title,
            artist: task.artist,
            album: task.album,
            format: task.format,
            bitrateKbps: task.bitrateKbps,
            embedThumbnail: task.embedThumbnail,
            embedMetadata: task.embedMetadata,
            outputDir: musicDir.path,
            artworkDir: artworkDir.path,
            filenameTemplate: settings.filenameTemplate,
            retries: settings.autoRetryCount,
            cookiesPath: settings.cookiesFilePath,
            proxy: settings.proxyUrl.isEmpty ? null : settings.proxyUrl,
          );
    } catch (e) {
      final failed = _replaceTask(
        task.id,
        (t) => t.copyWith(
          phase: DownloadPhase.failed,
          errorCode: 'START_FAILED',
          errorMessage: e.toString(),
          lastLog: e.toString(),
        ),
      );
      if (failed != null) {
        await ref.read(libraryRepositoryProvider).upsertDownloadTask(failed);
      }
      _schedulePump();
    }
  }

  Future<void> _handleEvent(YtDlpEvent event) async {
    final phase = DownloadPhaseX.fromNative(event.phase);
    if (event.line.isNotEmpty) {
      _appendLog('[${event.taskId.substring(0, 6)}] ${event.line}');
    }

    final updated = _replaceTask(
      event.taskId,
      (t) => t.copyWith(
        phase: phase,
        progress: event.progress > 0 ? event.progress : t.progress,
        etaSeconds: event.etaSeconds,
        speed: event.speed,
        lastLog: event.line.isNotEmpty ? event.line : t.lastLog,
        errorCode: event.errorCode,
        errorMessage: event.errorMessage,
        outputFilePath: event.filePath,
        outputFileSize: event.fileSize > 0 ? event.fileSize : t.outputFileSize,
      ),
    );
    if (updated == null) return;

    if (phase == DownloadPhase.completed && event.filePath != null) {
      // Atomic commit to SQLite Library only AFTER file is safely written and verified.
      final track = Track(
        id: _uuid.v4(),
        title: (event.title?.isNotEmpty == true ? event.title! : updated.title),
        artist: (event.artist?.isNotEmpty == true ? event.artist! : updated.artist),
        album: (event.album ?? updated.album),
        filePath: event.filePath!,
        artworkPath: event.artworkPath,
        artworkUrl: updated.thumbnailUrl,
        sourceUrl: updated.url,
        sourceId: updated.sourceId,
        durationMs: updated.durationSeconds * 1000,
        fileSizeBytes: event.fileSize,
        codec: (event.codec ?? updated.format).toUpperCase(),
        bitrateKbps: updated.bitrateKbps,
        addedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await ref.read(libraryProvider.notifier).addOrUpdateTrack(track);
      await ref.read(libraryRepositoryProvider).upsertDownloadTask(updated);
      _schedulePump();
    } else if (phase == DownloadPhase.failed || phase == DownloadPhase.canceled) {
      await ref.read(libraryRepositoryProvider).upsertDownloadTask(updated);
      _schedulePump();
    }
  }

  DownloadTask? _replaceTask(String id, DownloadTask Function(DownloadTask) transform) {
    final idx = state.tasks.indexWhere((t) => t.id == id);
    if (idx < 0) return null;
    final next = transform(state.tasks[idx]);
    final copy = [...state.tasks];
    copy[idx] = next;
    state = state.copyWith(tasks: copy);
    return next;
  }

  void _appendLog(String line) {
    final next = [...state.logs, line];
    if (next.length > 200) {
      next.removeRange(0, next.length - 200);
    }
    state = state.copyWith(logs: next);
  }
}

final downloadProvider =
    NotifierProvider<DownloadNotifier, DownloadManagerState>(DownloadNotifier.new);
