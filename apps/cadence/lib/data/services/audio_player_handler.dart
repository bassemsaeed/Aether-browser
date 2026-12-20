import 'dart:async';
import 'dart:io';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import '../../domain/models/track.dart';

class CadenceAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  CadenceAudioHandler({AudioPlayer? player}) : _player = player ?? AudioPlayer() {
    _init();
  }

  final AudioPlayer _player;
  final List<Track> _trackQueue = [];
  StreamSubscription<PlaybackEvent>? _playbackSub;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<ProcessingState>? _stateSub;
  StreamSubscription<AudioInterruptionEvent>? _interruptSub;
  StreamSubscription<void>? _noisySub;
  bool _wasPlayingBeforeDuck = false;
  bool _disposed = false;

  AudioPlayer get player => _player;
  List<Track> get currentTracks => List.unmodifiable(_trackQueue);

  Track? get currentTrack {
    final idx = _player.currentIndex;
    if (idx == null || idx < 0 || idx >= _trackQueue.length) return null;
    return _trackQueue[idx];
  }

  void Function(String trackId, Duration duration)? onTrackDurationResolved;
  void Function(String trackId)? onTrackStarted;

  Future<void> _init() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _noisySub = session.becomingNoisyEventStream.listen((_) {
        if (!_disposed) pause();
      });
      _interruptSub = session.interruptionEventStream.listen((event) {
        if (_disposed) return;
        if (event.begin) {
          if (event.type == AudioInterruptionType.duck) {
            _player.setVolume(0.35);
          } else {
            _wasPlayingBeforeDuck = _player.playing;
            pause();
          }
        } else {
          if (event.type == AudioInterruptionType.duck) {
            _player.setVolume(1.0);
          } else if (event.type == AudioInterruptionType.pause && _wasPlayingBeforeDuck) {
            _wasPlayingBeforeDuck = false;
            play();
          }
        }
      });
    } catch (_) {
      // Safe on test/desktop environments lacking platform audio session.
    }

    _playbackSub = _player.playbackEventStream.listen(
      _broadcastState,
      onError: (_) {},
    );

    _indexSub = _player.currentIndexStream.listen((index) {
      if (_disposed) return;
      if (index != null && index >= 0 && index < _trackQueue.length) {
        final track = _trackQueue[index];
        mediaItem.add(_trackToMediaItem(track, duration: _player.duration));
        onTrackStarted?.call(track.id);
      }
    });

    _durationSub = _player.durationStream.listen((duration) {
      if (_disposed || duration == null || duration <= Duration.zero) return;
      final track = currentTrack;
      if (track != null) {
        mediaItem.add(_trackToMediaItem(track, duration: duration));
        onTrackDurationResolved?.call(track.id, duration);
      }
    });

    _stateSub = _player.processingStateStream.listen((state) {
      if (_disposed) return;
      if (state == ProcessingState.completed) {
        // Handled cleanly by loop mode; if LoopMode.off, pause at end.
        _player.seek(Duration.zero);
        _player.pause();
      }
    });
  }

  MediaItem _trackToMediaItem(Track track, {Duration? duration}) {
    Uri? artUri;
    if (track.artworkPath != null &&
        track.artworkPath!.isNotEmpty &&
        File(track.artworkPath!).existsSync()) {
      artUri = Uri.file(track.artworkPath!);
    } else if (track.artworkUrl != null && track.artworkUrl!.startsWith('http')) {
      artUri = Uri.tryParse(track.artworkUrl!);
    }
    return MediaItem(
      id: track.id,
      title: track.title,
      artist: track.displayArtist,
      album: track.album,
      duration: duration ?? (track.durationMs > 0 ? track.duration : null),
      artUri: artUri,
      extras: {
        'filePath': track.filePath,
        'codec': track.codec,
        'bitrate': track.bitrateKbps,
      },
    );
  }

  AudioSource _sourceForTrack(Track track) {
    final tag = _trackToMediaItem(track);
    if (track.filePath.startsWith('content://')) {
      return AudioSource.uri(Uri.parse(track.filePath), tag: tag);
    }
    return AudioSource.file(track.filePath, tag: tag);
  }

  Future<void> playTracks(
    List<Track> tracks, {
    int initialIndex = 0,
    bool autoPlay = true,
  }) async {
    if (tracks.isEmpty) return;
    _trackQueue
      ..clear()
      ..addAll(tracks);

    final safeIndex = initialIndex.clamp(0, tracks.length - 1);
    final items = tracks.map(_trackToMediaItem).toList(growable: false);
    queue.add(items);
    mediaItem.add(items[safeIndex]);

    final sources = tracks.map(_sourceForTrack).toList(growable: false);

    await _player.setAudioSources(
      sources,
      initialIndex: safeIndex,
      initialPosition: Duration.zero,
    );

    if (autoPlay) {
      await _player.play();
    }
  }

  Future<void> appendTrack(Track track) async {
    _trackQueue.add(track);
    final item = _trackToMediaItem(track);
    queue.add([...queue.value, item]);
    await _player.addAudioSource(_sourceForTrack(track));
  }

  Future<void> insertNext(Track track) async {
    if (_trackQueue.isEmpty) {
      await playTracks([track]);
      return;
    }
    final insertAt = ((_player.currentIndex ?? 0) + 1).clamp(0, _trackQueue.length);
    _trackQueue.insert(insertAt, track);
    final item = _trackToMediaItem(track);
    final q = [...queue.value]..insert(insertAt, item);
    queue.add(q);
    await _player.insertAudioSource(insertAt, _sourceForTrack(track));
  }

  Future<void> removeQueueItemAtIndex(int index) async {
    if (index < 0 || index >= _trackQueue.length) return;
    _trackQueue.removeAt(index);
    final q = [...queue.value]..removeAt(index);
    queue.add(q);
    await _player.removeAudioSourceAt(index);
    if (_trackQueue.isEmpty) {
      mediaItem.add(null);
      await _player.stop();
    }
  }

  Future<void> reorderQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _trackQueue.length) return;
    final clamped = newIndex.clamp(0, _trackQueue.length - 1);
    if (oldIndex == clamped) return;

    final moved = _trackQueue.removeAt(oldIndex);
    _trackQueue.insert(clamped, moved);
    final q = [...queue.value];
    final movedItem = q.removeAt(oldIndex);
    q.insert(clamped, movedItem);
    queue.add(q);
    await _player.moveAudioSource(oldIndex, clamped);
  }

  Future<void> clearQueue() async {
    _trackQueue.clear();
    queue.add(const []);
    mediaItem.add(null);
    await _player.stop();
  }

  Future<void> setShuffleEnabled(bool enabled) async {
    await _player.setShuffleModeEnabled(enabled);
    if (enabled) await _player.shuffle();
  }

  Future<void> setLoop(LoopMode mode) async {
    await _player.setLoopMode(mode);
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (_player.hasNext) {
      await _player.seekToNext();
    } else if (_trackQueue.isNotEmpty) {
      await _player.seek(Duration.zero, index: 0);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
    } else if (_player.hasPrevious) {
      await _player.seekToPrevious();
    } else if (_trackQueue.isNotEmpty) {
      await _player.seek(Duration.zero, index: _trackQueue.length - 1);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _trackQueue.length) return;
    await _player.seek(Duration.zero, index: index);
    await _player.play();
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed.clamp(0.5, 2.0));

  Future<void> setPitch(double pitch) => _player.setPitch(pitch.clamp(0.5, 2.0));

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  void _broadcastState(PlaybackEvent event) {
    if (_disposed) return;
    final playing = _player.playing;
    final processingState = switch (_player.processingState) {
      ProcessingState.idle => AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };

    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processingState,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: event.currentIndex,
      ),
    );
  }

  Future<void> disposeHandler() async {
    if (_disposed) return;
    _disposed = true;
    await _playbackSub?.cancel();
    await _indexSub?.cancel();
    await _durationSub?.cancel();
    await _stateSub?.cancel();
    await _interruptSub?.cancel();
    await _noisySub?.cancel();
    await _player.dispose();
  }
}
