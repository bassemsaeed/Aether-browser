import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_constants.dart';
import '../domain/models/audio_fx.dart';
import 'core_providers.dart';

class AudioFxNotifier extends Notifier<AudioFxState> {
  static const MethodChannel _channel = MethodChannel(AppConstants.audioFxMethodChannel);
  static const String _prefsKey = 'audio_fx_state_v1';

  StreamSubscription<int?>? _sessionSub;
  int _sessionId = 0;

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  @override
  AudioFxState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final handler = ref.watch(audioHandlerProvider);

    AudioFxState initial = const AudioFxState();
    final saved = prefs.getString(_prefsKey);
    if (saved != null && saved.isNotEmpty) {
      try {
        initial = AudioFxState.fromPrefsJson(saved);
      } catch (_) {}
    }

    // Attach dynamically whenever ExoPlayer creates or rotates its Android audioSessionId.
    _sessionSub = handler.player.androidAudioSessionIdStream.listen((sid) {
      if (sid != null && sid > 0 && sid != _sessionId) {
        _sessionId = sid;
        _attachAndSync(sid);
      }
    });

    // Apply initial playback speed/pitch if restored from previous session.
    Future.microtask(() async {
      final currentSid = handler.player.androidAudioSessionId;
      if (currentSid != null && currentSid > 0) {
        _sessionId = currentSid;
        await _attachAndSync(currentSid);
      }
      if (initial.enabled) {
        await _applyTempoPitch(initial);
      }
    });

    ref.onDispose(() {
      _sessionSub?.cancel();
      _sessionSub = null;
    });

    return initial;
  }

  Future<void> _attachAndSync(int sessionId) async {
    if (!_isAndroid) return;
    try {
      final caps = await _channel.invokeMapMethod<String, dynamic>(
        'attachSession',
        {'sessionId': sessionId},
      );
      if (caps != null) {
        final freqs = (caps['centerFreqsHz'] as List<dynamic>?)
                ?.map((e) => (e as num).toInt())
                .toList() ??
            state.centerFreqsHz;
        final minDb = (caps['minGainDb'] as num?)?.toDouble() ?? -12.0;
        final maxDb = (caps['maxGainDb'] as num?)?.toDouble() ?? 12.0;
        final hasEnv = (caps['hasEnvReverb'] as bool?) ?? true;
        state = state.copyWith(
          centerFreqsHz: freqs.isNotEmpty ? freqs : state.centerFreqsHz,
          minGainDb: minDb.clamp(-15.0, -6.0),
          maxGainDb: maxDb.clamp(6.0, 15.0),
          hasEnvReverb: hasEnv,
        );
      }
      await _pushNativeState(state);
    } catch (_) {}
  }

  Future<void> _commit(AudioFxState next, {bool tempoChanged = false}) async {
    state = next;
    ref.read(sharedPreferencesProvider).setString(_prefsKey, next.toPrefsJson());
    await _pushNativeState(next);
    if (tempoChanged) {
      await _applyTempoPitch(next);
    }
  }

  Future<void> _pushNativeState(AudioFxState s) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('applyState', s.toNativeMap(_sessionId));
    } catch (_) {}
  }

  Future<void> _applyTempoPitch(AudioFxState s) async {
    final handler = ref.read(audioHandlerProvider);
    final spd = s.enabled ? s.speed.clamp(0.5, 2.0) : 1.0;
    final ptc = s.enabled ? s.pitch.clamp(0.5, 2.0) : 1.0;
    try {
      await handler.setSpeed(spd);
      await handler.setPitch(ptc);
    } catch (_) {}
  }

  Future<void> setEnabled(bool enabled) =>
      _commit(state.copyWith(enabled: enabled), tempoChanged: true);

  Future<void> applyPreset(VibePreset preset) =>
      _commit(state.applyPreset(preset), tempoChanged: true);

  Future<void> reset() => _commit(state.applyPreset(VibePreset.flat), tempoChanged: true);

  Future<void> toggleSlowedReverb() {
    if (state.enabled && state.presetId == VibePreset.slowedReverb.id) {
      return applyPreset(VibePreset.flat);
    }
    return applyPreset(VibePreset.slowedReverb);
  }

  Future<void> setSpeed(double speed) {
    final clamped = speed.clamp(0.5, 2.0);
    return _commit(
      state.copyWith(
        enabled: true,
        presetId: 'custom',
        speed: clamped,
        pitch: state.linkSpeedPitch ? clamped : state.pitch,
      ),
      tempoChanged: true,
    );
  }

  Future<void> setPitch(double pitch) {
    final clamped = pitch.clamp(0.5, 2.0);
    return _commit(
      state.copyWith(
        enabled: true,
        presetId: 'custom',
        pitch: clamped,
      ),
      tempoChanged: true,
    );
  }

  Future<void> setLinkSpeedPitch(bool linked) {
    return _commit(
      state.copyWith(
        linkSpeedPitch: linked,
        pitch: linked ? state.speed : state.pitch,
      ),
      tempoChanged: linked,
    );
  }

  Future<void> setBandGain(int index, double gainDb) {
    final clamped = gainDb.clamp(state.minGainDb, state.maxGainDb);
    final bands = List<double>.from(state.bandGainsDb);
    if (index < 0 || index >= bands.length) return Future.value();
    bands[index] = clamped;
    return _commit(
      state.copyWith(
        enabled: true,
        eqEnabled: true,
        presetId: 'custom',
        bandGainsDb: bands,
      ),
    );
  }

  Future<void> setEqEnabled(bool enabled) => _commit(state.copyWith(eqEnabled: enabled));

  Future<void> setBassBoost(int value) => _commit(
        state.copyWith(
          enabled: true,
          presetId: 'custom',
          bassBoost: value.clamp(0, 1000),
        ),
      );

  Future<void> setVirtualizer(int value) => _commit(
        state.copyWith(
          enabled: true,
          presetId: 'custom',
          virtualizer: value.clamp(0, 1000),
        ),
      );

  Future<void> setReverbMix(double mix) => _commit(
        state.copyWith(
          enabled: true,
          presetId: 'custom',
          reverbMix: mix.clamp(0.0, 1.0),
        ),
      );

  Future<void> setReverbRoom(double room) => _commit(
        state.copyWith(
          enabled: true,
          presetId: 'custom',
          reverbRoom: room.clamp(0.0, 1.0),
        ),
      );

  Future<void> setReverbWarmth(double warmth) => _commit(
        state.copyWith(
          enabled: true,
          presetId: 'custom',
          reverbWarmth: warmth.clamp(0.0, 1.0),
        ),
      );

  Future<void> setPreampDb(double db) => _commit(
        state.copyWith(
          enabled: true,
          presetId: 'custom',
          preampDb: db.clamp(-6.0, 6.0),
        ),
      );
}

final audioFxProvider = NotifierProvider<AudioFxNotifier, AudioFxState>(AudioFxNotifier.new);
