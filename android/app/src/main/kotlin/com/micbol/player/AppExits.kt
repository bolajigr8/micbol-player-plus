package com.micbol.player

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build

/**
 * Why Android closed the app the last times (Android 11+), from Android's own record. Read only to SHOW it to the
 * person in Settings → About; nothing is stored or sent (CLAUDE.md rule 7). No file names are in it.
 */
object AppExits {
    fun read(context: Context): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        return try {
            val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            manager.getHistoricalProcessExitReasons(null, 0, 10).map {
                mapOf(
                    "reason" to nameOf(it.reason),
                    "atMs" to it.timestamp,
                    "memoryMb" to (it.rss / 1024),
                    "status" to it.status,
                    "playing" to (it.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_PERCEPTIBLE),
                )
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun nameOf(reason: Int): String = when (reason) {
        ApplicationExitInfo.REASON_CRASH -> "crash"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "crash_native"
        ApplicationExitInfo.REASON_ANR -> "not_responding"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "low_memory"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "battery"
        ApplicationExitInfo.REASON_USER_REQUESTED, ApplicationExitInfo.REASON_USER_STOPPED -> "user"
        ApplicationExitInfo.REASON_SIGNALED -> "killed"
        ApplicationExitInfo.REASON_EXIT_SELF -> "self"
        else -> "other"
    }
}
