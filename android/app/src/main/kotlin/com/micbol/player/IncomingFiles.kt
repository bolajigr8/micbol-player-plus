package com.micbol.player

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.content.Context
import io.flutter.plugin.common.EventChannel

/**
 * "Open with" and "Share to" (S6): files other apps hand to MICBOL Player (file managers, WhatsApp, Telegram …).
 *
 * Event channel "com.micbol.player/incoming": one event per hand-over:
 *   {action: "view" | "send", files: [MediaInfo.describe(...)…]}
 * Hand-overs that arrive before Dart listens (the app was started by them) wait and are sent on listen.
 * Only content:// addresses are taken (Android hands those out with read access for this app).
 */
class IncomingFiles(private val context: Context) : EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private val waiting = mutableListOf<Map<String, Any?>>()

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        val ready = waiting.toList()
        waiting.clear()
        for (event in ready) events?.success(event)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    /** Looks at an intent the app was started with (or got while open). Others are ignored. */
    fun handle(intent: Intent?) {
        if (intent == null) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return // reopened from Recents
        val action = intent.action ?: return
        val uris = when (action) {
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            Intent.ACTION_SEND -> listOfNotNull(stream(intent))
            Intent.ACTION_SEND_MULTIPLE -> streams(intent)
            else -> return
        }.filter { it.scheme == "content" }.take(MAX_FILES)
        if (uris.isEmpty()) return
        val kind = if (action == Intent.ACTION_VIEW) "view" else "send"
        Thread({
            val files = uris.map { MediaInfo.describe(context, it) }
            val event = mapOf("action" to kind, "files" to files)
            main.post {
                val out = sink
                if (out != null) out.success(event) else waiting.add(event)
            }
        }, "incoming-info").start()
    }

    private fun stream(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
        } ?: intent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri

    private fun streams(intent: Intent): List<Uri> {
        val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
        }
        if (!list.isNullOrEmpty()) return list
        val clip = intent.clipData ?: return emptyList()
        return (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
    }

    companion object {
        /** A big shared batch is cut to this many files. */
        const val MAX_FILES = 200
    }
}
