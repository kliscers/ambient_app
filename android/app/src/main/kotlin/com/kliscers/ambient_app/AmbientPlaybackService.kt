package com.kliscers.ambient_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

/**
 * Android Foreground Media Service (`mediaPlayback`) keeping binaural & ambient
 * playback alive uninterrupted when the screen turns off or the app is backgrounded.
 *
 * Integrates:
 * - Native `MediaSession` for Bluetooth / wired headphone Play/Pause buttons and lock screen controls
 * - `Notification.MediaStyle` persistent notification with Play/Pause & Stop actions
 * - Partial `WakeLock` held only while playing so Android Doze never stalls audio
 * - `AudioManager` Audio Focus (pauses on calls, ducks on chimes)
 * - `ACTION_AUDIO_BECOMING_NOISY` receiver (pauses automatically if headphones unplug)
 */
class AmbientPlaybackService : Service() {

    interface MediaActionListener {
        fun onMediaPlay()
        fun onMediaPause()
        fun onMediaStop()
    }

    companion object {
        private const val CHANNEL_ID = "ambient_app_playback"
        private const val NOTIFICATION_ID = 1001

        const val ACTION_PLAY = "com.kliscers.ambient_app.ACTION_PLAY"
        const val ACTION_PAUSE = "com.kliscers.ambient_app.ACTION_PAUSE"
        const val ACTION_STOP = "com.kliscers.ambient_app.ACTION_STOP"

        val dspEngine = AmbientDspEngine()

        @Volatile var currentTitle: String = "Ambient App"
        @Volatile var currentSubtitle: String = "Binaural & Ambient Mix"
        @Volatile var currentArtist: String = "Ambient App"
        @Volatile var mediaActionListener: MediaActionListener? = null
        @Volatile private var activeService: AmbientPlaybackService? = null

        fun startOrResume(context: Context) {
            val intent = Intent(context, AmbientPlaybackService::class.java).apply {
                action = ACTION_PLAY
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun pause(fadeOutMs: Long) {
            activeService?.pausePlayback(fadeOutMs = fadeOutMs, notifyFlutter = false)
                ?: dspEngine.fadeOutAndStop(fadeOutMs)
        }

        fun stop(fadeOutMs: Long) {
            activeService?.stopPlayback(fadeOutMs = fadeOutMs, notifyFlutter = false)
                ?: dspEngine.fadeOutAndStop(fadeOutMs)
        }

        fun refreshMetadata(title: String, subtitle: String, artist: String) {
            currentTitle = title
            currentSubtitle = subtitle
            currentArtist = artist
            activeService?.updateMediaSessionAndNotification()
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var audioManager: AudioManager
    private lateinit var notificationManager: NotificationManager
    private var mediaSession: MediaSession? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var focusRequest: AudioFocusRequest? = null
    private var noisyReceiverRegistered = false

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && dspEngine.isPlaying) {
                pausePlayback(fadeOutMs = 100L, notifyFlutter = true)
            }
        }
    }

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            -> {
                if (dspEngine.isPlaying) {
                    pausePlayback(fadeOutMs = 150L, notifyFlutter = true)
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                dspEngine.setDuckMultiplier(0.25)
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                dspEngine.setDuckMultiplier(1.0)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        activeService = this
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        createNotificationChannel()
        initMediaSession()
        initWakeLock()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PAUSE -> pausePlayback(fadeOutMs = 200L, notifyFlutter = true)
            ACTION_STOP -> stopPlayback(fadeOutMs = 200L, notifyFlutter = true)
            ACTION_PLAY, null -> startPlayback(notifyFlutter = false)
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        dspEngine.stopImmediate()
        unregisterNoisyReceiver()
        abandonAudioFocus()
        releaseWakeLock()
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        if (activeService === this) {
            activeService = null
        }
        super.onDestroy()
    }

    private fun startPlayback(notifyFlutter: Boolean) {
        if (!requestAudioFocus()) return

        dspEngine.setDuckMultiplier(1.0)
        dspEngine.start()
        acquireWakeLock()
        registerNoisyReceiver()

        updateMediaSessionState(PlaybackState.STATE_PLAYING)
        promoteToForeground(isPlaying = true)

        if (notifyFlutter) {
            mainHandler.post { mediaActionListener?.onMediaPlay() }
        }
    }

    private fun pausePlayback(fadeOutMs: Long, notifyFlutter: Boolean) {
        dspEngine.fadeOutAndStop(fadeOutMs) {
            mainHandler.post {
                releaseWakeLock()
                unregisterNoisyReceiver()
                updateMediaSessionState(PlaybackState.STATE_PAUSED)
                demoteForegroundButKeepNotification()
            }
        }
        if (notifyFlutter) {
            mainHandler.post { mediaActionListener?.onMediaPause() }
        }
    }

    private fun stopPlayback(fadeOutMs: Long, notifyFlutter: Boolean) {
        dspEngine.fadeOutAndStop(fadeOutMs) {
            mainHandler.post {
                releaseWakeLock()
                unregisterNoisyReceiver()
                abandonAudioFocus()
                updateMediaSessionState(PlaybackState.STATE_STOPPED)
                mediaSession?.isActive = false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
                notificationManager.cancel(NOTIFICATION_ID)
                stopSelf()
            }
        }
        if (notifyFlutter) {
            mainHandler.post { mediaActionListener?.onMediaStop() }
        }
    }

    private fun initMediaSession() {
        val session = MediaSession(this, "AmbientAppMediaSession")
        session.setCallback(object : MediaSession.Callback() {
            override fun onPlay() {
                startPlayback(notifyFlutter = true)
            }

            override fun onPause() {
                pausePlayback(fadeOutMs = 200L, notifyFlutter = true)
            }

            override fun onStop() {
                stopPlayback(fadeOutMs = 200L, notifyFlutter = true)
            }
        })
        session.isActive = true
        mediaSession = session
        updateMediaMetadata()
    }

    private fun updateMediaSessionAndNotification() {
        mainHandler.post {
            updateMediaMetadata()
            val isPlaying = dspEngine.isPlaying
            notificationManager.notify(NOTIFICATION_ID, buildNotification(isPlaying))
        }
    }

    private fun updateMediaMetadata() {
        val metadata = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, currentArtist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, currentSubtitle)
            .build()
        mediaSession?.setMetadata(metadata)
    }

    private fun updateMediaSessionState(state: Int) {
        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_STOP
        val playbackState = PlaybackState.Builder()
            .setActions(actions)
            .setState(state, PlaybackState.PLAYBACK_POSITION_UNKNOWN, if (state == PlaybackState.STATE_PLAYING) 1.0f else 0.0f)
            .build()
        mediaSession?.isActive = state != PlaybackState.STATE_STOPPED
        mediaSession?.setPlaybackState(playbackState)
        updateMediaMetadata()
    }

    private fun promoteToForeground(isPlaying: Boolean) {
        val notification = buildNotification(isPlaying)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun demoteForegroundButKeepNotification() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_DETACH)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(false)
        }
        notificationManager.notify(NOTIFICATION_ID, buildNotification(isPlaying = false))
    }

    private fun buildNotification(isPlaying: Boolean): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentIntent = PendingIntent.getActivity(this, 0, launchIntent, piFlags)

        val toggleIntent = Intent(this, AmbientPlaybackService::class.java).apply {
            action = if (isPlaying) ACTION_PAUSE else ACTION_PLAY
        }
        val togglePi = PendingIntent.getService(this, 1, toggleIntent, piFlags)

        val stopIntent = Intent(this, AmbientPlaybackService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPi = PendingIntent.getService(this, 2, stopIntent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val toggleIcon = if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val toggleLabel = if (isPlaying) "Pause" else "Play"

        builder
            .setContentTitle(currentTitle)
            .setContentText(currentSubtitle)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(contentIntent)
            .setOngoing(isPlaying)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(Notification.Action.Builder(toggleIcon, toggleLabel, togglePi).build())
            .addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopPi).build())

        val token = mediaSession?.sessionToken
        if (token != null) {
            builder.setStyle(
                Notification.MediaStyle()
                    .setMediaSession(token)
                    .setShowActionsInCompactView(0, 1),
            )
        }

        return builder.build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Ambient Playback",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Controls for active binaural beats and ambient soundscapes"
                setShowBadge(false)
            }
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun initWakeLock() {
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "ambient_app:audio_playback",
        ).apply {
            setReferenceCounted(false)
        }
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock?.isHeld == false) {
                // Up to 12 hours continuous overnight playback safety cap.
                wakeLock?.acquire(12L * 60L * 60L * 1000L)
            }
        } catch (_: Throwable) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Throwable) {
        }
    }

    private fun requestAudioFocus(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build(),
                )
                .setOnAudioFocusChangeListener(audioFocusListener)
                .build()
            focusRequest = request
            audioManager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                audioFocusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN,
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(audioFocusListener)
        }
    }

    private fun registerNoisyReceiver() {
        if (noisyReceiverRegistered) return
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(noisyReceiver, filter)
        }
        noisyReceiverRegistered = true
    }

    private fun unregisterNoisyReceiver() {
        if (!noisyReceiverRegistered) return
        try {
            unregisterReceiver(noisyReceiver)
        } catch (_: Throwable) {
        }
        noisyReceiverRegistered = false
    }
}
