package com.micbol.player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * While a file is being saved: a "Saving…" notification, so Android lets the work go on when the app is minimised
 * (phone test round 3: saving stopped in the background). Android 15+: type "mediaProcessing"; Android 14: "dataSync".
 * Started only from the Save button (the app is on screen then) and stopped when the file is in Music.
 * Also used while Notes to audio makes an audio (D-37: kind "voice") and while the reading voice is downloaded (kind
 * "download", type "dataSync" — phone test round 4: the download stopped when minimised). Holds a light wake lock so
 * the work goes on with the screen off.
 */
class SaveService : Service() {
    private var wake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        wake?.let { if (it.isHeld) it.release() }
        wake = null
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: ""
        val type = when {
            Build.VERSION.SDK_INT >= 34 && (kind == "download" || kind == "fetch") -> ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            Build.VERSION.SDK_INT >= 35 -> ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING
            Build.VERSION.SDK_INT >= 34 -> ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            else -> 0
        }
        try {
            val notification = savingNotification(this, title, -1)
            if (Build.VERSION.SDK_INT >= 29) startForeground(NOTIFICATION_ID, notification, type)
            else startForeground(NOTIFICATION_ID, notification)
            if (wake == null) {
                wake = getSystemService(PowerManager::class.java)
                    ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "micbol:saving")
                    ?.apply { acquire(6 * 60 * 60 * 1000L) }
            }
        } catch (e: Exception) {
            // Android refused (e.g. the app was already in the background): the save still runs while it can.
            Log.w("SaveService", "startForeground refused: ${e.javaClass.simpleName} ${e.message}")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    /** Android 15: the time allowed for media work is over (6 hours a day). */
    override fun onTimeout(startId: Int, fgsType: Int) {
        Log.w("SaveService", "time is up")
        stopSelf()
    }

    companion object {
        const val NOTIFICATION_ID = 4802
        private const val DONE_ID = 4803
        private const val CHANNEL = "com.micbol.player.saving"
        private const val EXTRA_TITLE = "title"

        /** "voice" while Notes to audio makes an audio, "download" while the voice is downloaded, "fetch" while the
         *  Plus downloader gets a video (D-40), else a save. */
        @Volatile
        private var kind = "save"

        fun channel(context: Context) {
            if (Build.VERSION.SDK_INT < 26) return
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Saving files", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Shows while a cut is saved, and when it is ready"
                    setShowBadge(false)
                },
            )
        }

        private fun openApp(context: Context): PendingIntent {
            val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            intent.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            return PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }

        /** [percent] < 0: not known yet. */
        fun savingNotification(context: Context, title: String, percent: Int): Notification =
            NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_player)
                .setContentTitle(
                    when (kind) {
                        "voice" -> "Making your audio…"
                        "download" -> "Getting the reading voice…"
                        "fetch" -> "Downloading…"
                        else -> "Saving your file…"
                    },
                )
                .setContentText(if (percent >= 0) "$title · $percent%" else title)
                .setProgress(100, percent.coerceAtLeast(0), percent < 0)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
                .setContentIntent(openApp(context))
                .build()

        fun start(context: Context, title: String, workKind: String = "save") {
            kind = workKind
            channel(context)
            NotificationManagerCompat.from(context).cancel(DONE_ID)
            ContextCompat.startForegroundService(
                context,
                Intent(context, SaveService::class.java).putExtra(EXTRA_TITLE, title),
            )
        }

        fun progress(context: Context, title: String, percent: Int) {
            try {
                NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, savingNotification(context, title, percent))
            } catch (_: SecurityException) {
                // Notifications are switched off: the save goes on without the bar.
            }
        }

        /** [result]: "saved" (a "Ready" notification stays), anything else just removes the notification. */
        fun stop(context: Context, title: String, result: String) {
            context.stopService(Intent(context, SaveService::class.java))
            val manager = NotificationManagerCompat.from(context)
            manager.cancel(NOTIFICATION_ID)
            if (result != "saved" && result != "failed") return
            val done = NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_player)
                .setContentTitle(
                    when {
                        result == "saved" && kind == "voice" -> "Your audio is ready: $title"
                        result == "saved" && kind == "download" -> "The reading voice is ready"
                        result == "saved" && kind == "fetch" -> "Downloaded: $title"
                        result == "saved" -> "Saved: $title"
                        kind == "voice" -> "Couldn't make $title"
                        kind == "download" -> "Couldn't get the reading voice"
                        kind == "fetch" -> "Couldn't download $title"
                        else -> "Couldn't save $title"
                    },
                )
                .setContentText(
                    when {
                        result == "saved" && kind == "download" -> "You can turn your notes into audio now"
                        result == "saved" && kind == "fetch" -> "In MICBOL Player › Downloads"
                        result == "saved" -> "In Music › MICBOL Player"
                        kind == "download" -> "Open the app — it goes on where it stopped"
                        else -> "Open the app to try again"
                    },
                )
                .setAutoCancel(true)
                .setContentIntent(openApp(context))
                .build()
            try {
                manager.notify(DONE_ID, done)
            } catch (_: SecurityException) {
            }
        }
    }
}

/** Dart side: lib/core/platform/save_work_channel.dart. */
class SaveWork(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val title = call.argument<String>("title") ?: ""
        try {
            when (call.method) {
                "start" -> SaveService.start(context, title, call.argument<String>("kind") ?: "save")
                "progress" -> SaveService.progress(context, title, call.argument<Int>("percent") ?: -1)
                "stop" -> SaveService.stop(context, title, call.argument<String>("result") ?: "")
                else -> return result.notImplemented()
            }
            result.success(null)
        } catch (e: Exception) {
            // Never stop a save because of the notification.
            result.success(null)
        }
    }
}
