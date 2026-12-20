package com.cadence.music.cadence

import android.media.audiofx.BassBoost
import android.media.audiofx.EnvironmentalReverb
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.PresetReverb
import android.media.audiofx.Virtualizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/**
 * Zero-bloat native Android Audio Effect DSP engine attached directly to
 * ExoPlayer's live audioSessionId.
 *
 * Key audio-engineering safeguards:
 *  - Per-effect isolation: one unsupported HAL effect never breaks the others.
 *  - Graceful fallback from EnvironmentalReverb -> PresetReverb on OEM ROMs.
 *  - Warm HF decay rolloff on reverb so Slowed + Reverb sounds lush, not metallic.
 *  - Headroom/gain compensation via LoudnessEnhancer to avoid clipping on bass boosts.
 *  - Deterministic native release() on session change & detach (zero HAL leaks).
 */
class AudioFxEngine : MethodChannel.MethodCallHandler {

    companion object {
        const val METHOD_CHANNEL = "com.cadence.music/audiofx"
    }

    private var channel: MethodChannel? = null
    private var currentSessionId: Int = 0

    private var equalizer: Equalizer? = null
    private var bassBoost: BassBoost? = null
    private var virtualizer: Virtualizer? = null
    private var envReverb: EnvironmentalReverb? = null
    private var presetReverb: PresetReverb? = null
    private var loudness: LoudnessEnhancer? = null

    private var lastState: Map<String, Any?>? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        releaseEffects()
        currentSessionId = 0
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "attachSession" -> {
                val sessionId = call.argument<Int>("sessionId") ?: 0
                if (sessionId > 0 && sessionId != currentSessionId) {
                    bindSession(sessionId)
                    lastState?.let { applyState(it) }
                }
                result.success(buildCapabilities())
            }

            "getCapabilities" -> {
                result.success(buildCapabilities())
            }

            "applyState" -> {
                @Suppress("UNCHECKED_CAST")
                val state = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                lastState = state
                val sessionId = (state["sessionId"] as? Number)?.toInt() ?: currentSessionId
                if (sessionId > 0 && sessionId != currentSessionId) {
                    bindSession(sessionId)
                }
                applyState(state)
                result.success(true)
            }

            "reset" -> {
                lastState = null
                resetEffectsToFlat()
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun bindSession(sessionId: Int) {
        releaseEffects()
        currentSessionId = sessionId

        equalizer = runCatching {
            Equalizer(0, sessionId).apply { enabled = false }
        }.getOrNull()

        bassBoost = runCatching {
            BassBoost(0, sessionId).apply { enabled = false }
        }.getOrNull()

        virtualizer = runCatching {
            Virtualizer(0, sessionId).apply { enabled = false }
        }.getOrNull()

        // Try lush EnvironmentalReverb first; fall back to PresetReverb on restricted HALs.
        envReverb = runCatching {
            EnvironmentalReverb(0, sessionId).apply { enabled = false }
        }.getOrNull()
        if (envReverb == null) {
            presetReverb = runCatching {
                PresetReverb(0, sessionId).apply { enabled = false }
            }.getOrNull()
        }

        loudness = runCatching {
            LoudnessEnhancer(sessionId).apply { enabled = false }
        }.getOrNull()
    }

    private fun releaseEffects() {
        runCatching { equalizer?.release() }
        runCatching { bassBoost?.release() }
        runCatching { virtualizer?.release() }
        runCatching { envReverb?.release() }
        runCatching { presetReverb?.release() }
        runCatching { loudness?.release() }
        equalizer = null
        bassBoost = null
        virtualizer = null
        envReverb = null
        presetReverb = null
        loudness = null
    }

    private fun buildCapabilities(): Map<String, Any?> {
        val eq = equalizer
        val bandCount = runCatching { eq?.numberOfBands?.toInt() ?: 5 }.getOrDefault(5)
        val range = runCatching { eq?.bandLevelRange }.getOrNull()
        val minDb = ((range?.getOrNull(0) ?: -1500) / 100.0)
        val maxDb = ((range?.getOrNull(1) ?: 1500) / 100.0)
        val centerFreqs = if (eq != null) {
            (0 until bandCount).map { i ->
                runCatching { eq.getCenterFreq(i.toShort()) / 1000 }.getOrDefault(defaultFreqHz(i))
            }
        } else {
            listOf(60, 230, 910, 3600, 14000)
        }

        return mapOf(
            "sessionId" to currentSessionId,
            "bandCount" to bandCount,
            "centerFreqsHz" to centerFreqs,
            "minGainDb" to minDb,
            "maxGainDb" to maxDb,
            "hasEq" to (eq != null),
            "hasBassBoost" to (bassBoost != null),
            "hasVirtualizer" to (virtualizer != null),
            "hasReverb" to (envReverb != null || presetReverb != null),
            "hasEnvReverb" to (envReverb != null),
            "hasLoudness" to (loudness != null),
        )
    }

    private fun applyState(state: Map<String, Any?>) {
        val masterEnabled = state["enabled"] as? Boolean ?: false
        if (!masterEnabled) {
            resetEffectsToFlat()
            return
        }

        // 1. Equalizer (accepts normalized 5-band gains in dB and maps smoothly to device bands)
        equalizer?.let { eq ->
            runCatching {
                val eqEnabled = state["eqEnabled"] as? Boolean ?: true
                eq.enabled = eqEnabled
                if (eqEnabled) {
                    val rawGains = (state["bandGainsDb"] as? List<*>)
                        ?.mapNotNull { (it as? Number)?.toDouble() }
                        ?: emptyList()
                    val bandCount = eq.numberOfBands.toInt()
                    val range = eq.bandLevelRange
                    val minMb = range[0].toInt()
                    val maxMb = range[1].toInt()

                    for (i in 0 until bandCount) {
                        val db = sampleGain(rawGains, i, bandCount)
                        val mb = (db * 100.0).roundToInt().coerceIn(minMb, maxMb)
                        eq.setBandLevel(i.toShort(), mb.toShort())
                    }
                }
            }
        }

        // 2. Bass Boost (0..1000)
        bassBoost?.let { bb ->
            runCatching {
                val strength = ((state["bassBoost"] as? Number)?.toInt() ?: 0).coerceIn(0, 1000)
                bb.enabled = strength > 0
                if (strength > 0 && bb.strengthSupported) {
                    bb.setStrength(strength.toShort())
                }
            }
        }

        // 3. Stereo Virtualizer / Spatial Width (0..1000)
        virtualizer?.let { virt ->
            runCatching {
                val strength = ((state["virtualizer"] as? Number)?.toInt() ?: 0).coerceIn(0, 1000)
                virt.enabled = strength > 0
                if (strength > 0 && virt.strengthSupported) {
                    virt.setStrength(strength.toShort())
                }
            }
        }

        // 4. Reverb (warm hall tuning — high-cut decay prevents metallic shimmer)
        val reverbMix = ((state["reverbMix"] as? Number)?.toDouble() ?: 0.0).coerceIn(0.0, 1.0)
        val reverbRoom = ((state["reverbRoom"] as? Number)?.toDouble() ?: 0.65).coerceIn(0.0, 1.0)
        val reverbWarmth = ((state["reverbWarmth"] as? Number)?.toDouble() ?: 0.72).coerceIn(0.0, 1.0)

        envReverb?.let { rev ->
            runCatching {
                val active = reverbMix > 0.02
                rev.enabled = active
                if (active) {
                    // Decay time: 500ms (tight room) -> 5600ms (huge slowed+reverb hall)
                    val decayMs = (500 + reverbRoom * 5100).roundToInt().coerceIn(100, 7000)
                    // HF decay ratio: lower = warmer, darker tail (avoids tinny hiss)
                    val decayHfRatio = (1000 - reverbWarmth * 720).roundToInt().coerceIn(100, 1000)
                    // Room HF level (mB): rolls off harsh highs inside the reverb chamber
                    val roomHfLevel = (-(reverbWarmth * 2600)).roundToInt().coerceIn(-9000, 0)
                    // Early reflection level
                    val reflectionsLevel = (-2400 + reverbMix * 1600).roundToInt().coerceIn(-9000, 1000)
                    // Wet reverb tail level
                    val reverbLevel = (-2600 + reverbMix * 2400).roundToInt().coerceIn(-9000, 2000)

                    rev.roomLevel = (-400).toShort()
                    rev.roomHFLevel = roomHfLevel.toShort()
                    rev.decayTime = decayMs
                    rev.decayHFRatio = decayHfRatio.toShort()
                    rev.reflectionsLevel = reflectionsLevel.toShort()
                    rev.reflectionsDelay = (18 + reverbRoom * 55).roundToInt().coerceIn(0, 300)
                    rev.reverbLevel = reverbLevel.toShort()
                    rev.reverbDelay = (12 + reverbRoom * 42).roundToInt().coerceIn(0, 100)
                    rev.diffusion = (780 + reverbRoom * 200).roundToInt().coerceIn(0, 1000).toShort()
                    rev.density = (820 + reverbWarmth * 160).roundToInt().coerceIn(0, 1000).toShort()
                }
            }
        } ?: presetReverb?.let { pr ->
            runCatching {
                val active = reverbMix > 0.02
                pr.enabled = active
                if (active) {
                    pr.preset = when {
                        reverbRoom >= 0.78 -> PresetReverb.PRESET_LARGEHALL
                        reverbRoom >= 0.55 -> PresetReverb.PRESET_MEDIUMHALL
                        reverbRoom >= 0.35 -> PresetReverb.PRESET_PLATE
                        else -> PresetReverb.PRESET_SMALLROOM
                    }
                }
            }
        }

        // 5. Loudness / Preamp headroom (-6..+6 dB converted to mB)
        loudness?.let { le ->
            runCatching {
                val preampDb = ((state["preampDb"] as? Number)?.toDouble() ?: 0.0).coerceIn(-6.0, 6.0)
                le.enabled = preampDb != 0.0
                if (preampDb != 0.0) {
                    le.setTargetGain((preampDb * 100.0).roundToInt())
                }
            }
        }
    }

    private fun resetEffectsToFlat() {
        runCatching {
            equalizer?.let { eq ->
                for (i in 0 until eq.numberOfBands) {
                    eq.setBandLevel(i.toShort(), 0)
                }
                eq.enabled = false
            }
        }
        runCatching { bassBoost?.enabled = false }
        runCatching { virtualizer?.enabled = false }
        runCatching { envReverb?.enabled = false }
        runCatching { presetReverb?.enabled = false }
        runCatching { loudness?.enabled = false }
    }

    private fun sampleGain(gains: List<Double>, index: Int, bandCount: Int): Double {
        if (gains.isEmpty()) return 0.0
        if (gains.size == bandCount) return gains[index]
        if (bandCount <= 1) return gains.first()
        val pos = index.toDouble() / (bandCount - 1) * (gains.size - 1)
        val lo = pos.toInt().coerceIn(0, gains.lastIndex)
        val hi = (lo + 1).coerceIn(0, gains.lastIndex)
        val t = pos - lo
        return gains[lo] * (1.0 - t) + gains[hi] * t
    }

    private fun defaultFreqHz(index: Int): Int = when (index) {
        0 -> 60
        1 -> 230
        2 -> 910
        3 -> 3600
        else -> 14000
    }
}
