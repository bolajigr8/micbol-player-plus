package com.micbol.player

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * One event stream for every long job (export, waveform). Dart filters by "jobId".
 * Event: {"jobId": String, "type": "progress"|"done"|"error"|"cancelled", ...}.
 * Always delivered on the main thread (Flutter requires it).
 */
class JobEvents : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    fun send(jobId: String, type: String, data: Map<String, Any?> = emptyMap()) {
        val event = HashMap<String, Any?>(data)
        event["jobId"] = jobId
        event["type"] = type
        main.post { sink?.success(event) }
    }

    fun progress(jobId: String, fraction: Double) = send(jobId, "progress", mapOf("progress" to fraction))

    fun error(jobId: String, code: String, message: String?) =
        send(jobId, "error", mapOf("code" to code, "message" to (message ?: "")))
}
