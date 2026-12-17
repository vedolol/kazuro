package com.ascent.ascent_music

import android.content.Context
import android.util.Log
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import java.util.concurrent.Executors
import java.util.concurrent.locks.ReentrantReadWriteLock
import kotlin.concurrent.read
import kotlin.concurrent.write

/** yt-dlp bundled in the app (youtubedl-android ships Python + yt-dlp). */
object YtDlp {
    private const val TAG = "YtDlp"
    private const val PREFS = "ytdlp"
    private const val LAST_UPDATE = "last_update_ms"
    private const val UPDATE_EVERY_MS = 24L * 60 * 60 * 1000

    val runner = Executors.newFixedThreadPool(3)
    val updater = Executors.newSingleThreadExecutor()

    // Lookups share the read lock; updating yt-dlp takes the write lock so it
    // never replaces yt-dlp underneath a running lookup.
    private val lock = ReentrantReadWriteLock()

    @Volatile private var initialized = false

    private fun ensureInit(context: Context) {
        if (initialized) return
        synchronized(this) {
            if (!initialized) {
                YoutubeDL.init(context) // unpacks Python on first run
                initialized = true
            }
        }
    }

    /** Runs yt-dlp with [args]; never throws. */
    fun run(context: Context, args: List<String>): Map<String, Any> = lock.read {
        try {
            ensureInit(context)
            val request = YoutubeDLRequest(emptyList<String>()).addCommands(args)
            val response = YoutubeDL.execute(request)
            mapOf("exitCode" to response.exitCode, "out" to response.out, "err" to response.err)
        } catch (e: Throwable) {
            // youtubedl-android throws on a non-zero exit code
            Log.w(TAG, "yt-dlp failed: ${e.message}")
            mapOf("exitCode" to 1, "out" to "", "err" to (e.message ?: e.toString()))
        }
    }

    /** Updates yt-dlp at most once a day; returns a short status. */
    fun updateIfStale(context: Context): String = lock.write {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val last = prefs.getLong(LAST_UPDATE, 0L)
        if (System.currentTimeMillis() - last < UPDATE_EVERY_MS) return@write "skipped (updated recently)"
        try {
            ensureInit(context)
            val status = YoutubeDL.updateYoutubeDL(context, YoutubeDL.UpdateChannel._STABLE)
            prefs.edit().putLong(LAST_UPDATE, System.currentTimeMillis()).apply()
            "$status (${YoutubeDL.versionName(context) ?: "unknown"})"
        } catch (e: Throwable) {
            Log.w(TAG, "yt-dlp update failed: ${e.message}")
            "failed: ${e.message}"
        }
    }
}
