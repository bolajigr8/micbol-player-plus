package com.micbol.player

import android.content.ContentUris
import android.content.Context
import android.database.ContentObserver
import android.database.Cursor
import android.graphics.Bitmap
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Size
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

/**
 * Reads the phone's audio and video list from Android's MediaStore (read-only: this class never changes a file),
 * makes small thumbnails, and tells Dart when the list changes.
 *
 * Methods: sdkInt → Int · scan {kind: audio|video} → List<Map> · thumbnail {uri, size} → ByteArray? (JPEG).
 * Errors come back as codes ("no_access", "scan_failed"), never as a crash.
 */
class MediaLibrary(private val context: Context) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private val scanPool = Executors.newSingleThreadExecutor()
    private val thumbPool = Executors.newFixedThreadPool(3)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "sdkInt" -> result.success(Build.VERSION.SDK_INT)
            "scan" -> {
                val video = call.argument<String>("kind") == "video"
                scanPool.execute {
                    try {
                        val items = scan(video)
                        main.post { result.success(items) }
                    } catch (e: SecurityException) {
                        main.post { result.error("no_access", "Permission not given", null) }
                    } catch (e: Exception) {
                        main.post { result.error("scan_failed", e.javaClass.simpleName, null) }
                    }
                }
            }
            "thumbnail" -> {
                val uri = Uri.parse(call.argument<String>("uri") ?: "")
                val size = call.argument<Int>("size") ?: 160
                thumbPool.execute {
                    val bytes = try { thumbnail(uri, size) } catch (e: Exception) { null }
                    main.post { result.success(bytes) }
                }
            }
            else -> result.notImplemented()
        }
    }

    // ---- Scan ------------------------------------------------------------------------------------------------

    /**
     * Android sorts files by the end of their name, so sound saved as "talk.mp3.mpeg" is in its VIDEO list. Files there
     * without a picture size are opened once to look: no picture inside → they belong to the music list.
     */
    private fun scan(video: Boolean): List<Map<String, Any?>> {
        val (sound, pictures) = query(true).partition { isSoundOnly(it) }
        if (video) return pictures
        return query(false) + sound.map { asAudio(it) }
    }

    private class Look(val soundOnly: Boolean, val durationMs: Long?)

    /** Files already looked at (id + size), so a rescan stays fast. Only used on the scan thread. */
    private val looked = HashMap<String, Look>()

    private fun lookKey(item: Map<String, Any?>) = "${item["uri"]}|${item["sizeBytes"]}"

    private fun isSoundOnly(item: Map<String, Any?>): Boolean {
        if (((item["width"] as? Long) ?: 0L) > 0 && ((item["height"] as? Long) ?: 0L) > 0) return false
        return looked.getOrPut(lookKey(item)) {
            val extractor = MediaExtractor()
            try {
                extractor.setDataSource(context, Uri.parse(item["uri"] as String), null)
                val formats = (0 until extractor.trackCount).map { extractor.getTrackFormat(it) }
                fun has(kind: String) = formats.any { it.getString(MediaFormat.KEY_MIME)?.startsWith(kind) == true }
                val sound = formats.firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
                val us = sound?.takeIf { it.containsKey(MediaFormat.KEY_DURATION) }?.getLong(MediaFormat.KEY_DURATION)
                Look(!has("video/") && sound != null, us?.div(1000))
            } catch (e: Exception) {
                Look(false, null) // can't be opened here: leave it where Android put it
            } finally {
                extractor.release()
            }
        }.soundOnly
    }

    private fun asAudio(item: Map<String, Any?>): Map<String, Any?> {
        val title = (item["title"] as? String)?.replace(Regex("\\.(mp3|m4a|aac|ogg|opus|wav|mpeg|mpg|mpga)$", RegexOption.IGNORE_CASE), "")
        return item + mapOf(
            "title" to title,
            "mimeType" to "audio/mpeg",
            "durationMs" to (item["durationMs"] ?: looked[lookKey(item)]?.durationMs),
            "width" to null,
            "height" to null,
        )
    }

    private fun query(video: Boolean): List<Map<String, Any?>> {
        val collection = if (video) {
            if (Build.VERSION.SDK_INT >= 29) MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
            else MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            if (Build.VERSION.SDK_INT >= 29) MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
            else MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }
        val columns = mutableListOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.TITLE,
            MediaStore.MediaColumns.SIZE,
            MediaStore.MediaColumns.DATE_ADDED,
            MediaStore.MediaColumns.MIME_TYPE,
            DURATION,
        )
        @Suppress("DEPRECATION")
        columns += if (Build.VERSION.SDK_INT >= 29) MediaStore.MediaColumns.RELATIVE_PATH else MediaStore.MediaColumns.DATA
        if (video) {
            columns += MediaStore.Video.Media.WIDTH
            columns += MediaStore.Video.Media.HEIGHT
        } else {
            columns += MediaStore.Audio.Media.ARTIST
            columns += MediaStore.Audio.Media.ALBUM
            columns += MediaStore.Audio.Media.ALBUM_ID
        }
        // Ringtones, alarms and notification sounds are not "your music".
        val selection = if (video) null else
            "${MediaStore.Audio.Media.IS_RINGTONE} = 0 AND ${MediaStore.Audio.Media.IS_ALARM} = 0 AND " +
                "${MediaStore.Audio.Media.IS_NOTIFICATION} = 0"

        val out = ArrayList<Map<String, Any?>>()
        context.contentResolver.query(collection, columns.toTypedArray(), selection, null, null)?.use { c ->
            val id = c.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            while (c.moveToNext()) {
                val rowId = c.getLong(id)
                val folderPath = folderOf(c)
                out += mapOf(
                    "id" to rowId,
                    "uri" to ContentUris.withAppendedId(collection, rowId).toString(),
                    "displayName" to c.str(MediaStore.MediaColumns.DISPLAY_NAME),
                    "title" to c.str(MediaStore.MediaColumns.TITLE),
                    "sizeBytes" to c.long(MediaStore.MediaColumns.SIZE),
                    "dateAddedSec" to c.long(MediaStore.MediaColumns.DATE_ADDED),
                    "mimeType" to c.str(MediaStore.MediaColumns.MIME_TYPE),
                    "durationMs" to c.long(DURATION),
                    "folderPath" to folderPath,
                    "artist" to if (video) null else c.str(MediaStore.Audio.Media.ARTIST),
                    "album" to if (video) null else c.str(MediaStore.Audio.Media.ALBUM),
                    "albumId" to if (video) null else c.long(MediaStore.Audio.Media.ALBUM_ID),
                    "width" to if (video) c.long(MediaStore.Video.Media.WIDTH) else null,
                    "height" to if (video) c.long(MediaStore.Video.Media.HEIGHT) else null,
                )
            }
        } ?: throw IllegalStateException("query returned null")
        return out
    }

    /** Folder relative to the storage root, always ending in "/", e.g. "Music/WhatsApp Audio/". */
    private fun folderOf(c: Cursor): String {
        if (Build.VERSION.SDK_INT >= 29) {
            return c.str(MediaStore.MediaColumns.RELATIVE_PATH) ?: ""
        }
        @Suppress("DEPRECATION")
        val path = c.str(MediaStore.MediaColumns.DATA) ?: return ""
        val parent = File(path).parent ?: return ""
        // Strip "/storage/emulated/0/" (or an SD card root) so the folder looks the same as on Android 10+.
        val match = Regex("^/storage/[^/]+(/0)?/").find("$parent/") ?: return "$parent/".trimStart('/')
        return "$parent/".substring(match.range.last + 1)
    }

    // ---- Thumbnails ------------------------------------------------------------------------------------------

    private fun thumbnail(uri: Uri, size: Int): ByteArray? {
        val bitmap: Bitmap = if (Build.VERSION.SDK_INT >= 29) {
            context.contentResolver.loadThumbnail(uri, Size(size, size), null)
        } else {
            val isVideo = uri.toString().contains("/video/")
            if (!isVideo) return null // Album art on Android 7–9 comes later; the list shows an icon.
            @Suppress("DEPRECATION")
            MediaStore.Video.Thumbnails.getThumbnail(
                context.contentResolver, ContentUris.parseId(uri), MediaStore.Video.Thumbnails.MINI_KIND, null,
            ) ?: return null
        }
        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, 80, stream)
        bitmap.recycle()
        return stream.toByteArray()
    }

    // ---- Change events (EventChannel com.micbol.player/library_changes) --------------------------------------

    private var sink: EventChannel.EventSink? = null
    private val notify = Runnable { sink?.success("changed") }
    private val observer = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) {
            // Many changes arrive at once (copying a folder): wait until it is quiet for 1.5 s.
            main.removeCallbacks(notify)
            main.postDelayed(notify, 1500)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        val resolver = context.contentResolver
        resolver.registerContentObserver(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, true, observer)
        resolver.registerContentObserver(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, true, observer)
    }

    override fun onCancel(arguments: Any?) {
        context.contentResolver.unregisterContentObserver(observer)
        main.removeCallbacks(notify)
        sink = null
    }

    private fun Cursor.str(column: String): String? {
        val i = getColumnIndex(column)
        return if (i < 0 || isNull(i)) null else getString(i)
    }

    private fun Cursor.long(column: String): Long? {
        val i = getColumnIndex(column)
        return if (i < 0 || isNull(i)) null else getLong(i)
    }

    companion object {
        /** DURATION exists on MediaColumns only from Android 10; the same column name works on 7–9 for audio/video. */
        const val DURATION = "duration"
    }
}
