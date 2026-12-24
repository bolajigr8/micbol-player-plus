package com.micbol.player

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.SystemClock
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

/**
 * Builds the waveform of any audio (or the sound of a video): the loudest value per block ("peaks"), for the whole
 * file or for a part of it. The source is only read. Memory stays small whatever the length.
 *
 * Short parts (up to [FULL_DECODE_MAX_US]) are decoded completely. Longer ones are SAMPLED: about 0.08 s at each of
 * up to [MAX_SAMPLES] places, from coarse to fine, so a 5-hour file is drawn in seconds instead of minutes. The editor
 * asks again for just the part it shows when the person zooms in. Several decoders work side by side.
 *
 * Channel "com.micbol.player/waveform":
 *   start({jobId, uri, buckets, startMs?, endMs?}) -> null; progress/done/error on JobEvents
 *   cancel({jobId})
 * First "progress" event: durationMs (the file can be opened; sent before any decoding). Later ones may carry
 * "peaks" so far. "done" event: peaks (Float32List, 0..1), durationMs, elapsedMs, sampled.
 */
class WaveformReader(private val context: Context, private val events: JobEvents) : MethodChannel.MethodCallHandler {
    private val running = ConcurrentHashMap<String, Job>()

    private class WaveError(val code: String, message: String) : Exception(message)
    private class Cancelled : Exception()

    private class Job {
        @Volatile var cancelled = false
        val failure = AtomicReference<Exception?>(null)
        fun check() {
            if (cancelled) throw Cancelled()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val jobId = call.argument<String>("jobId")
                val uri = call.argument<String>("uri")
                val buckets = call.argument<Int>("buckets") ?: 1000
                if (jobId.isNullOrEmpty() || uri.isNullOrEmpty() || buckets !in 10..100_000) {
                    result.error("bad_request", "jobId, uri and buckets (10..100000) are needed", null)
                    return
                }
                val startUs = (call.argument<Number>("startMs"))?.toLong()?.times(1000)
                val endUs = (call.argument<Number>("endMs"))?.toLong()?.times(1000)
                val job = Job()
                running[jobId] = job
                Thread({ read(job, jobId, Uri.parse(uri), buckets, startUs, endUs) }, "waveform").start()
                result.success(null)
            }
            "cancel" -> {
                call.argument<String>("jobId")?.let { running[it]?.cancelled = true }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun read(job: Job, jobId: String, uri: Uri, buckets: Int, startUs: Long?, endUs: Long?) {
        val startedAt = SystemClock.elapsedRealtime()
        var first: Decoder? = null
        try {
            first = Decoder(uri)
            val durationUs = first.durationUs
            job.check()
            events.send(jobId, "progress", mapOf("progress" to 0.0, "durationMs" to durationUs / 1000))

            val from = (startUs ?: 0L).coerceIn(0L, durationUs)
            val to = (endUs ?: durationUs).coerceIn(from, durationUs)
            if (to - from < 1000) throw WaveError("bad_request", "Nothing to read")
            val sampled = to - from > FULL_DECODE_MAX_US
            val work: Work = if (sampled) SampleWork(from, to, minOf(buckets, MAX_SAMPLES)) else FullWork(from, to, buckets)

            val wanted = minOf(MAX_WORKERS, Runtime.getRuntime().availableProcessors() - 1, work.steps).coerceAtLeast(1)
            val done = AtomicInteger(0)
            val step = { decoder: Decoder, index: Int ->
                work.run(index, decoder, job)
                val n = done.incrementAndGet()
                if (n < work.steps && n in work.reportAt) {
                    events.send(
                        jobId, "progress",
                        mapOf("progress" to n.toDouble() / work.steps, "peaks" to work.peaksSoFar()),
                    )
                }
            }
            val next = AtomicInteger(0)
            val helpers = (1 until wanted).map {
                Thread({
                    var own: Decoder? = null
                    try {
                        own = Decoder(uri)
                        while (true) {
                            job.check()
                            val i = next.getAndIncrement()
                            if (i >= work.steps) break
                            step(own, i)
                        }
                    } catch (_: Cancelled) {
                    } catch (e: Exception) {
                        // This phone can't run so many decoders, or one step failed: noted, the others go on.
                        job.failure.compareAndSet(null, e)
                    } finally {
                        own?.release()
                    }
                }, "waveform-$it").apply { start() }
            }
            try {
                while (true) {
                    job.check()
                    val i = next.getAndIncrement()
                    if (i >= work.steps) break
                    step(first, i)
                }
            } finally {
                helpers.forEach { it.join() }
            }
            job.check()
            if (done.get() == 0) throw job.failure.get() ?: WaveError("decode_failed", "No sound could be read")
            events.send(
                jobId, "done",
                mapOf(
                    "peaks" to work.peaksSoFar(),
                    "durationMs" to durationUs / 1000,
                    "elapsedMs" to SystemClock.elapsedRealtime() - startedAt,
                    "sampled" to sampled,
                ),
            )
        } catch (e: Cancelled) {
            events.send(jobId, "cancelled")
        } catch (e: WaveError) {
            events.error(jobId, e.code, e.message)
        } catch (e: Exception) {
            events.error(jobId, "decode_failed", e.message)
        } finally {
            job.cancelled = true // lets a helper that is still busy stop after a failure
            running.remove(jobId)
            first?.release()
        }
    }

    // ---- What to read ----------------------------------------------------------------------------------------

    private interface Work {
        val steps: Int
        val reportAt: Set<Int>
        fun run(step: Int, decoder: Decoder, job: Job)
        fun peaksSoFar(): FloatArray
    }

    /** Everything from [from] to [to], split into pieces so several decoders can share it. */
    private class FullWork(private val from: Long, private val to: Long, private val buckets: Int) : Work {
        private val peaks = FloatArray(buckets)
        override val steps = ((to - from) / PIECE_US).toInt().coerceIn(1, 12)
        override val reportAt = (1 until steps).toSet()

        override fun run(step: Int, decoder: Decoder, job: Job) {
            val span = to - from
            val a = from + span * step / steps
            val b = from + span * (step + 1) / steps
            decoder.decode(a, b, job) { timeUs, samples, count, channels, rate ->
                val perFrame = 1_000_000.0 / rate
                var i = 0
                var frame = 0
                while (i < count) {
                    val t = timeUs + (frame * perFrame).toLong()
                    val bucket = ((t - from) * buckets / span).toInt()
                    // All frames of this bucket in one go.
                    val bucketEnd = from + (bucket + 1L) * span / buckets
                    val frames = ((bucketEnd - t) / perFrame).toInt().coerceAtLeast(0) + 1
                    val stop = minOf(count, i + frames * channels)
                    if (t in a until b && bucket in 0 until buckets) {
                        var loudest = peaks[bucket]
                        for (k in i until stop) {
                            val v = Math.abs(samples[k])
                            if (v > loudest) loudest = v
                        }
                        peaks[bucket] = loudest
                    }
                    i = stop
                    frame += frames
                }
                true
            }
        }

        override fun peaksSoFar() = peaks.copyOf()
    }

    /** A short listen at [count] places, spread over the whole length first and then filled in. */
    private class SampleWork(private val from: Long, private val to: Long, private val count: Int) : Work {
        private val peaks = FloatArray(count) { -1f }
        private val order: IntArray
        override val steps = count
        override val reportAt = setOf(count / 32, count / 16, count / 8, count / 4, count / 2, count * 3 / 4)

        init {
            val seen = BooleanArray(count)
            val list = ArrayList<Int>(count)
            var stride = 32
            while (stride >= 1) {
                for (i in 0 until count step stride) {
                    if (!seen[i]) {
                        seen[i] = true
                        list.add(i)
                    }
                }
                stride /= 2
            }
            order = list.toIntArray()
        }

        override fun run(step: Int, decoder: Decoder, job: Job) {
            val i = order[step]
            val middle = from + ((to - from) * (2L * i + 1)) / (2L * count)
            val a = (middle - LISTEN_US / 2).coerceAtLeast(0)
            var loudest = 0f
            decoder.decode(a, a + LISTEN_US, job) { _, samples, n, _, _ ->
                for (k in 0 until n) {
                    val v = Math.abs(samples[k])
                    if (v > loudest) loudest = v
                }
                true
            }
            peaks[i] = loudest
        }

        /** Places that were not listened to yet look like their neighbour. */
        override fun peaksSoFar(): FloatArray {
            val out = peaks.copyOf()
            var last = out.firstOrNull { it >= 0 } ?: 0f
            for (i in out.indices) if (out[i] < 0) out[i] = last else last = out[i]
            return out
        }
    }

    // ---- One decoder -----------------------------------------------------------------------------------------

    private inner class Decoder(uri: Uri) {
        private val extractor = MediaExtractor()
        private var codec: MediaCodec? = null
        private val info = MediaCodec.BufferInfo()
        private var channels: Int
        private var sampleRate: Int
        private var pcmFloat = false
        private var samples = FloatArray(0)
        private var shorts = ShortArray(0)
        private var used = false
        private var warmUpUs = 0L
        val durationUs: Long

        init {
            try {
                extractor.setDataSource(context, uri, null)
                val track = (0 until extractor.trackCount).firstOrNull {
                    extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
                } ?: throw WaveError("no_audio", "This file has no sound")
                extractor.selectTrack(track)
                val format = extractor.getTrackFormat(track)
                durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0L
                if (durationUs <= 0) throw WaveError("no_duration", "The length of this file is unknown")
                channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
                sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE).coerceAtLeast(1)
                if (format.getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_AUDIO_MPEG) warmUpUs = mp3WarmUp(format)
                codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!).apply {
                    configure(format, null, null, 0)
                    start()
                }
            } catch (e: Exception) {
                release()
                throw e
            }
        }

        /**
         * An MP3 frame borrows up to 511 bytes from the frames before it. Without them the decoder gives silence, so
         * after a jump it must start earlier: the smaller the bitrate (talks!), the more frames.
         */
        private fun mp3WarmUp(format: MediaFormat): Long {
            val bitrate = if (format.containsKey(MediaFormat.KEY_BIT_RATE)) format.getInteger(MediaFormat.KEY_BIT_RATE) else 0
            val perFrame = if (sampleRate >= 32_000) 1152 else 576
            val frameBytes = (if (bitrate > 0) bitrate else 32_000).toLong() / 8 * perFrame / sampleRate
            val frames = (511 / frameBytes.coerceAtLeast(40) + 3).coerceAtMost(14)
            return frames * perFrame * 1_000_000L / sampleRate
        }

        /** Decodes [from]..[to] and hands over the sound in order. [onSound] gets time, samples (-1..1), how many, channels, rate. */
        fun decode(from: Long, to: Long, job: Job, onSound: (Long, FloatArray, Int, Int, Int) -> Boolean) {
            val codec = codec ?: throw WaveError("decode_failed", "Closed")
            if (used) codec.flush()
            used = true
            extractor.seekTo((from - warmUpUs).coerceAtLeast(0), MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            var inputDone = false
            var idleSince = 0L
            while (true) {
                job.check()
                var moved = false
                while (!inputDone) {
                    val index = codec.dequeueInputBuffer(0)
                    if (index < 0) break
                    moved = true
                    val size = extractor.readSampleData(codec.getInputBuffer(index)!!, 0)
                    val time = extractor.sampleTime
                    if (size < 0 || time > to + AFTER_US) {
                        codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        codec.queueInputBuffer(index, 0, size, time, 0)
                        extractor.advance()
                    }
                }
                val out = codec.dequeueOutputBuffer(info, if (moved) 0 else 5_000)
                if (out == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val format = codec.outputFormat
                    channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
                    sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE).coerceAtLeast(1)
                    pcmFloat = format.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        format.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    idleSince = 0
                } else if (out >= 0) {
                    idleSince = 0
                    var end = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                    if (info.size > 0) {
                        val count = copySamples(codec.getOutputBuffer(out)!!)
                        if (!onSound(info.presentationTimeUs, samples, count, channels, sampleRate)) end = true
                        if (info.presentationTimeUs >= to) end = true
                    }
                    codec.releaseOutputBuffer(out, false)
                    if (end) return
                } else if (!moved) {
                    // Nothing in, nothing out: a decoder that hangs must not keep the app waiting for ever.
                    val now = SystemClock.elapsedRealtime()
                    if (idleSince == 0L) idleSince = now
                    if (now - idleSince > HANG_MS) throw WaveError("decode_failed", "The decoder stopped answering")
                }
            }
        }

        private fun copySamples(buffer: ByteBuffer): Int {
            buffer.position(info.offset)
            buffer.limit(info.offset + info.size)
            buffer.order(ByteOrder.nativeOrder())
            val count = info.size / if (pcmFloat) 4 else 2
            if (samples.size < count) samples = FloatArray(count)
            if (pcmFloat) {
                buffer.asFloatBuffer().get(samples, 0, count)
            } else {
                if (shorts.size < count) shorts = ShortArray(count)
                buffer.asShortBuffer().get(shorts, 0, count)
                for (i in 0 until count) samples[i] = shorts[i] / 32768f
            }
            return count
        }

        fun release() {
            try {
                codec?.stop()
            } catch (_: Exception) {
            }
            try {
                codec?.release()
            } catch (_: Exception) {
            }
            codec = null
            extractor.release()
        }
    }

    private companion object {
        /** Up to a minute: decode everything. */
        const val FULL_DECODE_MAX_US = 60L * 1_000_000
        const val MAX_SAMPLES = 600
        const val MAX_WORKERS = 4
        const val LISTEN_US = 80_000L
        const val PIECE_US = 5L * 1_000_000
        const val AFTER_US = 0L
        const val HANG_MS = 4000L
    }
}
