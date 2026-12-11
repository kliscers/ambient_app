package com.kliscers.ambient_app

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Process
import java.util.Random
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.tanh

/**
 * Sample-accurate 44.1 kHz real-time stereo PCM DSP engine running on a dedicated
 * high-priority Android AudioTrack thread.
 *
 * Synthesizes:
 * - Pure phase-continuous stereo binaural sine tones (strict Left / Right isolation)
 * - All 8 organic stereo ambient & colored noise layers (continuous real-time DSP
 *   with zero loop boundaries, zero external files, and low CPU overhead)
 * - Smooth per-sample parameter slewing, click-free fade-in/fade-out, and audio
 *   focus ducking
 */
class AmbientDspEngine {
    companion object {
        private const val SAMPLE_RATE = 44100
        private const val FRAMES_PER_BUFFER = 1024
        private const val TWO_PI = 2.0 * PI
        private const val PARAM_SLEW = 0.0018 // ~12 ms smoothing time constant

        const val TRACK_STEADY_RAIN = "steady_rain"
        const val TRACK_DISTANT_THUNDER = "distant_thunder"
        const val TRACK_OCEAN_WAVES = "ocean_waves"
        const val TRACK_FOREST_WIND = "forest_wind"
        const val TRACK_FIREPLACE = "crackling_fireplace"
        const val TRACK_WHITE_NOISE = "white_noise"
        const val TRACK_PINK_NOISE = "pink_noise"
        const val TRACK_BROWN_NOISE = "brown_noise"
    }

    // Thread-safe target parameters updated from UI / service thread.
    @Volatile private var targetBinauralEnabled = true
    @Volatile private var targetCarrierHz = 200.0
    @Volatile private var targetBeatHz = 8.0
    @Volatile private var targetBinauralVolume = 0.35
    @Volatile private var targetMasterVolume = 0.75
    @Volatile private var targetDuckMultiplier = 1.0

    private val targetAmbientVolumes = ConcurrentHashMap<String, Double>()

    // Fade-out coordination (used for pause, stop, and sleep timer).
    @Volatile private var isFadingOut = false
    @Volatile private var fadeOutStepPerSample = 0.0
    @Volatile private var onFadeCompleteCallback: (() -> Unit)? = null

    private val running = AtomicBoolean(false)
    private var audioThread: Thread? = null

    val isPlaying: Boolean
        get() = running.get()

    fun setBinaural(enabled: Boolean, carrierHz: Double, beatHz: Double, volume: Double) {
        targetBinauralEnabled = enabled
        targetCarrierHz = carrierHz.coerceIn(100.0, 500.0)
        targetBeatHz = beatHz.coerceIn(0.5, 50.0)
        targetBinauralVolume = volume.coerceIn(0.0, 1.0)
    }

    fun setAmbientVolumes(volumes: Map<String, Double>) {
        val allIds = listOf(
            TRACK_STEADY_RAIN,
            TRACK_DISTANT_THUNDER,
            TRACK_OCEAN_WAVES,
            TRACK_FOREST_WIND,
            TRACK_FIREPLACE,
            TRACK_WHITE_NOISE,
            TRACK_PINK_NOISE,
            TRACK_BROWN_NOISE,
        )
        for (id in allIds) {
            targetAmbientVolumes[id] = (volumes[id] ?: 0.0).coerceIn(0.0, 1.0)
        }
    }

    fun setAmbientVolume(trackId: String, volume: Double) {
        targetAmbientVolumes[trackId] = volume.coerceIn(0.0, 1.0)
    }

    fun setMasterVolume(volume: Double) {
        targetMasterVolume = volume.coerceIn(0.0, 1.0)
    }

    fun setDuckMultiplier(multiplier: Double) {
        targetDuckMultiplier = multiplier.coerceIn(0.0, 1.0)
    }

    @Synchronized
    fun start() {
        isFadingOut = false
        onFadeCompleteCallback = null
        if (running.get()) return

        running.set(true)
        val thread = Thread(::runAudioLoop, "AmbientDspAudioThread")
        thread.isDaemon = true
        audioThread = thread
        thread.start()
    }

    @Synchronized
    fun fadeOutAndStop(durationMs: Long, onComplete: (() -> Unit)? = null) {
        if (!running.get()) {
            onComplete?.invoke()
            return
        }
        val clampedMs = max(durationMs, 30L)
        val totalSamples = (SAMPLE_RATE * clampedMs) / 1000.0
        fadeOutStepPerSample = 1.0 / max(totalSamples, 1.0)
        onFadeCompleteCallback = onComplete
        isFadingOut = true
    }

    @Synchronized
    fun stopImmediate() {
        isFadingOut = false
        onFadeCompleteCallback = null
        running.set(false)
        val thread = audioThread
        audioThread = null
        if (thread != null && thread !== Thread.currentThread()) {
            try {
                thread.join(300)
            } catch (_: InterruptedException) {
            }
        }
    }

    private fun runAudioLoop() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)

        val minBufBytes = AudioTrack.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_OUT_STEREO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        val bufferBytes = max(minBufBytes * 2, FRAMES_PER_BUFFER * 4 * 2)

        val track = try {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(SAMPLE_RATE)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                        .build(),
                )
                .setBufferSizeInBytes(bufferBytes)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()
        } catch (_: Throwable) {
            running.set(false)
            return
        }

        val pcm = ShortArray(FRAMES_PER_BUFFER * 2)

        // Binaural phase & smoothed parameter state.
        var leftPhase = 0.0
        var rightPhase = 0.0
        var curCarrier = targetCarrierHz
        var curBeat = targetBeatHz
        var curBinGain = 0.0
        var curMasterGain = targetMasterVolume
        var curDuck = targetDuckMultiplier
        var envelope = 0.0
        val fadeInStep = 1.0 / (SAMPLE_RATE * 0.22)

        // Smoothed per-layer ambient gains.
        var gRain = 0.0
        var gThunder = 0.0
        var gOcean = 0.0
        var gWind = 0.0
        var gFire = 0.0
        var gWhite = 0.0
        var gPink = 0.0
        var gBrown = 0.0

        // Independent stereo noise generators.
        val whiteL = SoftWhiteNoise(Random(101))
        val whiteR = SoftWhiteNoise(Random(102))
        val pinkL = PinkNoise(Random(201))
        val pinkR = PinkNoise(Random(202))
        val brownL = BrownNoise(Random(301))
        val brownR = BrownNoise(Random(302))

        // Steady rain filters (bandpass body + high mist) & gentle breath LFO.
        val rainBodyL = BiquadFilter.bandPass(SAMPLE_RATE, 780.0, 0.55)
        val rainBodyR = BiquadFilter.bandPass(SAMPLE_RATE, 780.0, 0.55)
        val rainMistL = BiquadFilter.bandPass(SAMPLE_RATE, 3200.0, 0.85)
        val rainMistR = BiquadFilter.bandPass(SAMPLE_RATE, 3200.0, 0.85)
        var rainLfoPhase = 0.0

        // Distant thunder filters & sample-accurate stochastic roll state.
        val thunderFloorL = BiquadFilter.lowPass(SAMPLE_RATE, 110.0, 0.7)
        val thunderFloorR = BiquadFilter.lowPass(SAMPLE_RATE, 110.0, 0.7)
        val thunderRollL = BiquadFilter.lowPass(SAMPLE_RATE, 145.0, 0.9)
        val thunderRollR = BiquadFilter.lowPass(SAMPLE_RATE, 145.0, 0.9)
        val thunderRng = Random(401)
        var thunderCountdown = SAMPLE_RATE * 2 // Initial distant roll after 2 s.
        var thunderEnvSample = 0
        var thunderTotalSamples = 0
        var thunderPeak = 0.7
        var thunderPanL = 0.7
        var thunderPanR = 0.7

        // Ocean waves filters & surf LFO (~9 s period).
        val oceanSwellL = BiquadFilter.lowPass(SAMPLE_RATE, 320.0, 0.7)
        val oceanSwellR = BiquadFilter.lowPass(SAMPLE_RATE, 320.0, 0.7)
        val oceanFoamL = BiquadFilter.bandPass(SAMPLE_RATE, 1350.0, 0.7)
        val oceanFoamR = BiquadFilter.bandPass(SAMPLE_RATE, 1350.0, 0.7)
        var oceanLfoPhase = 0.0

        // Forest wind drifting stereo filters.
        val windFilterL = BiquadFilter.bandPass(SAMPLE_RATE, 340.0, 1.8)
        val windFilterR = BiquadFilter.bandPass(SAMPLE_RATE, 620.0, 2.0)
        var windLfoPhaseL = 0.0
        var windLfoPhaseR = 0.0
        var windCoeffCounter = 0

        // Fireplace hearth low-pass + ember crackle bursts.
        val fireHearthL = BiquadFilter.lowPass(SAMPLE_RATE, 240.0, 0.7)
        val fireHearthR = BiquadFilter.lowPass(SAMPLE_RATE, 240.0, 0.7)
        val fireCrackleL = BiquadFilter.bandPass(SAMPLE_RATE, 2600.0, 2.4)
        val fireCrackleR = BiquadFilter.bandPass(SAMPLE_RATE, 2600.0, 2.4)
        var fireFlickerPhase = 0.0
        val fireRng = Random(501)
        var crackleSamplesLeft = 0
        var cracklePeak = 0.0
        var cracklePanL = 0.5
        var cracklePanR = 0.5
        var crackleCountdown = SAMPLE_RATE / 5

        try {
            track.play()
            while (running.get()) {
                val targetBin = if (targetBinauralEnabled) targetBinauralVolume * 0.28 else 0.0
                val tRain = ambientGainCurve(targetAmbientVolumes[TRACK_STEADY_RAIN] ?: 0.0)
                val tThunder = ambientGainCurve(targetAmbientVolumes[TRACK_DISTANT_THUNDER] ?: 0.0)
                val tOcean = ambientGainCurve(targetAmbientVolumes[TRACK_OCEAN_WAVES] ?: 0.0)
                val tWind = ambientGainCurve(targetAmbientVolumes[TRACK_FOREST_WIND] ?: 0.0)
                val tFire = ambientGainCurve(targetAmbientVolumes[TRACK_FIREPLACE] ?: 0.0)
                val tWhite = ambientGainCurve(targetAmbientVolumes[TRACK_WHITE_NOISE] ?: 0.0)
                val tPink = ambientGainCurve(targetAmbientVolumes[TRACK_PINK_NOISE] ?: 0.0)
                val tBrown = ambientGainCurve(targetAmbientVolumes[TRACK_BROWN_NOISE] ?: 0.0)

                var fadeFinished = false

                for (i in 0 until FRAMES_PER_BUFFER) {
                    // Smooth envelope (fade-in or fade-out).
                    if (isFadingOut) {
                        envelope -= fadeOutStepPerSample
                        if (envelope <= 0.0) {
                            envelope = 0.0
                            fadeFinished = true
                        }
                    } else if (envelope < 1.0) {
                        envelope = min(1.0, envelope + fadeInStep)
                    }

                    // Smooth parameter transitions to avoid clicks or zipper noise.
                    curCarrier += (targetCarrierHz - curCarrier) * PARAM_SLEW
                    curBeat += (targetBeatHz - curBeat) * PARAM_SLEW
                    curBinGain += (targetBin - curBinGain) * PARAM_SLEW
                    curMasterGain += (targetMasterVolume - curMasterGain) * PARAM_SLEW
                    curDuck += (targetDuckMultiplier - curDuck) * PARAM_SLEW

                    gRain += (tRain - gRain) * PARAM_SLEW
                    gThunder += (tThunder - gThunder) * PARAM_SLEW
                    gOcean += (tOcean - gOcean) * PARAM_SLEW
                    gWind += (tWind - gWind) * PARAM_SLEW
                    gFire += (tFire - gFire) * PARAM_SLEW
                    gWhite += (tWhite - gWhite) * PARAM_SLEW
                    gPink += (tPink - gPink) * PARAM_SLEW
                    gBrown += (tBrown - gBrown) * PARAM_SLEW

                    var outL = 0.0
                    var outR = 0.0

                    // 1. Strict Left / Right Stereo Binaural Beats.
                    if (curBinGain > 0.00005) {
                        val leftHz = curCarrier - curBeat * 0.5
                        val rightHz = curCarrier + curBeat * 0.5
                        leftPhase += TWO_PI * leftHz / SAMPLE_RATE
                        rightPhase += TWO_PI * rightHz / SAMPLE_RATE
                        if (leftPhase >= TWO_PI) leftPhase -= TWO_PI
                        if (rightPhase >= TWO_PI) rightPhase -= TWO_PI
                        outL += sin(leftPhase) * curBinGain
                        outR += sin(rightPhase) * curBinGain
                    }

                    // Generate shared stereo noise feeds only when needed by active layers.
                    val needWhite = gWhite > 0.0001 || gRain > 0.0001 || gFire > 0.0001
                    val needPink = gPink > 0.0001 || gRain > 0.0001 || gOcean > 0.0001 || gWind > 0.0001
                    val needBrown = gBrown > 0.0001 || gThunder > 0.0001 || gOcean > 0.0001 || gFire > 0.0001

                    val wL = if (needWhite) whiteL.next() else 0.0
                    val wR = if (needWhite) whiteR.next() else 0.0
                    val pL = if (needPink) pinkL.next() else 0.0
                    val pR = if (needPink) pinkR.next() else 0.0
                    val bL = if (needBrown) brownL.next() else 0.0
                    val bR = if (needBrown) brownR.next() else 0.0

                    // 2. Colored Noise layers.
                    if (gWhite > 0.0001) {
                        outL += wL * gWhite
                        outR += wR * gWhite
                    }
                    if (gPink > 0.0001) {
                        outL += pL * gPink
                        outR += pR * gPink
                    }
                    if (gBrown > 0.0001) {
                        outL += bL * gBrown
                        outR += bR * gBrown
                    }

                    // 3. Steady Rain.
                    if (gRain > 0.0001) {
                        rainLfoPhase += TWO_PI * 0.09 / SAMPLE_RATE
                        if (rainLfoPhase >= TWO_PI) rainLfoPhase -= TWO_PI
                        val bodyMod = 0.95 + 0.08 * sin(rainLfoPhase)
                        val rL = rainBodyL.process(pL) * bodyMod + rainMistL.process(wL) * 0.35
                        val rR = rainBodyR.process(pR) * bodyMod + rainMistR.process(wR) * 0.35
                        outL += rL * gRain
                        outR += rR * gRain
                    }

                    // 4. Distant Thunder (sample-clocked rolling swells — immune to Doze).
                    if (gThunder > 0.0001) {
                        val floorL = thunderFloorL.process(bL) * 0.16
                        val floorR = thunderFloorR.process(bR) * 0.16
                        var rollEnv = 0.0
                        if (thunderEnvSample < thunderTotalSamples) {
                            val progress = thunderEnvSample.toDouble() / max(thunderTotalSamples, 1)
                            rollEnv = when {
                                progress < 0.18 -> (progress / 0.18) * thunderPeak
                                progress < 0.38 -> thunderPeak * (1.0 - 0.55 * ((progress - 0.18) / 0.20))
                                progress < 0.52 -> thunderPeak * (0.45 + 0.22 * ((progress - 0.38) / 0.14))
                                else -> thunderPeak * 0.67 * ((1.0 - progress) / 0.48) * ((1.0 - progress) / 0.48)
                            }
                            thunderEnvSample++
                        } else {
                            thunderCountdown--
                            if (thunderCountdown <= 0) {
                                thunderPeak = 0.55 + thunderRng.nextDouble() * 0.45
                                thunderTotalSamples = ((4.0 + thunderRng.nextDouble() * 3.5) * SAMPLE_RATE).toInt()
                                thunderEnvSample = 0
                                val pan = (thunderRng.nextDouble() * 1.2) - 0.6
                                thunderPanL = 0.7 - pan * 0.4
                                thunderPanR = 0.7 + pan * 0.4
                                thunderCountdown = ((11.0 + thunderRng.nextDouble() * 9.0) * SAMPLE_RATE).toInt()
                            }
                        }
                        val rollL = thunderRollL.process(bL) * rollEnv * thunderPanL
                        val rollR = thunderRollR.process(bR) * rollEnv * thunderPanR
                        outL += (floorL + rollL) * gThunder
                        outR += (floorR + rollR) * gThunder
                    }

                    // 5. Ocean Waves.
                    if (gOcean > 0.0001) {
                        oceanLfoPhase += TWO_PI * 0.11 / SAMPLE_RATE
                        if (oceanLfoPhase >= TWO_PI) oceanLfoPhase -= TWO_PI
                        val wave = sin(oceanLfoPhase)
                        val swellMod = 0.55 + 0.36 * wave
                        val foamMod = 0.24 + 0.20 * sin(oceanLfoPhase - 0.45)
                        val oL = oceanSwellL.process(bL) * swellMod + oceanFoamL.process(pL) * foamMod
                        val oR = oceanSwellR.process(bR) * swellMod + oceanFoamR.process(pR) * foamMod
                        outL += oL * gOcean
                        outR += oR * gOcean
                    }

                    // 6. Forest Wind (drifting bandpass gusts updated every 64 samples).
                    if (gWind > 0.0001) {
                        windLfoPhaseL += TWO_PI * 0.065 / SAMPLE_RATE
                        windLfoPhaseR += TWO_PI * 0.095 / SAMPLE_RATE
                        if (windLfoPhaseL >= TWO_PI) windLfoPhaseL -= TWO_PI
                        if (windLfoPhaseR >= TWO_PI) windLfoPhaseR -= TWO_PI
                        windCoeffCounter++
                        if (windCoeffCounter >= 64) {
                            windCoeffCounter = 0
                            windFilterL.updateBandPass(SAMPLE_RATE, 340.0 + 140.0 * sin(windLfoPhaseL), 1.8)
                            windFilterR.updateBandPass(SAMPLE_RATE, 620.0 + 210.0 * sin(windLfoPhaseR), 2.0)
                        }
                        val w1 = windFilterL.process(pL) * 0.65
                        val w2 = windFilterR.process(pR) * 0.45
                        outL += (w1 * 0.78 + w2 * 0.22) * gWind
                        outR += (w1 * 0.22 + w2 * 0.78) * gWind
                    }

                    // 7. Crackling Fireplace.
                    if (gFire > 0.0001) {
                        fireFlickerPhase += TWO_PI * 0.35 / SAMPLE_RATE
                        if (fireFlickerPhase >= TWO_PI) fireFlickerPhase -= TWO_PI
                        val hearthMod = 0.65 + 0.14 * sin(fireFlickerPhase)
                        val hL = fireHearthL.process(bL) * hearthMod
                        val hR = fireHearthR.process(bR) * hearthMod

                        var crackleAmp = 0.0
                        if (crackleSamplesLeft > 0) {
                            crackleAmp = cracklePeak * (crackleSamplesLeft.toDouble() / 900.0)
                            crackleSamplesLeft--
                        } else {
                            crackleCountdown--
                            if (crackleCountdown <= 0) {
                                crackleCountdown = ((0.12 + fireRng.nextDouble() * 0.42) * SAMPLE_RATE).toInt()
                                if (fireRng.nextDouble() < 0.55) {
                                    crackleSamplesLeft = 750 + fireRng.nextInt(450)
                                    cracklePeak = 0.20 + fireRng.nextDouble() * 0.45
                                    val pan = (fireRng.nextDouble() * 0.9) - 0.45
                                    cracklePanL = 0.5 - pan * 0.5
                                    cracklePanR = 0.5 + pan * 0.5
                                }
                            }
                        }
                        val cL = fireCrackleL.process(wL) * crackleAmp * cracklePanL
                        val cR = fireCrackleR.process(wR) * crackleAmp * cracklePanR
                        outL += (hL + cL) * gFire
                        outR += (hR + cR) * gFire
                    }

                    // Master gain, fade envelope, audio-focus ducking, and soft clip limiter.
                    val masterScale = curMasterGain * envelope * curDuck
                    val finalL = tanh(outL * masterScale)
                    val finalR = tanh(outR * masterScale)

                    pcm[i * 2] = (finalL * 32767.0).toInt().coerceIn(-32768, 32767).toShort()
                    pcm[i * 2 + 1] = (finalR * 32767.0).toInt().coerceIn(-32768, 32767).toShort()
                }

                track.write(pcm, 0, pcm.size)

                if (fadeFinished) {
                    running.set(false)
                    isFadingOut = false
                    val cb = onFadeCompleteCallback
                    onFadeCompleteCallback = null
                    cb?.invoke()
                    break
                }
            }
        } finally {
            try {
                track.pause()
                track.flush()
                track.stop()
                track.release()
            } catch (_: Throwable) {
            }
            running.set(false)
        }
    }

    private fun ambientGainCurve(volume: Double): Double {
        val v = volume.coerceIn(0.0, 1.0)
        return v * v * 0.85
    }
}

private class SoftWhiteNoise(private val rng: Random) {
    private var prev = 0.0
    fun next(): Double {
        val w = rng.nextDouble() * 2.0 - 1.0
        prev += 0.72 * (w - prev)
        return prev * 0.28
    }
}

private class PinkNoise(private val rng: Random) {
    private var b0 = 0.0
    private var b1 = 0.0
    private var b2 = 0.0
    private var b3 = 0.0
    private var b4 = 0.0
    private var b5 = 0.0
    private var b6 = 0.0

    fun next(): Double {
        val white = rng.nextDouble() * 2.0 - 1.0
        b0 = 0.99886 * b0 + white * 0.0555179
        b1 = 0.99332 * b1 + white * 0.0750759
        b2 = 0.96900 * b2 + white * 0.1538520
        b3 = 0.86650 * b3 + white * 0.3104856
        b4 = 0.55000 * b4 + white * 0.5329522
        b5 = -0.7616 * b5 - white * 0.0168980
        val pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
        b6 = white * 0.115926
        return (pink * 0.065).coerceIn(-0.95, 0.95)
    }
}

private class BrownNoise(private val rng: Random) {
    private var lastOut = 0.0
    fun next(): Double {
        val white = rng.nextDouble() * 2.0 - 1.0
        lastOut = (lastOut + 0.02 * white) / 1.02
        return (lastOut * 2.2).coerceIn(-0.95, 0.95)
    }
}

private class BiquadFilter {
    private var b0 = 1.0
    private var b1 = 0.0
    private var b2 = 0.0
    private var a1 = 0.0
    private var a2 = 0.0
    private var x1 = 0.0
    private var x2 = 0.0
    private var y1 = 0.0
    private var y2 = 0.0

    fun process(x: Double): Double {
        val y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1
        x1 = x
        y2 = y1
        y1 = y
        return y
    }

    fun updateLowPass(sampleRate: Int, frequency: Double, q: Double) {
        val freq = frequency.coerceIn(20.0, sampleRate * 0.45)
        val safeQ = q.coerceAtLeast(0.1)
        val omega = 2.0 * PI * freq / sampleRate
        val sn = sin(omega)
        val cs = cos(omega)
        val alpha = sn / (2.0 * safeQ)
        val a0 = 1.0 + alpha
        b0 = ((1.0 - cs) * 0.5) / a0
        b1 = (1.0 - cs) / a0
        b2 = ((1.0 - cs) * 0.5) / a0
        a1 = (-2.0 * cs) / a0
        a2 = (1.0 - alpha) / a0
    }

    fun updateBandPass(sampleRate: Int, frequency: Double, q: Double) {
        val freq = frequency.coerceIn(20.0, sampleRate * 0.45)
        val safeQ = q.coerceAtLeast(0.1)
        val omega = 2.0 * PI * freq / sampleRate
        val sn = sin(omega)
        val cs = cos(omega)
        val alpha = sn / (2.0 * safeQ)
        val a0 = 1.0 + alpha
        b0 = alpha / a0
        b1 = 0.0
        b2 = -alpha / a0
        a1 = (-2.0 * cs) / a0
        a2 = (1.0 - alpha) / a0
    }

    companion object {
        fun lowPass(sampleRate: Int, frequency: Double, q: Double): BiquadFilter {
            return BiquadFilter().apply { updateLowPass(sampleRate, frequency, q) }
        }

        fun bandPass(sampleRate: Int, frequency: Double, q: Double): BiquadFilter {
            return BiquadFilter().apply { updateBandPass(sampleRate, frequency, q) }
        }
    }
}
