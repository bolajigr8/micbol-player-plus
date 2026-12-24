package com.micbol.player

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.StatFs
import android.os.SystemClock
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.AudioEncoderSettings
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.InAppMp4Muxer
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Cuts and joins audio with Media3 Transformer and writes an M4A (AAC) file into the app's cache.
 * The source files are only READ, never changed (CLAUDE.md rule 3). Saving to Music is MediaSaver's job.
 *
 * Channel "com.micbol.player/export":
 *   start({jobId, outName, parts: [{uri, startMs?, endMs?, fadeInMs?, fadeOutMs?, gain?}], bitrateKbps?, expectedBytes?})
 *     -> null; progress/done/error arrive on JobEvents. With bitrateKbps (the editor, S5) every piece is re-encoded at
 *     that quality, with its fades and volume (ClipGainProcessor). Error "storage_full" when the phone is too full.
 *     With copy: true the sound is copied as it is ([AudioCopier], very fast) when all parts allow it; fades and volume
 *     are not used then. When they don't allow it, the parts are encoded at bitrateKbps.
 *   cancel({jobId})
 * "done" event: path, outputDurationMs, fileSizeBytes, audioEncoder (null = copied without re-encoding), elapsedMs.
 * Never uses the experimental edit-list trim (D-11).
 */
/** Free space kept for the phone itself when saving. */
private const val MIN_FREE_BYTES = 20L * 1024 * 1024

@OptIn(UnstableApi::class)
class AudioExporter(private val context: Context, private val events: JobEvents) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val running = HashMap<String, Transformer>()
    private val copies = HashMap<String, CopyJob>()

    init {
        Thread({ removeLeftovers() }, "exports-tidy").start()
    }

    private class CopyJob {
        @Volatile var cancelled = false
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "start" -> start(call, result)
                "cancel" -> {
                    cancel(call.argument<String>("jobId") ?: "")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("export_failed", e.message, null)
        }
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val jobId = call.argument<String>("jobId")
        val outName = call.argument<String>("outName")
        val parts = call.argument<List<Map<String, Any?>>>("parts")
        if (jobId.isNullOrEmpty() || outName.isNullOrEmpty() || parts.isNullOrEmpty()) {
            result.error("bad_request", "jobId, outName and at least one part are needed", null)
            return
        }
        if (running.containsKey(jobId) || copies.containsKey(jobId)) {
            result.error("busy", "This job is already running", null)
            return
        }

        val bitrateKbps = (call.argument<Number>("bitrateKbps"))?.toInt()
        val expectedBytes = (call.argument<Number>("expectedBytes"))?.toLong() ?: 0L
        if (call.argument<Boolean>("copy") == true) {
            copy(jobId, outName, parts, bitrateKbps, expectedBytes)
            result.success(null)
            return
        }
        val problem = encode(jobId, outName, parts, bitrateKbps, expectedBytes)
        if (problem == null) result.success(null) else result.error(problem, "Not enough free space", null)
    }

    /** Looks at the files (off the main thread), then copies — or encodes when copying isn't possible. */
    private fun copy(jobId: String, outName: String, parts: List<Map<String, Any?>>, bitrateKbps: Int?, expectedBytes: Long) {
        val job = CopyJob()
        copies[jobId] = job
        val startedAt = SystemClock.elapsedRealtime()
        Thread({
            if (cutFile(jobId, job, outName, parts, startedAt)) {
                main.post { copies.remove(jobId) }
                return@Thread
            }
            val copier = AudioCopier(context)
            val plan = copier.plan(
                parts.map {
                    AudioCopier.Part(
                        Uri.parse(it["uri"] as String),
                        ((it["startMs"] as? Number)?.toLong() ?: 0L) * 1000,
                        (it["endMs"] as? Number)?.toLong()?.times(1000),
                    )
                },
            )
            if (plan == null) {
                main.post {
                    copies.remove(jobId)
                    if (job.cancelled) {
                        events.send(jobId, "cancelled")
                    } else {
                        try {
                            encode(jobId, outName, parts, bitrateKbps, expectedBytes)?.let { events.error(jobId, it, null) }
                        } catch (e: Exception) {
                            events.error(jobId, "export_failed", e.message)
                        }
                    }
                }
                return@Thread
            }
            val dir = exportsDir()
            val out = File(dir, safeFileName(outName).removeSuffix(".m4a") + "." + plan.extension)
            out.delete()
            try {
                if (StatFs(dir.absolutePath).availableBytes < plan.expectedBytes * 12 / 10 + MIN_FREE_BYTES) {
                    events.error(jobId, "storage_full", "Not enough free space")
                } else {
                    copier.copy(plan, out, { job.cancelled }) { events.progress(jobId, it) }
                    events.send(
                        jobId, "done",
                        mapOf(
                            "path" to out.absolutePath,
                            "outputDurationMs" to (MediaInfo.durationOfFile(out.absolutePath) ?: (plan.totalUs / 1000)),
                            "fileSizeBytes" to out.length(),
                            "audioEncoder" to null,
                            "elapsedMs" to SystemClock.elapsedRealtime() - startedAt,
                        ),
                    )
                }
            } catch (e: AudioCopier.Cancelled) {
                out.delete()
                events.send(jobId, "cancelled")
            } catch (e: Exception) {
                out.delete()
                events.error(jobId, if (isFull(e)) "storage_full" else "export_failed", e.message)
            }
            main.post { copies.remove(jobId) }
        }, "audio-copy").start()
    }

    /** Not the cache folder: Android empties that when the phone is nearly full, also while a cut is being saved. */
    private fun exportsDir() = File(context.noBackupFilesDir, "exports").apply { mkdirs() }

    /** Files left behind when the app was closed in the middle of a cut. */
    private fun removeLeftovers() {
        val old = System.currentTimeMillis() - 24 * 3_600_000L
        for (dir in listOf(exportsDir(), File(context.cacheDir, "exports"))) {
            dir.listFiles()?.filter { it.isFile && it.lastModified() < old }?.forEach { it.delete() }
        }
    }

    /** The fastest way ([FileCut]): moves the sound's bytes in big blocks. False = not possible with these files. */
    private fun cutFile(jobId: String, job: CopyJob, outName: String, parts: List<Map<String, Any?>>, startedAt: Long): Boolean {
        val dir = exportsDir()
        var out: File? = null
        OpenSources().use { sources ->
            try {
                val channels = HashMap<String, java.nio.channels.FileChannel>()
                val cut = cutterFor(
                    parts.map {
                        val uri = it["uri"] as String
                        val channel = channels.getOrPut(uri) {
                            val file = context.contentResolver.openFileDescriptor(Uri.parse(uri), "r") ?: return false
                            sources.add(ParcelFileDescriptor.AutoCloseInputStream(file))
                        }
                        FilePart(
                            channel,
                            ((it["startMs"] as? Number)?.toLong() ?: 0L) * 1000,
                            (it["endMs"] as? Number)?.toLong()?.times(1000),
                        )
                    },
                ) ?: return false
                if (StatFs(dir.absolutePath).availableBytes < cut.bytes + MIN_FREE_BYTES) {
                    events.error(jobId, "storage_full", "Not enough free space")
                    return true
                }
                val target = File(dir, safeFileName(outName).removeSuffix(".m4a") + "." + cut.extension)
                out = target
                cut.write(target, { job.cancelled }) { events.progress(jobId, it) }
                val measured = MediaInfo.durationOfFile(target.absolutePath)
                if (measured == null) { // Android can't read it: let the careful way do it
                    target.delete()
                    return false
                }
                events.send(
                    jobId, "done",
                    mapOf(
                        "path" to target.absolutePath,
                        "outputDurationMs" to measured,
                        "fileSizeBytes" to target.length(),
                        "audioEncoder" to null,
                        "elapsedMs" to SystemClock.elapsedRealtime() - startedAt,
                    ),
                )
                return true
            } catch (e: CutCancelled) {
                out?.delete()
                events.send(jobId, "cancelled")
                return true
            } catch (e: Exception) {
                out?.delete()
                if (!isFull(e)) return false
                events.error(jobId, "storage_full", e.message)
                return true
            }
        }
    }

    // "No space left on device" anywhere in the chain → a clear message for the person.
    private fun isFull(error: Throwable): Boolean = generateSequence(error) { it.cause }
        .any { (it.message ?: "").contains("ENOSPC") || (it.message ?: "").contains("No space left") }

    /** Starts Media3 Transformer. Returns a problem code ("storage_full"), or null when it started. */
    private fun encode(
        jobId: String,
        outName: String,
        parts: List<Map<String, Any?>>,
        bitrateKbps: Int?,
        expectedBytes: Long,
    ): String? {
        val items = parts.map { part ->
            val clipping = MediaItem.ClippingConfiguration.Builder()
            val startMs = (part["startMs"] as? Number)?.toLong()
            val endMs = (part["endMs"] as? Number)?.toLong()
            startMs?.let { clipping.setStartPositionMs(it) }
            endMs?.let { clipping.setEndPositionMs(it) }
            val mediaItem = MediaItem.Builder()
                .setUri(Uri.parse(part["uri"] as String))
                .setClippingConfiguration(clipping.build())
                .build()
            val builder = EditedMediaItem.Builder(mediaItem).setRemoveVideo(true)
            if (bitrateKbps != null) {
                val lengthUs = if (endMs != null) (endMs - (startMs ?: 0L)) * 1000 else 0L
                val processor = ClipGainProcessor(
                    fadeInUs = ((part["fadeInMs"] as? Number)?.toLong() ?: 0L) * 1000,
                    fadeOutUs = if (lengthUs > 0) ((part["fadeOutMs"] as? Number)?.toLong() ?: 0L) * 1000 else 0L,
                    lengthUs = lengthUs,
                    gain = ((part["gain"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 4f),
                    forceEncode = true,
                )
                builder.setEffects(Effects(listOf(processor), emptyList()))
            }
            builder.build()
        }

        val dir = exportsDir()
        // Room for the new file (+ a margin for the phone) before starting, so the person gets a clear message.
        if (expectedBytes > 0 && StatFs(dir.absolutePath).availableBytes < expectedBytes * 12 / 10 + MIN_FREE_BYTES) {
            return "storage_full"
        }
        val out = File(dir, safeFileName(outName))
        out.delete()
        val startedAt = SystemClock.elapsedRealtime()

        // Without this the muxer leaves ~400 KB of empty space at the front of every file (room to put the index first,
        // only useful for streaming). Index at the end = same sound, ~400 KB smaller (a short notes audio was 88 % empty).
        val builder = Transformer.Builder(context).setAudioMimeType(MimeTypes.AUDIO_AAC)
            .setMuxerFactory(InAppMp4Muxer.Factory().setAttemptStreamableOutputEnabled(false))
        if (bitrateKbps != null) {
            val settings = AudioEncoderSettings.Builder().setBitrate(bitrateKbps.coerceIn(32, 320) * 1000).build()
            builder.setEncoderFactory(
                DefaultEncoderFactory.Builder(context).setRequestedAudioEncoderSettings(settings).setEnableFallback(true).build(),
            )
        }
        val transformer = builder
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    running.remove(jobId)
                    val elapsed = SystemClock.elapsedRealtime() - startedAt
                    // Length is read back from the finished file so the test shows the real result.
                    Thread({
                        val measured = MediaInfo.durationOfFile(out.absolutePath)
                        events.send(
                            jobId, "done",
                            mapOf(
                                "path" to out.absolutePath,
                                "outputDurationMs" to (measured ?: exportResult.durationMs),
                                "fileSizeBytes" to out.length(),
                                "audioEncoder" to exportResult.audioEncoderName,
                                "elapsedMs" to elapsed,
                            ),
                        )
                    }, "export-measure").start()
                }

                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    running.remove(jobId)
                    out.delete()
                    // Only the kind of error, never a file name (privacy rule).
                    android.util.Log.w("AudioExporter", "export failed: ${exportException.errorCodeName} " +
                        generateSequence(exportException.cause) { it.cause }.joinToString(" < ") { it.javaClass.simpleName })
                    events.error(jobId, if (isFull(exportException)) "storage_full" else exportException.errorCodeName, exportException.message)
                }
            })
            .build()

        if (items.size == 1) {
            transformer.start(items[0], out.absolutePath)
        } else {
            val sequence = EditedMediaItemSequence.Builder(items).build()
            transformer.start(Composition.Builder(sequence).build(), out.absolutePath)
        }
        running[jobId] = transformer
        pollProgress(jobId, transformer)
        return null
    }

    private fun cancel(jobId: String) {
        copies[jobId]?.cancelled = true
        val transformer = running.remove(jobId) ?: return
        transformer.cancel()
        events.send(jobId, "cancelled")
    }

    private fun pollProgress(jobId: String, transformer: Transformer) {
        val holder = ProgressHolder()
        main.postDelayed(object : Runnable {
            override fun run() {
                if (running[jobId] !== transformer) return
                if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                    events.progress(jobId, holder.progress / 100.0)
                }
                main.postDelayed(this, 250)
            }
        }, 250)
    }

    private fun safeFileName(name: String): String {
        val cleaned = name.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim().ifEmpty { "clip" }
        return if (cleaned.endsWith(".m4a", ignoreCase = true)) cleaned else "$cleaned.m4a"
    }
}
