import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../domain/models/track.dart';
import 'core_providers.dart';
import 'library_provider.dart';

class PlayerViewState {
  const PlayerViewState({
    this.currentTrack,
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.bufferedPosition = Duration.zero,
    this.speed = 1.0,
    this.shuffleEnabled = false,
    this.loopMode = LoopMode.off,
    this.sleepTimerEndsAt,
    this.dominantColor,
    this.errorMessage,
  });

  final Track? currentTrack;
  final List<Track> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final Duration bufferedPosition;
  final double speed;
  final bool shuffleEnabled;
  final LoopMode loopMode;
  final DateTime? sleepTimerEndsAt;
  final Color? dominantColor;
  final String? errorMessage;

  bool get hasTrack => currentTrack != null;

  Duration? get sleepRemaining {
    final end = sleepTimerEndsAt;
    if (end == null) return null;
    final rem = end.difference(DateTime.now());
    return rem.isNegative ? Duration.zero : rem;
  }

  double get progress {
    if (duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  PlayerViewState copyWith({
    Track? currentTrack,
    bool clearCurrentTrack = false,
    List<Track>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    Duration? bufferedPosition,
    double? speed,
    bool? shuffleEnabled,
    LoopMode? loopMode,
    DateTime? sleepTimerEndsAt,
    bool clearSleepTimer = false,
    Color? dominantColor,
    bool clearDominantColor = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlayerViewState(
      currentTrack: clearCurrentTrack ? null : (currentTrack ?? this.currentTrack),
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      speed: speed ?? this.speed,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      loopMode: loopMode ?? this.loopMode,
      sleepTimerEndsAt: clearSleepTimer ? null : (sleepTimerEndsAt ?? this.sleepTimerEndsAt),
      dominantColor: clearDominantColor ? null : (dominantColor ?? this.dominantColor),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class PlayerNotifier extends Notifier<PlayerViewState> {
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _sleepTimer;
  String? _lastPaletteTrackId;

  @override
  PlayerViewState build() {
    final handler = ref.watch(audioHandlerProvider);
    final player = handler.player;

    handler.onTrackStarted = (trackId) {
      ref.read(libraryProvider.notifier).recordPlay(trackId);
      _extractPaletteForCurrent();
    };
    handler.onTrackDurationResolved = (trackId, duration) {
      ref.read(libraryProvider.notifier).updateDurationIfMissing(trackId, duration);
    };

    // Keep track metadata synced when favorites or edits change in Library.
    ref.listen(libraryProvider, (_, lib) {
      final current = state.currentTrack;
      if (current == null) return;
      final refreshed = lib.tracks.where((t) => t.id == current.id).firstOrNull;
      if (refreshed != null && refreshed != current) {
        state = state.copyWith(currentTrack: refreshed);
      }
    });

    _subs.add(player.playerStateStream.listen((ps) {
      state = state.copyWith(
        isPlaying: ps.playing,
        isBuffering: ps.processingState == ProcessingState.loading ||
            ps.processingState == ProcessingState.buffering,
      );
    }));

    _subs.add(player.positionStream.listen((pos) {
      state = state.copyWith(position: pos);
    }));

    _subs.add(player.durationStream.listen((dur) {
      if (dur != null) {
        state = state.copyWith(duration: dur);
      }
    }));

    _subs.add(player.bufferedPositionStream.listen((buf) {
      state = state.copyWith(bufferedPosition: buf);
    }));

    _subs.add(player.currentIndexStream.listen((idx) {
      final tracks = handler.currentTracks;
      final track = (idx != null && idx >= 0 && idx < tracks.length) ? tracks[idx] : null;
      state = state.copyWith(
        queue: tracks,
        currentIndex: idx ?? -1,
        currentTrack: track,
        clearCurrentTrack: track == null,
        duration: track != null && track.durationMs > 0 ? track.duration : Duration.zero,
      );
      _extractPaletteForCurrent();
    }));

    _subs.add(player.speedStream.listen((spd) {
      state = state.copyWith(speed: spd);
    }));

    _subs.add(player.shuffleModeEnabledStream.listen((shuf) {
      state = state.copyWith(shuffleEnabled: shuf);
    }));

    _subs.add(player.loopModeStream.listen((mode) {
      state = state.copyWith(loopMode: mode);
    }));

    ref.onDispose(() {
      _sleepTimer?.cancel();
      for (final sub in _subs) {
        sub.cancel();
      }
      _subs.clear();
      handler.onTrackStarted = null;
      handler.onTrackDurationResolved = null;
    });

    return const PlayerViewState();
  }

  Future<void> _extractPaletteForCurrent() async {
    final track = state.currentTrack;
    if (track == null || track.id == _lastPaletteTrackId) return;
    _lastPaletteTrackId = track.id;
    final palette = ref.read(artworkPaletteServiceProvider);
    final color = await palette.extractAccent(localPath: track.artworkPath);
    if (state.currentTrack?.id == track.id) {
      state = state.copyWith(dominantColor: color, clearDominantColor: color == null);
    }
  }

  Future<void> playQueue(List<Track> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    try {
      state = state.copyWith(clearError: true);
      await ref.read(audioHandlerProvider).playTracks(tracks, initialIndex: initialIndex);
    } catch (e) {
      state = state.copyWith(errorMessage: 'Could not play audio file: $e');
    }
  }

  Future<void> playSingle(Track track) => playQueue([track]);

  Future<void> togglePlayPause() async {
    final handler = ref.read(audioHandlerProvider);
    if (state.isPlaying) {
      await handler.pause();
    } else {
      await handler.play();
    }
  }

  Future<void> seek(Duration position) => ref.read(audioHandlerProvider).seek(position);

  Future<void> skipNext() => ref.read(audioHandlerProvider).skipToNext();

  Future<void> skipPrevious() => ref.read(audioHandlerProvider).skipToPrevious();

  Future<void> jumpToQueueIndex(int index) =>
      ref.read(audioHandlerProvider).skipToQueueItem(index);

  Future<void> playNext(Track track) async {
    final handler = ref.read(audioHandlerProvider);
    await handler.insertNext(track);
    state = state.copyWith(queue: handler.currentTracks);
  }

  Future<void> addToQueue(Track track) async {
    final handler = ref.read(audioHandlerProvider);
    if (!state.hasTrack) {
      await playSingle(track);
      return;
    }
    await handler.appendTrack(track);
    state = state.copyWith(queue: handler.currentTracks);
  }

  Future<void> removeFromQueue(int index) async {
    final handler = ref.read(audioHandlerProvider);
    await handler.removeQueueItemAtIndex(index);
    state = state.copyWith(queue: handler.currentTracks);
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final handler = ref.read(audioHandlerProvider);
    await handler.reorderQueueItem(oldIndex, newIndex);
    state = state.copyWith(queue: handler.currentTracks);
  }

  Future<void> dismissMiniPlayer() async {
    _sleepTimer?.cancel();
    await ref.read(audioHandlerProvider).clearQueue();
    _lastPaletteTrackId = null;
    state = const PlayerViewState();
  }

  Future<void> toggleShuffle() =>
      ref.read(audioHandlerProvider).setShuffleEnabled(!state.shuffleEnabled);

  Future<void> cycleLoopMode() {
    final next = switch (state.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    return ref.read(audioHandlerProvider).setLoop(next);
  }

  Future<void> setSpeed(double speed) => ref.read(audioHandlerProvider).setSpeed(speed);

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (duration == null) {
      state = state.copyWith(clearSleepTimer: true);
      return;
    }
    final endsAt = DateTime.now().add(duration);
    state = state.copyWith(sleepTimerEndsAt: endsAt);
    _sleepTimer = Timer(duration, () {
      ref.read(audioHandlerProvider).pause();
      state = state.copyWith(clearSleepTimer: true);
    });
  }
}

final playerProvider = NotifierProvider<PlayerNotifier, PlayerViewState>(PlayerNotifier.new);
