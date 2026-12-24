package com.micbol.player

import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.MediaStore
import android.util.Log
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * MICBOL Player Plus (D-40): runs yt-dlp (youtubedl-android: Python + yt-dlp + ffmpeg + QuickJS) and saves what it
 * downloads as NEW files the phone's other apps can see. Dart builds every yt-dlp option (lib/features/downloader/
 * logic/command_builder.dart, unit-tested); this class only adds the folders and reports progress.
 *
 * Channel "com.micbol.player/downloader":
 *   prepare()                      -> {version}            (unpacks Python the first time: a few seconds)
 *   update({channel})              -> {status: "done"|"up_to_date", version}
 *   info({jobId, args})            -> {out, err}           (args include -J; error "failed" with the yt-dlp message)
 *   download({jobId, args, workKey, saveAs: "video"|"audio", folder?, archive})
 *                                  -> {files: [{uri, name, kind, size}]}
 *       events on "jobs": progress {progress 0..1, eta, item, items, speed}, file {name}
 *       errors: "cancelled", "storage_full", "failed" (details: {files: [...saved so far]})
 *   cancel({jobId}) · network() -> "wifi"|"mobile"|"none"|"other" · freeSpace() -> bytes · forget({workKey})
 */
class Downloader(private val context: Context, private val events: JobEvents) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "prepare" -> work(result) { mapOf("version" to prepare()) }
            "update" -> work(result) {
                prepare()
                val channel = if (call.argument<String>("channel") == "nightly") {
                    YoutubeDL.UpdateChannel._NIGHTLY
                } else {
                    YoutubeDL.UpdateChannel._STABLE
                }
                val status = YoutubeDL.getInstance().updateYoutubeDL(context, channel)
                mapOf(
                    "status" to if (status == YoutubeDL.UpdateStatus.DONE) "done" else "up_to_date",
                    "version" to YoutubeDL.getInstance().version(context),
                )
            }
            "info" -> {
                val jobId = call.argument<String>("jobId") ?: return result.error("bad_request", "jobId", null)
                val args = call.argument<List<String>>("args") ?: return result.error("bad_request", "args", null)
                work(result) {
                    prepare()
                    val request = newRequest(args)
                    val response = YoutubeDL.getInstance().execute(request, jobId, null)
                    mapOf("out" to response.out, "err" to tail(response.err))
                }
            }
            "download" -> download(call, result)
            "cancel" -> {
                val jobId = call.argument<String>("jobId") ?: ""
                result.success(try { YoutubeDL.getInstance().destroyProcessById(jobId) } catch (e: Exception) { false })
            }
            "network" -> result.success(network())
            // 16 KB memory pages (newer phones): the bundled ffmpeg may not start there (D-40, GOTCHAS).
            "pageSize" -> result.success(android.system.Os.sysconf(android.system.OsConstants._SC_PAGESIZE))
            "freeSpace" -> result.success(freeSpace())
            "forget" -> {
                val key = safeKey(call.argument<String>("workKey"))
                if (key != null) {
                    File(workRoot(), key).deleteRecursively()
                    File(archiveRoot(), "$key.txt").delete()
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ---- set-up -----------------------------------------------------------------------------------------------------

    @Volatile
    private var ready = false

    @Synchronized
    private fun prepare(): String? {
        if (!ready) {
            YoutubeDL.getInstance().init(context)
            FFmpeg.getInstance().init(context)
            ready = true
            cleanOldWork()
        }
        return YoutubeDL.getInstance().version(context)
    }

    private fun workRoot() = File(context.cacheDir, "dl").apply { mkdirs() }
    private fun archiveRoot() = File(context.filesDir, "dl_archive").apply { mkdirs() }

    /** Unfinished downloads older than a week are given up (a newer try would start again). */
    private fun cleanOldWork() {
        val old = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(7)
        workRoot().listFiles()?.filter { it.lastModified() < old }?.forEach { it.deleteRecursively() }
    }

    private fun safeKey(key: String?): String? = key?.takeIf { Regex("^[A-Za-z0-9_-]{1,64}$").matches(it) }

    // ---- download ---------------------------------------------------------------------------------------------------

    private fun download(call: MethodCall, result: MethodChannel.Result) {
        val jobId = call.argument<String>("jobId") ?: return result.error("bad_request", "jobId", null)
        val args = call.argument<List<String>>("args") ?: return result.error("bad_request", "args", null)
        val key = safeKey(call.argument<String>("workKey")) ?: return result.error("bad_request", "workKey", null)
        val saveAs = call.argument<String>("saveAs") ?: "video"
        val folder = cleanFolder(call.argument<String>("folder"))
        val archive = call.argument<Boolean>("archive") ?: false
        pool.execute {
            val saved = java.util.Collections.synchronizedList(mutableListOf<Map<String, Any?>>())
            val saver = Executors.newSingleThreadExecutor()
            var saveError: Exception? = null
            val workDir = File(workRoot(), key).apply { mkdirs() }
            fun saveLater(path: String) = saver.execute {
                try {
                    val file = File(path)
                    if (file.isFile && isMedia(file)) {
                        saved.add(save(file, saveAs, folder))
                        events.send(jobId, "progress", mapOf("file" to file.name, "count" to saved.size))
                    }
                } catch (e: Exception) {
                    Log.w("Downloader", "save failed: ${e.javaClass.simpleName}")
                    saveError = e
                }
            }
            try {
                prepare()
                val full = ArrayList(args)
                // --print turns on quiet mode: --no-quiet keeps the "Downloading item N of M" lines, --progress the percent.
                full += listOf("-P", workDir.absolutePath, "--no-simulate", "--no-quiet", "--progress", "--newline")
                full += listOf("--print", "after_move:$FILE_MARK%(filepath)s")
                if (archive) full += listOf("--download-archive", File(archiveRoot(), "$key.txt").absolutePath)
                var item = 0
                var items = 0
                var lastSent = 0L
                val itemRe = Regex("""Downloading item (\d+) of (\d+)""")
                val speedRe = Regex("""at\s+([\d.]+\s*[KMG]i?B/s)""")
                val request = newRequest(full)
                YoutubeDL.getInstance().execute(request, jobId) { progress, eta, line ->
                    val text = line.trim()
                    if (text.startsWith(FILE_MARK)) {
                        saveLater(text.removePrefix(FILE_MARK))
                        return@execute
                    }
                    itemRe.find(text)?.let {
                        item = it.groupValues[1].toInt()
                        items = it.groupValues[2].toInt()
                        events.send(jobId, "progress", mapOf("progress" to 0.0, "item" to item, "items" to items))
                    }
                    val now = System.currentTimeMillis()
                    if (progress >= 0 && now - lastSent > 300) {
                        lastSent = now
                        events.send(
                            jobId,
                            "progress",
                            mapOf(
                                "progress" to (progress / 100.0).coerceIn(0.0, 1.0),
                                "eta" to eta,
                                "item" to item,
                                "items" to items,
                                "speed" to speedRe.find(text)?.groupValues?.get(1),
                            ),
                        )
                    }
                }
                saver.shutdown()
                saver.awaitTermination(30, TimeUnit.MINUTES)
                // Anything yt-dlp finished without printing (older behaviour): save it too.
                if (saved.isEmpty()) {
                    workDir.walkTopDown().filter { it.isFile && isMedia(it) }.forEach {
                        try { saved.add(save(it, saveAs, folder)) } catch (e: Exception) { saveError = e }
                    }
                }
                val err = saveError
                when {
                    saved.isEmpty() && err != null -> finishError(result, err, saved)
                    saved.isEmpty() -> main.post { result.error("nothing", "Nothing was downloaded", null) }
                    else -> {
                        workDir.deleteRecursively()
                        main.post { result.success(mapOf("files" to saved.toList())) }
                    }
                }
            } catch (e: YoutubeDL.CanceledException) {
                saver.shutdown()
                saver.awaitTermination(5, TimeUnit.MINUTES)
                main.post { result.error("cancelled", null, mapOf("files" to saved.toList())) }
            } catch (e: Exception) {
                saver.shutdown()
                saver.awaitTermination(30, TimeUnit.MINUTES)
                finishError(result, e, saved)
            }
        }
    }

    private fun finishError(result: MethodChannel.Result, e: Exception, saved: List<Map<String, Any?>>) {
        val code = when {
            isStorageFull(e) -> "storage_full"
            e is InterruptedException -> "cancelled"
            else -> "failed"
        }
        val message = tail(e.message ?: e.javaClass.simpleName)
        main.post { result.error(code, message, mapOf("files" to saved.toList())) }
    }

    // ---- saving -----------------------------------------------------------------------------------------------------

    private class StorageFull : Exception("No space left on device")

    private fun isStorageFull(e: Throwable): Boolean =
        e is StorageFull || generateSequence(e) { it.cause }.any {
            val m = it.message ?: ""
            m.contains("ENOSPC") || m.contains("No space left")
        }

    private fun isMedia(file: File): Boolean = file.extension.lowercase() in VIDEO_EXT + AUDIO_EXT &&
        !file.name.endsWith(".part") && file.length() > 0

    private fun cleanFolder(folder: String?): String? = folder
        ?.split('/')
        ?.map { it.replace(Regex("[\\\\:*?\"<>|\\x00-\\x1F]"), " ").trim().trim('.') }
        ?.filter { it.isNotEmpty() && it != ".." }
        ?.take(2)
        ?.joinToString("/")
        ?.take(120)
        ?.takeIf { it.isNotEmpty() }

    private fun mimeOf(ext: String): String = when (ext) {
        "mp4", "m4v" -> "video/mp4"
        "mkv" -> "video/x-matroska"
        "webm" -> "video/webm"
        "3gp" -> "video/3gpp"
        "mov" -> "video/quicktime"
        "flv" -> "video/x-flv"
        "ts" -> "video/mp2t"
        "m4a", "aac" -> "audio/mp4"
        "mp3" -> "audio/mpeg"
        "opus", "ogg" -> "audio/ogg"
        "flac" -> "audio/flac"
        "wav" -> "audio/wav"
        else -> "application/octet-stream"
    }

    /** Copies one finished file into Movies (video) or Music (sound) › MICBOL Player › Downloads, then deletes it. */
    private fun save(source: File, saveAs: String, folder: String?): Map<String, Any?> {
        val ext = source.extension.lowercase()
        val audio = ext in AUDIO_EXT || (saveAs == "audio" && ext == "webm")
        if (freeSpace() < source.length() + 20L * 1024 * 1024) throw StorageFull()
        val sub = "MICBOL Player/Downloads" + (folder?.let { "/$it" } ?: "")
        val size = source.length()
        val uriText: String
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, source.name)
                put(MediaStore.MediaColumns.MIME_TYPE, if (audio && ext == "webm") "audio/webm" else mimeOf(ext))
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    (if (audio) Environment.DIRECTORY_MUSIC else Environment.DIRECTORY_MOVIES) + "/" + sub,
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val collection = if (audio) {
                MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            }
            val uri = resolver.insert(collection, values) ?: throw IllegalStateException("Could not create the file")
            try {
                resolver.openOutputStream(uri)?.use { out -> source.inputStream().use { it.copyTo(out, 1 shl 16) } }
                    ?: throw IllegalStateException("Could not write the file")
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            uriText = uri.toString()
        } else {
            val base = context.getExternalFilesDir(if (audio) Environment.DIRECTORY_MUSIC else Environment.DIRECTORY_MOVIES)
                ?: context.filesDir
            val dir = File(base, sub).apply { mkdirs() }
            var target = File(dir, source.name)
            var n = 1
            while (target.exists()) {
                target = File(dir, source.nameWithoutExtension + " ($n)." + ext)
                n++
            }
            source.copyTo(target)
            MediaScannerConnection.scanFile(context, arrayOf(target.absolutePath), null, null)
            uriText = target.absolutePath
        }
        source.delete()
        return mapOf("uri" to uriText, "name" to source.name, "kind" to if (audio) "audio" else "video", "size" to size)
    }

    // ---- small helpers ----------------------------------------------------------------------------------------------

    private fun freeSpace(): Long {
        val disk = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            Environment.getExternalStorageDirectory()
        } else {
            context.getExternalFilesDir(null) ?: context.filesDir
        }
        return try { StatFs(disk.absolutePath).availableBytes } catch (e: Exception) { Long.MAX_VALUE }
    }

    private fun network(): String = try {
        val manager = context.getSystemService(ConnectivityManager::class.java)
        val caps = manager?.getNetworkCapabilities(manager.activeNetwork)
        when {
            caps == null -> "none"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
            else -> "other"
        }
    } catch (e: Exception) {
        "other"
    }

    /**
     * A request with yt-dlp's own cache folder. Without it the library adds --no-cache-dir, and every lookup fetches
     * and solves YouTube's player script again (minutes on a slow phone). Set with addOption: the library looks there.
     */
    private fun newRequest(args: List<String>): YoutubeDLRequest {
        val request = YoutubeDLRequest(emptyList<String>()).addCommands(args)
        val cache = File(context.cacheDir, "ytdlp_cache").apply { mkdirs() }
        request.addOption("--cache-dir", cache.absolutePath)
        return request
    }

    /** The end of a long yt-dlp message (the reason is at the end). */
    private fun tail(text: String?): String = (text ?: "").takeLast(4000)

    private fun work(result: MethodChannel.Result, job: () -> Any?) {
        pool.execute {
            try {
                val value = job()
                main.post { result.success(value) }
            } catch (e: YoutubeDL.CanceledException) {
                main.post { result.error("cancelled", null, null) }
            } catch (e: Exception) {
                val code = if (isStorageFull(e)) "storage_full" else "failed"
                main.post { result.error(code, tail(e.message ?: e.javaClass.simpleName), null) }
            }
        }
    }

    companion object {
        private const val FILE_MARK = "MICBOLFILE:"
        private val VIDEO_EXT = setOf("mp4", "m4v", "mkv", "webm", "3gp", "mov", "flv", "ts")
        private val AUDIO_EXT = setOf("m4a", "mp3", "opus", "ogg", "aac", "flac", "wav")
    }
}
