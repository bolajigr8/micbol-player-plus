package com.micbol.player

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer

/**
 * "Same as the original", second choice: cuts and joins by copying the sound frames as they are, without decoding and
 * encoding, for files [FileCut] (much faster) doesn't understand: MKV, WebM with AAC, .aac, fragmented MP4.
 * As fast as the phone can read and write, no loss of quality; the cut lands on a frame (about 0.02 s).
 * AAC (nearly every video, M4A) → .m4a · MP3 → .mp3. Anything else, or files of different kinds joined together,
 * can't be copied: [plan] returns null and AudioExporter encodes instead. Sources are only read.
 */
class AudioCopier(private val context: Context) {
    class Part(val uri: Uri, val startUs: Long, val endUs: Long?)

    class Plan(val parts: List<Part>, val format: MediaFormat, val mp3: Boolean, val totalUs: Long) {
        val extension get() = if (mp3) "mp3" else "m4a"

        /** Rough size of the new file, to check the free space first. */
        val expectedBytes: Long
            get() {
                val bits = if (format.containsKey(MediaFormat.KEY_BIT_RATE)) format.getInteger(MediaFormat.KEY_BIT_RATE) else 0
                return totalUs / 1_000_000 * (if (bits > 0) bits else 192_000) / 8
            }
    }

    class Cancelled : Exception()

    /** Can all parts be copied into one file? */
    fun plan(parts: List<Part>): Plan? {
        var first: MediaFormat? = null
        var total = 0L
        val seen = HashMap<Uri, MediaFormat>()
        for (part in parts) {
            val format = seen[part.uri] ?: run {
                val extractor = MediaExtractor()
                try {
                    extractor.setDataSource(context, part.uri, null)
                    val track = audioTrack(extractor) ?: return null
                    extractor.getTrackFormat(track)
                } catch (e: Exception) {
                    return null
                } finally {
                    extractor.release()
                }
            }.also { seen[part.uri] = it }
            val mime = format.getString(MediaFormat.KEY_MIME)
            if (mime != MediaFormat.MIMETYPE_AUDIO_AAC && mime != MediaFormat.MIMETYPE_AUDIO_MPEG) return null
            if (first == null) first = format else if (!same(first, format)) return null
            val length = if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else return null
            total += (part.endUs ?: length) - part.startUs
        }
        val format = first ?: return null
        return Plan(parts, format, format.getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_AUDIO_MPEG, total.coerceAtLeast(1))
    }

    private fun same(a: MediaFormat, b: MediaFormat): Boolean =
        a.getString(MediaFormat.KEY_MIME) == b.getString(MediaFormat.KEY_MIME) &&
            a.getInteger(MediaFormat.KEY_SAMPLE_RATE) == b.getInteger(MediaFormat.KEY_SAMPLE_RATE) &&
            a.getInteger(MediaFormat.KEY_CHANNEL_COUNT) == b.getInteger(MediaFormat.KEY_CHANNEL_COUNT) &&
            a.getByteBuffer("csd-0") == b.getByteBuffer("csd-0")

    private fun audioTrack(extractor: MediaExtractor): Int? = (0 until extractor.trackCount).firstOrNull {
        extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
    }

    /** Writes [out]. [progress] gets 0..1. Throws [Cancelled] when [cancelled] turns true. */
    fun copy(plan: Plan, out: File, cancelled: () -> Boolean, progress: (Double) -> Unit) {
        if (plan.mp3) copyMp3(plan, out, cancelled, progress) else copyAac(plan, out, cancelled, progress)
    }

    private fun copyAac(plan: Plan, out: File, cancelled: () -> Boolean, progress: (Double) -> Unit) {
        val muxer = MediaMuxer(out.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var started = false
        try {
            val track = muxer.addTrack(plan.format)
            muxer.start()
            started = true
            val info = MediaCodec.BufferInfo()
            readFrames(plan, cancelled, progress) { buffer, size, timeUs ->
                info.set(0, size, timeUs, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                muxer.writeSampleData(track, buffer, info)
            }
            muxer.stop()
            started = false
        } finally {
            if (started) {
                try {
                    muxer.stop()
                } catch (_: Exception) {
                }
            }
            muxer.release()
        }
    }

    private fun copyMp3(plan: Plan, out: File, cancelled: () -> Boolean, progress: (Double) -> Unit) {
        var header: ByteArray? = null
        var frames = 0
        var bytes = 0L
        val places = ArrayList<Long>() // where every 64th frame starts, for the table of contents
        FileOutputStream(out).buffered(256 * 1024).use { file ->
            var chunk = ByteArray(8 * 1024)
            readFrames(plan, cancelled, progress) { buffer, size, _ ->
                if (chunk.size < size) chunk = ByteArray(size)
                buffer.position(0)
                buffer.get(chunk, 0, size)
                if (header == null) {
                    header = infoFrame(chunk, size)
                    header?.let { file.write(it); bytes += it.size }
                }
                if (frames % PLACE_EVERY == 0) places.add(bytes)
                file.write(chunk, 0, size)
                frames++
                bytes += size
            }
        }
        if (frames == 0) throw IllegalStateException("No sound in this part")
        // Now the numbers are known: fill in the information frame (length and places, so seeking is exact).
        header?.let { h ->
            val tag = infoOffset(h)
            val b = ByteBuffer.wrap(h)
            b.position(tag)
            b.put("Xing".toByteArray(Charsets.US_ASCII)).putInt(7).putInt(frames).putInt(bytes.toInt())
            for (i in 0 until 100) {
                val place = places[((frames.toLong() * i / 100) / PLACE_EVERY).toInt().coerceIn(0, places.size - 1)]
                b.put((place * 256 / bytes).toInt().coerceIn(0, 255).toByte())
            }
            RandomAccessFile(out, "rw").use { it.write(h) }
        }
    }

    /** An empty MP3 frame like [first], big enough for the "Xing" information. Null for an unusual header. */
    private fun infoFrame(first: ByteArray, size: Int): ByteArray? {
        if (size < 4 || first[0] != 0xFF.toByte() || (first[1].toInt() and 0xE0) != 0xE0) return null
        val version = (first[1].toInt() shr 3) and 3 // 3 = MPEG1, 2 = MPEG2, 0 = MPEG2.5
        val layer = (first[1].toInt() shr 1) and 3 // 1 = Layer III
        val rateIndex = (first[2].toInt() shr 2) and 3
        if (layer != 1 || version == 1 || rateIndex == 3) return null
        val rate = intArrayOf(44100, 48000, 32000)[rateIndex] / when (version) { 3 -> 1; 2 -> 2; else -> 4 }
        val length = if (version == 3) 144 * 128_000 / rate else 72 * 80_000 / rate
        val frame = ByteArray(length)
        frame[0] = first[0]
        frame[1] = (first[1].toInt() or 1).toByte() // no checksum
        frame[2] = ((9 shl 4) or (rateIndex shl 2)).toByte() // 128 (MPEG1) or 80 kbps, no padding
        frame[3] = first[3]
        return if (infoOffset(frame) + 120 <= length) frame else null
    }

    private fun infoOffset(frame: ByteArray): Int {
        val mpeg1 = (frame[1].toInt() shr 3) and 3 == 3
        val mono = (frame[3].toInt() shr 6) and 3 == 3
        return 4 + if (mpeg1) (if (mono) 17 else 32) else (if (mono) 9 else 17)
    }

    /** Hands over every sound frame of all parts, with its time in the new file. */
    private fun readFrames(
        plan: Plan,
        cancelled: () -> Boolean,
        progress: (Double) -> Unit,
        onFrame: (ByteBuffer, Int, Long) -> Unit,
    ) {
        var buffer = ByteBuffer.allocateDirect(BUFFER)
        var base = 0L
        var lastPercent = -1
        for (part in plan.parts) {
            val extractor = MediaExtractor()
            try {
                extractor.setDataSource(context, part.uri, null)
                val track = audioTrack(extractor) ?: throw IllegalStateException("No sound")
                extractor.selectTrack(track)
                val format = extractor.getTrackFormat(track)
                if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    val need = format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
                    if (need > buffer.capacity()) buffer = ByteBuffer.allocateDirect(need)
                }
                extractor.seekTo(part.startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                var first = -1L
                var last = 0L
                var frameUs = 23_000L
                while (true) {
                    if (cancelled()) throw Cancelled()
                    val time = extractor.sampleTime
                    if (time < 0 || (part.endUs != null && time >= part.endUs)) break
                    if (time + frameUs / 2 < part.startUs) {
                        if (!extractor.advance()) break
                        continue
                    }
                    buffer.clear()
                    val size = extractor.readSampleData(buffer, 0)
                    if (size < 0) break
                    if (first < 0) first = time else if (time > last) frameUs = time - last
                    last = time
                    val at = base + (time - first)
                    onFrame(buffer, size, at)
                    val percent = (at * 100 / plan.totalUs).toInt().coerceIn(0, 100)
                    if (percent != lastPercent) {
                        lastPercent = percent
                        progress(percent / 100.0)
                    }
                    if (!extractor.advance()) break
                }
                if (first >= 0) base += last - first + frameUs
            } finally {
                extractor.release()
            }
        }
    }

    private companion object {
        const val BUFFER = 256 * 1024
        const val PLACE_EVERY = 64
    }
}
