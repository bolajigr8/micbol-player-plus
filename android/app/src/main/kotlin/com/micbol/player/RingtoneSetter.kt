package com.micbol.player

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * "Set as ringtone" (S5, approved by Michael 2026-12-11, D-29). Needs "Modify system settings" (WRITE_SETTINGS), which
 * the person switches on in a phone settings screen — Android never shows a normal permission pop-up for it.
 *
 * Channel "com.micbol.player/ringtone":
 *   canWrite() -> bool                      the switch is on
 *   openSettings() -> null                  opens the "Modify system settings" screen for this app
 *   set({uri, kind: ringtone|notification|alarm}) -> null
 *     errors: no_permission (switch off), not_in_library (a file path — Android 7–9 clips; the phone can only use
 *     files it knows), failed.
 */
class RingtoneSetter(private val context: Context) : MethodChannel.MethodCallHandler {
    private var activity: Activity? = null

    fun attach(screen: Activity) {
        activity = screen
    }

    fun detach(screen: Activity) {
        if (activity === screen) activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canWrite" -> result.success(Settings.System.canWrite(context))
            "openSettings" -> openSettings(result)
            "set" -> set(call, result)
            else -> result.notImplemented()
        }
    }

    private fun openSettings(result: MethodChannel.Result) {
        val intent = Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:" + context.packageName))
        val screen = activity
        try {
            if (screen != null) {
                screen.startActivity(intent)
            } else {
                context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("no_screen", "This phone has no such settings screen", null)
        }
    }

    private fun set(call: MethodCall, result: MethodChannel.Result) {
        val target = call.argument<String>("uri")
        val kind = call.argument<String>("kind") ?: "ringtone"
        if (target.isNullOrEmpty()) {
            result.error("bad_request", "No file", null)
            return
        }
        if (!target.startsWith("content://")) {
            result.error("not_in_library", "Only files the phone knows can be used", null)
            return
        }
        if (!Settings.System.canWrite(context)) {
            result.error("no_permission", "Modify system settings is off", null)
            return
        }
        val type = when (kind) {
            "notification" -> RingtoneManager.TYPE_NOTIFICATION
            "alarm" -> RingtoneManager.TYPE_ALARM
            else -> RingtoneManager.TYPE_RINGTONE
        }
        val uri = Uri.parse(target)
        // Mark it in the phone's list too (works for the app's own saved files; others are skipped quietly).
        try {
            val column = when (type) {
                RingtoneManager.TYPE_NOTIFICATION -> MediaStore.Audio.AudioColumns.IS_NOTIFICATION
                RingtoneManager.TYPE_ALARM -> MediaStore.Audio.AudioColumns.IS_ALARM
                else -> MediaStore.Audio.AudioColumns.IS_RINGTONE
            }
            context.contentResolver.update(uri, ContentValues().apply { put(column, 1) }, null, null)
        } catch (e: Exception) {
            // Not our file: the system setting below is what counts.
        }
        try {
            RingtoneManager.setActualDefaultRingtoneUri(context, type, uri)
            result.success(null)
        } catch (e: SecurityException) {
            result.error("no_permission", e.message, null)
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }
}
