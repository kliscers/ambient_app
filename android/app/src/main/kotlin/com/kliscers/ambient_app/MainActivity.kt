package com.kliscers.ambient_app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.kliscers.ambient_app/audio"
        private const val REQ_POST_NOTIFICATIONS = 2001
    }

    private var audioChannel: MethodChannel? = null
    private var requestedNotificationPermission = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
        audioChannel = channel

        AmbientPlaybackService.mediaActionListener = object : AmbientPlaybackService.MediaActionListener {
            override fun onMediaPlay() {
                channel.invokeMethod("onMediaPlay", null)
            }

            override fun onMediaPause() {
                channel.invokeMethod("onMediaPause", null)
            }

            override fun onMediaStop() {
                channel.invokeMethod("onMediaStop", null)
            }
        }

        channel.setMethodCallHandler { call, result ->
            handleAudioMethod(call, result)
        }
    }

    override fun onDestroy() {
        AmbientPlaybackService.mediaActionListener = null
        audioChannel?.setMethodCallHandler(null)
        audioChannel = null
        super.onDestroy()
    }

    private fun handleAudioMethod(call: MethodCall, result: MethodChannel.Result) {
        val dsp = AmbientPlaybackService.dspEngine
        when (call.method) {
            "start", "resume" -> {
                maybeRequestNotificationPermission()
                applyBinauralMap(call.argument<Map<String, Any?>>("binaural"))
                applyAmbientMap(call.argument<Map<String, Any?>>("ambientVolumes"))
                val master = (call.argument<Number>("masterVolume"))?.toDouble() ?: 0.75
                dsp.setMasterVolume(master)

                val title = call.argument<String>("title") ?: "Ambient App"
                val subtitle = call.argument<String>("subtitle") ?: ""
                val artist = call.argument<String>("artist") ?: "Ambient App"
                AmbientPlaybackService.refreshMetadata(title, subtitle, artist)
                AmbientPlaybackService.startOrResume(applicationContext)
                result.success(null)
            }

            "pause" -> {
                val fadeOutMs = (call.argument<Number>("fadeOutMs"))?.toLong() ?: 200L
                AmbientPlaybackService.pause(fadeOutMs)
                result.success(null)
            }

            "stop" -> {
                val fadeOutMs = (call.argument<Number>("fadeOutMs"))?.toLong() ?: 200L
                AmbientPlaybackService.stop(fadeOutMs)
                result.success(null)
            }

            "fadeOutAndStop" -> {
                val durationMs = (call.argument<Number>("durationMs"))?.toLong() ?: 15000L
                AmbientPlaybackService.stop(durationMs)
                result.success(null)
            }

            "updateBinaural" -> {
                @Suppress("UNCHECKED_CAST")
                applyBinauralMap(call.arguments as? Map<String, Any?>)
                result.success(null)
            }

            "updateAmbientVolume" -> {
                val trackId = call.argument<String>("trackId")
                val volume = (call.argument<Number>("volume"))?.toDouble() ?: 0.0
                if (trackId != null) {
                    dsp.setAmbientVolume(trackId, volume)
                }
                result.success(null)
            }

            "updateMasterVolume" -> {
                val volume = (call.argument<Number>("volume"))?.toDouble() ?: 0.75
                dsp.setMasterVolume(volume)
                result.success(null)
            }

            "updateMediaMetadata" -> {
                val title = call.argument<String>("title") ?: "Ambient App"
                val subtitle = call.argument<String>("subtitle") ?: ""
                val artist = call.argument<String>("artist") ?: "Ambient App"
                AmbientPlaybackService.refreshMetadata(title, subtitle, artist)
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    private fun applyBinauralMap(map: Map<String, Any?>?) {
        if (map == null) return
        val enabled = (map["enabled"] as? Boolean) ?: true
        val carrierHz = (map["carrierHz"] as? Number)?.toDouble() ?: 200.0
        val beatHz = (map["beatHz"] as? Number)?.toDouble() ?: 8.0
        val volume = (map["volume"] as? Number)?.toDouble() ?: 0.35
        AmbientPlaybackService.dspEngine.setBinaural(enabled, carrierHz, beatHz, volume)
    }

    private fun applyAmbientMap(map: Map<String, Any?>?) {
        if (map == null) return
        val parsed = HashMap<String, Double>(map.size)
        for ((key, value) in map) {
            if (value is Number) {
                parsed[key] = value.toDouble()
            }
        }
        AmbientPlaybackService.dspEngine.setAmbientVolumes(parsed)
    }

    private fun maybeRequestNotificationPermission() {
        if (requestedNotificationPermission) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            requestedNotificationPermission = true
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_POST_NOTIFICATIONS)
            }
        }
    }
}
