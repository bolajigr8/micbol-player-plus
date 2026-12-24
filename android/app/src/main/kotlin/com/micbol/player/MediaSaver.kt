package com.micbol.player

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Saves a finished file as a NEW audio file the person can find in other apps.
 * Android 10+: Music/MICBOL Player through MediaStore (no permission needed). The entry is "pending" while it is
 * written and removed again if anything fails, so no half-written file is ever left.
 * Android 7–9: the app's own music folder (no permission). The real choice for old phones is decided later.
 *
 * Channel "com.micbol.player/saver": saveAudio({path, displayName, folder?}) -> {uri, location: "music"|"app_folder"}
 * [folder]: a folder inside MICBOL Player, e.g. "Notes/An enemy called average" (phone test round 4).
 */
class MediaSaver(private val context: Context) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "saveAudio" -> {
                val path = call.argument<String>("path")
                val displayName = call.argument<String>("displayName")
                val folder = cleanFolder(call.argument<String>("folder"))
                if (path.isNullOrEmpty() || displayName.isNullOrEmpty() || !File(path).isFile) {
                    result.error("bad_request", "A finished file and a name are needed", null)
                    return
                }
                Thread({
                    try {
                        val saved = save(File(path), displayName, folder)
                        main.post { result.success(saved) }
                    } catch (e: Exception) {
                        val code = if (isStorageFull(e)) "storage_full" else "save_failed"
                        main.post { result.error(code, e.message, null) }
                    }
                }, "media-saver").start()
            }
            else -> result.notImplemented()
        }
    }

    private class StorageFull : Exception("Not enough free space")

    private fun isStorageFull(e: Throwable): Boolean =
        e is StorageFull || generateSequence(e) { it.cause }.any {
            val m = it.message ?: ""
            m.contains("ENOSPC") || m.contains("No space left")
        }

    /** Only safe folder names ("Notes/My series"); no "..", no odd characters. */
    private fun cleanFolder(folder: String?): String? = folder
        ?.split('/')
        ?.map { it.replace(Regex("[\\\\:*?\"<>|\\x00-\\x1F]"), " ").trim().trim('.') }
        ?.filter { it.isNotEmpty() }
        ?.joinToString("/")
        ?.takeIf { it.isNotEmpty() }

    private fun save(source: File, displayName: String, folder: String?): Map<String, String> {
        // Room for the copy (+ a little for the phone itself)?
        val disk = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            Environment.getExternalStorageDirectory()
        } else {
            context.getExternalFilesDir(null) ?: context.filesDir
        }
        if (StatFs(disk.absolutePath).availableBytes < source.length() + 10L * 1024 * 1024) throw StorageFull()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, if (displayName.endsWith(".mp3", ignoreCase = true)) "audio/mpeg" else "audio/mp4")
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_MUSIC + "/MICBOL Player" + (folder?.let { "/$it" } ?: ""))
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = resolver.insert(collection, values) ?: throw IllegalStateException("Could not create the file")
            try {
                resolver.openOutputStream(uri)?.use { out -> source.inputStream().use { it.copyTo(out) } }
                    ?: throw IllegalStateException("Could not write the file")
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return mapOf("uri" to uri.toString(), "location" to "music")
        }
        val base = File(context.getExternalFilesDir(Environment.DIRECTORY_MUSIC), "MICBOL Player")
        val dir = (if (folder != null) File(base, folder) else base).apply { mkdirs() }
        var target = File(dir, displayName)
        var n = 1
        while (target.exists()) {
            target = File(dir, displayName.replaceAfterLast('.', "").trimEnd('.') + " ($n)." + displayName.substringAfterLast('.', "m4a"))
            n++
        }
        source.copyTo(target)
        return mapOf("uri" to target.absolutePath, "location" to "app_folder")
    }
}
