import 'dart:convert';

class VibePreset {
  const VibePreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.speed,
    required this.pitch,
    required this.linkSpeedPitch,
    required this.bandGainsDb,
    required this.bassBoost,
    required this.virtualizer,
    required this.reverbMix,
    required this.reverbRoom,
    required this.reverbWarmth,
    required this.preampDb,
  });

  final String id;
  final String name;
  final String subtitle;
  final double speed;
  final double pitch;
  final bool linkSpeedPitch;
  final List<double> bandGainsDb; // 5-band normalized curve (-10..+10 dB)
  final int bassBoost; // 0..1000
  final int virtualizer; // 0..1000
  final double reverbMix; // 0..1
  final double reverbRoom; // 0..1
  final double reverbWarmth; // 0..1
  final double preampDb; // -6..+6 dB

  static const flat = VibePreset(
    id: 'flat',
    name: 'Studio Flat',
    subtitle: 'Pure bypass',
    speed: 1.0,
    pitch: 1.0,
    linkSpeedPitch: true,
    bandGainsDb: [0.0, 0.0, 0.0, 0.0, 0.0],
    bassBoost: 0,
    virtualizer: 0,
    reverbMix: 0.0,
    reverbRoom: 0.45,
    reverbWarmth: 0.65,
    preampDb: 0.0,
  );

  static const slowedReverb = VibePreset(
    id: 'slowed_reverb',
    name: 'Slowed + Reverb',
    subtitle: '0.85× · warm hall',
    speed: 0.85,
    pitch: 0.85,
    linkSpeedPitch: true,
    bandGainsDb: [2.2, 1.0, -0.5, -1.5, -2.5],
    bassBoost: 180,
    virtualizer: 340,
    reverbMix: 0.62,
    reverbRoom: 0.74,
    reverbWarmth: 0.80,
    preampDb: -1.0,
  );

  static const daycore = VibePreset(
    id: 'daycore',
    name: 'Daycore',
    subtitle: '0.78× · deep cavern',
    speed: 0.78,
    pitch: 0.78,
    linkSpeedPitch: true,
    bandGainsDb: [3.2, 1.4, -1.0, -2.5, -3.5],
    bassBoost: 280,
    virtualizer: 460,
    reverbMix: 0.76,
    reverbRoom: 0.90,
    reverbWarmth: 0.88,
    preampDb: -1.5,
  );

  static const nightcore = VibePreset(
    id: 'nightcore',
    name: 'Sped Up',
    subtitle: '1.20× · airy lift',
    speed: 1.20,
    pitch: 1.18,
    linkSpeedPitch: true,
    bandGainsDb: [-0.5, 0.0, 0.8, 2.0, 2.6],
    bassBoost: 80,
    virtualizer: 160,
    reverbMix: 0.14,
    reverbRoom: 0.35,
    reverbWarmth: 0.35,
    preampDb: -0.5,
  );

  static const bassBoostPreset = VibePreset(
    id: 'bass_boost',
    name: 'Bass Boost',
    subtitle: 'Punchy low end',
    speed: 1.0,
    pitch: 1.0,
    linkSpeedPitch: true,
    bandGainsDb: [5.5, 3.0, 0.0, 0.4, 1.0],
    bassBoost: 620,
    virtualizer: 120,
    reverbMix: 0.0,
    reverbRoom: 0.3,
    reverbWarmth: 0.6,
    preampDb: -2.0,
  );

  static const warmTape = VibePreset(
    id: 'warm_tape',
    name: 'Warm Tape',
    subtitle: 'Analog lo-fi feel',
    speed: 0.96,
    pitch: 0.96,
    linkSpeedPitch: true,
    bandGainsDb: [2.0, 1.6, 0.6, -1.8, -4.0],
    bassBoost: 200,
    virtualizer: 120,
    reverbMix: 0.22,
    reverbRoom: 0.42,
    reverbWarmth: 0.92,
    preampDb: -0.5,
  );

  static const vocalFocus = VibePreset(
    id: 'vocal_focus',
    name: 'Vocal Focus',
    subtitle: 'Crisp presence',
    speed: 1.0,
    pitch: 1.0,
    linkSpeedPitch: true,
    bandGainsDb: [-2.0, -0.5, 2.5, 3.0, 1.0],
    bassBoost: 0,
    virtualizer: 0,
    reverbMix: 0.0,
    reverbRoom: 0.25,
    reverbWarmth: 0.5,
    preampDb: 0.0,
  );

  static const spatialHall = VibePreset(
    id: 'spatial_hall',
    name: 'Spatial Hall',
    subtitle: 'Wide headphones',
    speed: 1.0,
    pitch: 1.0,
    linkSpeedPitch: true,
    bandGainsDb: [1.0, 0.0, -0.5, 1.2, 1.8],
    bassBoost: 120,
    virtualizer: 820,
    reverbMix: 0.46,
    reverbRoom: 0.68,
    reverbWarmth: 0.65,
    preampDb: -1.0,
  );

  static const List<VibePreset> all = [
    flat,
    slowedReverb,
    daycore,
    nightcore,
    bassBoostPreset,
    warmTape,
    vocalFocus,
    spatialHall,
  ];
}

class AudioFxState {
  const AudioFxState({
    this.enabled = false,
    this.presetId = 'flat',
    this.eqEnabled = true,
    this.speed = 1.0,
    this.pitch = 1.0,
    this.linkSpeedPitch = true,
    this.bandGainsDb = const [0.0, 0.0, 0.0, 0.0, 0.0],
    this.bassBoost = 0,
    this.virtualizer = 0,
    this.reverbMix = 0.0,
    this.reverbRoom = 0.45,
    this.reverbWarmth = 0.65,
    this.preampDb = 0.0,
    this.centerFreqsHz = const [60, 230, 910, 3600, 14000],
    this.minGainDb = -12.0,
    this.maxGainDb = 12.0,
    this.hasEnvReverb = true,
  });

  final bool enabled;
  final String presetId;
  final bool eqEnabled;
  final double speed;
  final double pitch;
  final bool linkSpeedPitch;
  final List<double> bandGainsDb;
  final int bassBoost;
  final int virtualizer;
  final double reverbMix;
  final double reverbRoom;
  final double reverbWarmth;
  final double preampDb;

  // Device-reported capabilities
  final List<int> centerFreqsHz;
  final double minGainDb;
  final double maxGainDb;
  final bool hasEnvReverb;

  bool get isActive =>
      enabled &&
      ((speed - 1.0).abs() > 0.005 ||
          (pitch - 1.0).abs() > 0.005 ||
          bassBoost > 0 ||
          virtualizer > 0 ||
          reverbMix > 0.02 ||
          preampDb.abs() > 0.05 ||
          (eqEnabled && bandGainsDb.any((g) => g.abs() > 0.1)));

  AudioFxState applyPreset(VibePreset p) {
    final isFlat = p.id == VibePreset.flat.id;
    return copyWith(
      enabled: !isFlat,
      presetId: p.id,
      eqEnabled: true,
      speed: p.speed,
      pitch: p.pitch,
      linkSpeedPitch: p.linkSpeedPitch,
      bandGainsDb: List<double>.from(p.bandGainsDb),
      bassBoost: p.bassBoost,
      virtualizer: p.virtualizer,
      reverbMix: p.reverbMix,
      reverbRoom: p.reverbRoom,
      reverbWarmth: p.reverbWarmth,
      preampDb: p.preampDb,
    );
  }

  AudioFxState copyWith({
    bool? enabled,
    String? presetId,
    bool? eqEnabled,
    double? speed,
    double? pitch,
    bool? linkSpeedPitch,
    List<double>? bandGainsDb,
    int? bassBoost,
    int? virtualizer,
    double? reverbMix,
    double? reverbRoom,
    double? reverbWarmth,
    double? preampDb,
    List<int>? centerFreqsHz,
    double? minGainDb,
    double? maxGainDb,
    bool? hasEnvReverb,
  }) {
    return AudioFxState(
      enabled: enabled ?? this.enabled,
      presetId: presetId ?? this.presetId,
      eqEnabled: eqEnabled ?? this.eqEnabled,
      speed: speed ?? this.speed,
      pitch: pitch ?? this.pitch,
      linkSpeedPitch: linkSpeedPitch ?? this.linkSpeedPitch,
      bandGainsDb: bandGainsDb ?? this.bandGainsDb,
      bassBoost: bassBoost ?? this.bassBoost,
      virtualizer: virtualizer ?? this.virtualizer,
      reverbMix: reverbMix ?? this.reverbMix,
      reverbRoom: reverbRoom ?? this.reverbRoom,
      reverbWarmth: reverbWarmth ?? this.reverbWarmth,
      preampDb: preampDb ?? this.preampDb,
      centerFreqsHz: centerFreqsHz ?? this.centerFreqsHz,
      minGainDb: minGainDb ?? this.minGainDb,
      maxGainDb: maxGainDb ?? this.maxGainDb,
      hasEnvReverb: hasEnvReverb ?? this.hasEnvReverb,
    );
  }

  Map<String, dynamic> toNativeMap(int sessionId) => {
        'sessionId': sessionId,
        'enabled': enabled,
        'eqEnabled': eqEnabled,
        'bandGainsDb': bandGainsDb,
        'bassBoost': bassBoost,
        'virtualizer': virtualizer,
        'reverbMix': reverbMix,
        'reverbRoom': reverbRoom,
        'reverbWarmth': reverbWarmth,
        'preampDb': preampDb,
      };

  String toPrefsJson() => jsonEncode({
        'enabled': enabled,
        'presetId': presetId,
        'eqEnabled': eqEnabled,
        'speed': speed,
        'pitch': pitch,
        'linkSpeedPitch': linkSpeedPitch,
        'bandGainsDb': bandGainsDb,
        'bassBoost': bassBoost,
        'virtualizer': virtualizer,
        'reverbMix': reverbMix,
        'reverbRoom': reverbRoom,
        'reverbWarmth': reverbWarmth,
        'preampDb': preampDb,
      });

  factory AudioFxState.fromPrefsJson(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    final rawBands = (m['bandGainsDb'] as List<dynamic>?)
            ?.map((e) => (e as num).toDouble())
            .toList() ??
        const [0.0, 0.0, 0.0, 0.0, 0.0];
    return AudioFxState(
      enabled: m['enabled'] as bool? ?? false,
      presetId: m['presetId'] as String? ?? 'flat',
      eqEnabled: m['eqEnabled'] as bool? ?? true,
      speed: ((m['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
      pitch: ((m['pitch'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
      linkSpeedPitch: m['linkSpeedPitch'] as bool? ?? true,
      bandGainsDb: rawBands.length == 5 ? rawBands : const [0.0, 0.0, 0.0, 0.0, 0.0],
      bassBoost: ((m['bassBoost'] as num?)?.toInt() ?? 0).clamp(0, 1000),
      virtualizer: ((m['virtualizer'] as num?)?.toInt() ?? 0).clamp(0, 1000),
      reverbMix: ((m['reverbMix'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      reverbRoom: ((m['reverbRoom'] as num?)?.toDouble() ?? 0.45).clamp(0.0, 1.0),
      reverbWarmth: ((m['reverbWarmth'] as num?)?.toDouble() ?? 0.65).clamp(0.0, 1.0),
      preampDb: ((m['preampDb'] as num?)?.toDouble() ?? 0.0).clamp(-6.0, 6.0),
    );
  }
}
