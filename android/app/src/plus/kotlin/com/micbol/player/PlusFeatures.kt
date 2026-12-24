package com.micbol.player

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * MICBOL Player Plus (D-40): the video downloader. Only in the "plus" edition — the Google Play edition has an empty
 * PlusFeatures (android/app/src/play/kotlin/…).
 *
 * Channels: "com.micbol.player/downloader" (Downloader.kt) and the event channel "com.micbol.player/shared_links":
 * text another app shares ("Share → MICBOL Player Plus" in YouTube, Facebook, TikTok …) as {text: "..."}.
 */
object PlusFeatures {
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private val waiting = mutableListOf<String>()

    fun register(messenger: BinaryMessenger, context: Context, events: JobEvents) {
        MethodChannel(messenger, "${MainActivity.PREFIX}/downloader").setMethodCallHandler(Downloader(context, events))
        EventChannel(messenger, "${MainActivity.PREFIX}/shared_links").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
                val ready = waiting.toList()
                waiting.clear()
                for (text in ready) events?.success(mapOf("text" to text))
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
    }

    /** A shared link (text/plain) → the downloader. Files (content://) go on to IncomingFiles as before. */
    fun handleIntent(intent: Intent?): Boolean {
        if (intent == null || intent.action != Intent.ACTION_SEND) return false
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        if (intent.type?.startsWith("text/") != true) return false
        val text = (intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() ?: "") +
            (intent.getStringExtra(Intent.EXTRA_SUBJECT)?.let { "\n$it" } ?: "")
        if (text.isBlank()) return false
        main.post {
            val out = sink
            if (out != null) out.success(mapOf("text" to text)) else waiting.add(text)
        }
        return true
    }
}
