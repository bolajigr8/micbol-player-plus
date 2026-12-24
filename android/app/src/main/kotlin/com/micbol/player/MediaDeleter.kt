package com.micbol.player

import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentResolver
import android.content.Context
import android.content.IntentSender
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Deletes songs / videos the person chose with ⋮ → Delete (phone test round 1). CLAUDE.md rule 3: only after the
 * person confirmed in the app AND in Android's own question — this class never deletes without Android asking,
 * except files the app saved itself (its clips).
 *
 * Channel "com.micbol.player/deleter":
 *   canDelete() -> bool          false on Android 7–9 (would need an old storage permission — not asked for)
 *   delete({uris: [String]}) -> "deleted" | "cancelled"; errors: "not_supported", "failed", "busy", "no_screen"
 *
 * Android 11+: MediaStore.createDeleteRequest → Android shows "Allow MICBOL Player to delete …?".
 * Android 10: delete → RecoverableSecurityException → its question (one file at a time).
 * Needs no permission. Like [FilePicker], the current screen is handed over by MainActivity.
 */
class MediaDeleter(private val context: Context) : MethodChannel.MethodCallHandler {
    private var activity: Activity? = null
    private var pending: Pending? = null
    private val main = Handler(Looper.getMainLooper())

    private class Pending(val result: MethodChannel.Result, val uris: List<Uri>, val retryAfterApproval: Boolean)

    fun attach(screen: Activity) {
        activity = screen
        pending?.result?.success("cancelled") // a question opened by an earlier screen can't report back any more
        pending = null
    }

    fun detach(screen: Activity) {
        if (activity === screen) activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canDelete" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            "delete" -> delete(call.argument<List<String>>("uris").orEmpty().map(Uri::parse), result)
            else -> result.notImplemented()
        }
    }

    private fun delete(uris: List<Uri>, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.error("not_supported", "Delete needs Android 10 or newer", null)
            return
        }
        val media = uris.filter { it.scheme == ContentResolver.SCHEME_CONTENT && it.authority == MediaStore.AUTHORITY }
        if (media.isEmpty() || media.size != uris.size) {
            result.error("failed", "Only files from the phone's music and video lists can be deleted", null)
            return
        }
        if (pending != null) {
            result.error("busy", "Another delete question is open", null)
            return
        }
        val screen = activity
        if (screen == null) {
            result.error("no_screen", "The app screen is not open", null)
            return
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val request = MediaStore.createDeleteRequest(context.contentResolver, media)
                ask(screen, request.intentSender, Pending(result, media, retryAfterApproval = false))
            } else {
                deleteOnAndroid10(screen, media, result)
            }
        } catch (e: Exception) {
            result.error("failed", "Couldn't delete", null)
        }
    }

    /** Android 10: files the app saved delete at once; others throw a question that is asked, then tried again. */
    private fun deleteOnAndroid10(screen: Activity, uris: List<Uri>, result: MethodChannel.Result) {
        val left = uris.toMutableList()
        while (left.isNotEmpty()) {
            val uri = left.first()
            try {
                context.contentResolver.delete(uri, null, null)
                left.removeAt(0)
            } catch (e: SecurityException) {
                val recoverable = e as? RecoverableSecurityException
                if (recoverable == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.error("failed", "Couldn't delete", null)
                    return
                }
                ask(screen, recoverable.userAction.actionIntent.intentSender, Pending(result, left, retryAfterApproval = true))
                return
            }
        }
        result.success("deleted")
    }

    private fun ask(screen: Activity, sender: IntentSender, waiting: Pending) {
        pending = waiting
        try {
            screen.startIntentSenderForResult(sender, REQUEST, null, 0, 0, 0)
        } catch (e: Exception) {
            pending = null
            waiting.result.error("failed", "Couldn't ask Android", null)
        }
    }

    /** Called by MainActivity. True when the result was ours. */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST) return false
        val waiting = pending ?: return true
        pending = null
        if (resultCode != Activity.RESULT_OK) {
            waiting.result.success("cancelled")
            return true
        }
        if (!waiting.retryAfterApproval) {
            waiting.result.success("deleted") // Android 11+ deleted them itself
            return true
        }
        // Android 10: approved → delete again (and ask for the next one if needed).
        val screen = activity
        main.post {
            if (screen == null) waiting.result.success("cancelled") else deleteOnAndroid10(screen, waiting.uris, waiting.result)
        }
        return true
    }

    companion object {
        /** Must differ from the other request codes (FilePicker 4711, 4712): the picker would take the answer. */
        private const val REQUEST = 4721
    }
}
