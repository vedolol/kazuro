package com.ascent.ascent_music

import android.content.Context
import android.content.Intent
import android.database.ContentObserver
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity (instead of FlutterActivity) lets audio_service keep
// playback and the media notification tied to this activity's engine.
class MainActivity : AudioServiceActivity() {
    private var volumeObserver: ContentObserver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val context: Context = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/ytdlp").setMethodCallHandler { call, result ->
            when (call.method) {
                "run" -> {
                    val args = call.argument<List<String>>("args") ?: emptyList()
                    YtDlp.runner.execute {
                        val response = YtDlp.run(context, args)
                        runOnUiThread { result.success(response) }
                    }
                }
                "update" -> YtDlp.updater.execute {
                    val status = YtDlp.updateIfStale(context)
                    runOnUiThread { result.success(status) }
                }
                else -> result.notImplemented()
            }
        }
        // Android's share sheet, for sharing song links
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/share").setMethodCallHandler { call, result ->
            if (call.method == "text") {
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                    call.argument<String>("subject")?.let { putExtra(Intent.EXTRA_SUBJECT, it) }
                }
                startActivity(Intent.createChooser(send, null))
                result.success(null)
            } else {
                result.notImplemented()
            }
        }

        // In-app updates: opens the system installer for a downloaded APK.
        // Android asks the user once to allow installs from this app.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/update").setMethodCallHandler { call, result ->
            if (call.method != "installApk") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val file = java.io.File(call.argument<String>("path") ?: "")
                val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.updates", file)
                val install = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                    // First time: the setting to allow installs from this app
                    startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        android.net.Uri.parse("package:$packageName")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success("permission")
                } else {
                    startActivity(install)
                    result.success("started")
                }
            } catch (e: Exception) {
                result.error("install", e.message, null)
            }
        }

        // Home-screen widget: current song and its playback state.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/widget").setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    PlaybackWidgetProvider.update(
                        context,
                        call.argument<String>("title"),
                        call.argument<String>("artist"),
                        call.argument<Boolean>("playing") ?: false,
                        call.argument<String>("artUrl"),
                    )
                    result.success(null)
                }
                "clear" -> {
                    PlaybackWidgetProvider.clear(context)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Device identity and the system media volume used by Connect.
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val deviceChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/device")
        fun mediaVolume(): Double {
            val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            return audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max
        }
        deviceChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "name" -> result.success(Build.MODEL)
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    if (url.startsWith("https://") || url.startsWith("http://")) {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)))
                        } catch (_: Exception) {}
                    }
                    result.success(null)
                }
                "getVolume" -> result.success(mediaVolume())
                "setVolume" -> {
                    val volume = (call.argument<Number>("volume")?.toDouble() ?: mediaVolume()).coerceIn(0.0, 1.0)
                    val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    audio.setStreamVolume(AudioManager.STREAM_MUSIC, (volume * max).toInt(), 0)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        var lastVolume = mediaVolume()
        volumeObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                val volume = mediaVolume()
                if (volume != lastVolume) {
                    lastVolume = volume
                    deviceChannel.invokeMethod("volumeChanged", volume)
                }
            }
        }.also { contentResolver.registerContentObserver(android.provider.Settings.System.CONTENT_URI, true, it) }
    }

    override fun onDestroy() {
        volumeObserver?.let { contentResolver.unregisterContentObserver(it) }
        volumeObserver = null
        super.onDestroy()
    }
}
