package com.ascent.ascent_music

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.view.KeyEvent
import android.widget.RemoteViews
import java.io.File
import java.net.URL
import java.util.concurrent.Executors

/**
 * Home-screen widget: current song, cover, play/pause, next and previous.
 * The Dart side pushes the current state over the "ascent/widget" channel;
 * the buttons send standard media-button events to audio_service so they work
 * with the existing media session.
 */
class PlaybackWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_PLAY_PAUSE = "com.ascent.ascent_music.WIDGET_PLAY_PAUSE"
        const val ACTION_NEXT = "com.ascent.ascent_music.WIDGET_NEXT"
        const val ACTION_PREV = "com.ascent.ascent_music.WIDGET_PREV"

        private const val PREFS = "ascent_widget"
        private const val KEY_TITLE = "title"
        private const val KEY_ARTIST = "artist"
        private const val KEY_PLAYING = "playing"
        private const val KEY_ART = "art"

        private val executor = Executors.newSingleThreadExecutor()

        fun update(
            context: Context,
            title: String?,
            artist: String?,
            playing: Boolean,
            artUrl: String?,
        ) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(KEY_TITLE, title ?: "Nothing playing")
                .putString(KEY_ARTIST, artist ?: "")
                .putBoolean(KEY_PLAYING, playing)
                .putString(KEY_ART, artUrl ?: "")
                .apply()
            rebuild(context)
            if (!artUrl.isNullOrBlank()) loadArt(context, artUrl)
        }

        fun clear(context: Context) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(KEY_TITLE, "Nothing playing")
                .putString(KEY_ARTIST, "")
                .putBoolean(KEY_PLAYING, false)
                .putString(KEY_ART, "")
                .apply()
            rebuild(context)
        }

        private fun rebuild(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, PlaybackWidgetProvider::class.java)
            )
            for (id in ids) manager.updateAppWidget(id, build(context))
        }

        private fun build(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val views = RemoteViews(context.packageName, R.layout.ascent_widget)
            views.setTextViewText(
                R.id.widget_title,
                prefs.getString(KEY_TITLE, "Nothing playing") ?: "Nothing playing"
            )
            views.setTextViewText(
                R.id.widget_artist,
                prefs.getString(KEY_ARTIST, "") ?: ""
            )
            val playing = prefs.getBoolean(KEY_PLAYING, false)
            views.setImageViewResource(
                R.id.widget_play,
                if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
            )

            val artUrl = prefs.getString(KEY_ART, "") ?: ""
            val artFile = artFile(context, artUrl)
            if (artUrl.isNotEmpty() && artFile.exists()) {
                val bitmap = BitmapFactory.decodeFile(artFile.path)
                if (bitmap != null) {
                    views.setImageViewBitmap(R.id.widget_art, bitmap)
                } else {
                    views.setImageViewResource(R.id.widget_art, R.drawable.ic_widget_music)
                }
            } else {
                views.setImageViewResource(R.id.widget_art, R.drawable.ic_widget_music)
            }

            views.setOnClickPendingIntent(R.id.widget_root, openApp(context))
            views.setOnClickPendingIntent(
                R.id.widget_play,
                control(context, ACTION_PLAY_PAUSE, 1)
            )
            views.setOnClickPendingIntent(
                R.id.widget_next,
                control(context, ACTION_NEXT, 2)
            )
            views.setOnClickPendingIntent(
                R.id.widget_prev,
                control(context, ACTION_PREV, 3)
            )
            views.setOnClickPendingIntent(
                R.id.widget_art,
                openApp(context)
            )
            return views
        }

        private fun pendingFlags(): Int {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
        }

        private fun openApp(context: Context): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            return PendingIntent.getActivity(context, 0, intent, pendingFlags())
        }

        private fun control(context: Context, action: String, code: Int): PendingIntent {
            val intent = Intent(context, PlaybackWidgetProvider::class.java).apply {
                this.action = action
            }
            return PendingIntent.getBroadcast(context, code, intent, pendingFlags())
        }

        private fun artFile(context: Context, url: String): File {
            val name = if (url.isEmpty()) "widget_cover" else "widget_cover_${url.hashCode()}"
            return File(context.cacheDir, "$name.jpg")
        }

        private fun loadArt(context: Context, url: String) {
            executor.execute {
                try {
                    val target = artFile(context, url)
                    if (target.exists() && target.length() > 0) {
                        rebuild(context)
                        return@execute
                    }
                    val bitmap: Bitmap? = if (url.startsWith("http")) {
                        URL(url).openStream().use { BitmapFactory.decodeStream(it) }
                    } else {
                        BitmapFactory.decodeFile(
                            if (url.startsWith("file://")) Uri.parse(url).path else url
                        )
                    }
                    if (bitmap != null) {
                        val scaled = Bitmap.createScaledBitmap(bitmap, 256, 256, true)
                        target.outputStream().use {
                            scaled.compress(Bitmap.CompressFormat.JPEG, 88, it)
                        }
                        rebuild(context)
                    }
                } catch (_: Exception) {
                }
            }
        }

        private fun sendMediaKey(context: Context, keyCode: Int) {
            try {
                val event = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                    setClassName(
                        context,
                        "com.ryanheise.audioservice.MediaButtonReceiver"
                    )
                    putExtra(
                        Intent.EXTRA_KEY_EVENT,
                        KeyEvent(KeyEvent.ACTION_DOWN, keyCode)
                    )
                }
                context.sendBroadcast(event)
            } catch (_: Exception) {
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, build(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_PLAY_PAUSE -> sendMediaKey(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            ACTION_NEXT -> sendMediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT)
            ACTION_PREV -> sendMediaKey(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS)
        }
    }
}
