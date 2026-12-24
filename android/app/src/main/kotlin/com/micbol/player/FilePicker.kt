package com.micbol.player

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Opens Android's own file picker for audio and video. Needs no permission:
 * the picker gives the app access to exactly the files the person chose.
 * Channel "com.micbol.player/picker": pick({multiple: bool}) -> List<Map> (empty if cancelled);
 * pickSubtitle() -> {name, text} or null (S4: a .srt / .ass / .vtt file for the video, read here as text).
 * pickNotes() -> {name, path, mimeType} or null (D-37: a PDF or text file of notes, copied into the app's cache so
 * the PDF reader can open it; the person's file itself is never changed).
 *
 * Lives as long as the Flutter engine (which outlives the screen while music plays in the background),
 * so the current screen is set by MainActivity with [attach] / [detach].
 */
class FilePicker(private val context: Context) : MethodChannel.MethodCallHandler {
    private var pending: MethodChannel.Result? = null
    private var activity: Activity? = null

    fun attach(screen: Activity) {
        activity = screen
        // A picker opened by an earlier screen can't report back any more: finish it as "nothing chosen".
        pending?.success(emptyList<Any>())
        pending = null
    }

    fun detach(screen: Activity) {
        if (activity === screen) activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(call.argument<Boolean>("multiple") ?: false, result)
            "pickSubtitle" -> pickSubtitle(result)
            "pickNotes" -> pickNotes(result)
            else -> result.notImplemented()
        }
    }

    private fun pick(multiple: Boolean, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "The file picker is already open", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "video/*", "application/ogg"))
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multiple)
        }
        val screen = activity
        if (screen == null) {
            result.error("no_screen", "The app screen is not open", null)
            return
        }
        pending = result
        try {
            screen.startActivityForResult(intent, REQUEST)
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.error("no_picker", "This phone has no file picker", null)
        }
    }

    private fun pickSubtitle(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "The file picker is already open", null)
            return
        }
        // Subtitle files have no reliable type on Android (often "application/octet-stream"): show all files,
        // the Dart side checks the name.
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        val screen = activity
        if (screen == null) {
            result.error("no_screen", "The app screen is not open", null)
            return
        }
        pending = result
        try {
            screen.startActivityForResult(intent, REQUEST_TEXT)
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.error("no_picker", "This phone has no file picker", null)
        }
    }

    private fun pickNotes(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "The file picker is already open", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/pdf", "text/plain", "text/markdown"))
        }
        val screen = activity
        if (screen == null) {
            result.error("no_screen", "The app screen is not open", null)
            return
        }
        pending = result
        try {
            screen.startActivityForResult(intent, REQUEST_NOTES)
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.error("no_picker", "This phone has no file picker", null)
        }
    }

    private fun finishNotes(result: MethodChannel.Result, resultCode: Int, data: Intent?) {
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        val main = Handler(Looper.getMainLooper())
        Thread({
            val answer: Any? = try {
                val name = displayName(uri)
                val type = context.contentResolver.getType(uri) ?: ""
                val folder = java.io.File(context.cacheDir, "notes").apply { mkdirs() }
                folder.listFiles()?.forEach { it.delete() } // only the last chosen file is kept
                val safe = name.replace(Regex("[^A-Za-z0-9._ -]"), "_").take(80).ifBlank { "notes" }
                val copy = java.io.File(folder, safe)
                var size = 0L
                var tooBig = false
                val input = context.contentResolver.openInputStream(uri)
                input?.use { from ->
                    copy.outputStream().use { to ->
                        val chunk = ByteArray(64 * 1024)
                        while (true) {
                            val n = from.read(chunk)
                            if (n < 0) break
                            size += n
                            if (size > MAX_NOTES_BYTES) {
                                tooBig = true
                                break
                            }
                            to.write(chunk, 0, n)
                        }
                    }
                }
                when {
                    input == null -> "unreadable"
                    tooBig -> {
                        copy.delete()
                        "too_big"
                    }
                    else -> mapOf("name" to name, "path" to copy.absolutePath, "mimeType" to type)
                }
            } catch (e: Exception) {
                "unreadable"
            }
            main.post {
                when (answer) {
                    is String -> result.error(answer, "Couldn't read the notes file", null)
                    else -> result.success(answer)
                }
            }
        }, "picker-notes").start()
    }

    private fun finishSubtitle(result: MethodChannel.Result, resultCode: Int, data: Intent?) {
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        val main = Handler(Looper.getMainLooper())
        Thread({
            val answer: Any? = try {
                val name = displayName(uri)
                val input = context.contentResolver.openInputStream(uri)
                val bytes = input?.use { readLimited(it) }
                when {
                    input == null -> "unreadable"
                    bytes == null -> "too_big"
                    else -> mapOf("name" to name, "text" to decode(bytes))
                }
            } catch (e: Exception) {
                "unreadable"
            }
            main.post {
                when (answer) {
                    is String -> result.error(answer, "Couldn't read the subtitle file", null)
                    else -> result.success(answer)
                }
            }
        }, "picker-subtitle").start()
    }

    /** Reads at most [MAX_SUBTITLE_BYTES]; null when the file is bigger (not a subtitle file). */
    private fun readLimited(input: InputStream): ByteArray? {
        val out = ByteArrayOutputStream()
        val chunk = ByteArray(64 * 1024)
        while (true) {
            val n = input.read(chunk)
            if (n < 0) break
            if (out.size() + n > MAX_SUBTITLE_BYTES) return null
            out.write(chunk, 0, n)
        }
        return out.toByteArray()
    }

    private fun displayName(uri: Uri): String {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst() && !c.isNull(0)) return c.getString(0)
        }
        return uri.lastPathSegment ?: "subtitle"
    }

    /** UTF-8 (with or without BOM) first; many older .srt files are Windows-1252. */
    private fun decode(bytes: ByteArray): String {
        val start = if (bytes.size >= 3 && bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()) 3 else 0
        val body = ByteBuffer.wrap(bytes, start, bytes.size - start)
        return try {
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(body)
                .toString()
        } catch (e: CharacterCodingException) {
            String(bytes, Charset.forName("windows-1252"))
        }
    }

    /** Called from MainActivity.onActivityResult. Returns true when the result was ours. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQUEST_NOTES) {
            val waiting = pending ?: return true
            pending = null
            finishNotes(waiting, resultCode, data)
            return true
        }
        if (requestCode == REQUEST_TEXT) {
            val waiting = pending ?: return true
            pending = null
            finishSubtitle(waiting, resultCode, data)
            return true
        }
        if (requestCode != REQUEST) return false
        val result = pending ?: return true
        pending = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(emptyList<Any>())
            return true
        }
        val uris = mutableListOf<Uri>()
        val clip = data.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
        } else {
            data.data?.let { uris.add(it) }
        }
        // Keep read access after a restart, so "Continue listening" can reopen a picked file. Not every
        // provider allows this; then access lasts until the app closes, which is fine for playing now.
        for (uri in uris) {
            try {
                context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (e: SecurityException) {
                // not persistable — ignore
            }
        }
        // Reading lengths can take a moment for big files: do it off the main thread.
        val main = Handler(Looper.getMainLooper())
        Thread({
            val infos = uris.map { MediaInfo.describe(context, it) }
            main.post { result.success(infos) }
        }, "picker-info").start()
        return true
    }

    companion object {
        const val REQUEST = 4711
        const val REQUEST_TEXT = 4712
        const val MAX_SUBTITLE_BYTES = 4 * 1024 * 1024
        const val REQUEST_NOTES = 4713
        const val MAX_NOTES_BYTES = 60L * 1024 * 1024
    }
}
