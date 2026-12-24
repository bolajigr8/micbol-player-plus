package com.micbol.player

import java.io.Closeable
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel

/**
 * The fastest way to cut and join: reads where the sound sits in an MP4/M4A or MP3 file and copies those bytes in big
 * blocks. No decoding, no loss: hours of sound in seconds. No Android classes here, only files.
 * Files it doesn't understand give null ([cutterFor]); then AudioCopier / AudioExporter do the work.
 */
interface FileCut {
    val extension: String
    val totalUs: Long
    val bytes: Long
    fun write(out: File, cancelled: () -> Boolean, progress: (Double) -> Unit)
}

class FilePart(val channel: FileChannel, val startUs: Long, val endUs: Long?)

class CutCancelled : Exception()

/** All parts must be of one kind (same codec settings), otherwise null. */
fun cutterFor(parts: List<FilePart>): FileCut? = try {
    Mp4Cut.plan(parts) ?: Mp3Cut.plan(parts)
} catch (_: IOException) {
    null
} catch (_: RuntimeException) {
    null // a damaged or unusual file: let the slower ways try
}

private fun FileChannel.readFully(at: Long, size: Int): ByteBuffer {
    val buffer = ByteBuffer.allocate(size)
    var position = at
    while (buffer.hasRemaining()) {
        val n = read(buffer, position)
        if (n < 0) throw IOException("File ends too early")
        position += n
    }
    buffer.flip()
    return buffer
}

/** A run of bytes of one source. */
private class Run(val channel: FileChannel, val offset: Long, val size: Long)

/** Copies [runs] with large reads, also when they are many small neighbours. */
private fun copyRuns(runs: List<Run>, out: FileChannel, total: Long, cancelled: () -> Boolean, progress: (Double) -> Unit) {
    val block = ByteBuffer.allocateDirect(1 shl 20)
    var written = 0L
    var lastPercent = -1
    fun flush() {
        block.flip()
        written += block.remaining()
        while (block.hasRemaining()) out.write(block)
        block.clear()
        if (cancelled()) throw CutCancelled()
        val percent = if (total <= 0) 100 else (written * 100 / total).toInt()
        if (percent != lastPercent) {
            lastPercent = percent
            progress(percent / 100.0)
        }
    }
    for (run in runs) {
        var at = run.offset
        var left = run.size
        while (left > 0) {
            if (!block.hasRemaining()) flush()
            val want = minOf(left, block.remaining().toLong()).toInt()
            block.limit(block.position() + want)
            val n = run.channel.read(block, at)
            block.limit(block.capacity())
            if (n < 0) throw IOException("File ends too early")
            at += n
            left -= n
        }
    }
    flush()
}

// ---- MP4 / M4A -----------------------------------------------------------------------------------------------------

private class Mp4Cut(
    private val runs: List<Run>,
    private val sizes: IntArray,
    private val durations: IntArray,
    private val timescale: Int,
    private val stsd: ByteArray,
) : FileCut {
    override val extension = "m4a"
    private val ticks = durations.fold(0L) { sum, d -> sum + d }
    override val totalUs = ticks * 1_000_000 / timescale
    override val bytes = runs.fold(0L) { sum, r -> sum + r.size }

    override fun write(out: File, cancelled: () -> Boolean, progress: (Double) -> Unit) {
        FileOutputStream(out).channel.use { file ->
            val ftyp = box("ftyp") { ascii("M4A "); int(0x200); ascii("M4A "); ascii("mp42"); ascii("isom") }
            val long = bytes > 3_900_000_000L
            val headerSize = if (long) 16 else 8
            // The index goes first (players and sharing apps open the file faster); its size doesn't depend on offsets.
            val indexSize = index(0, long).size
            val start = ftyp.size.toLong() + indexSize + headerSize
            file.write(ByteBuffer.wrap(ftyp))
            file.write(ByteBuffer.wrap(index(start, long)))
            val header = ByteBuffer.allocate(headerSize)
            if (long) header.putInt(1) else header.putInt((bytes + 8).toInt())
            header.put("mdat".toByteArray(Charsets.US_ASCII))
            if (long) header.putLong(bytes + 16)
            header.flip()
            file.write(header)
            copyRuns(runs, file, bytes, cancelled, progress)
        }
    }

    private fun index(mdat: Long, long: Boolean): ByteArray {
        val count = sizes.size
        val chunks = (count + PER_CHUNK - 1) / PER_CHUNK
        val lastChunk = count - (chunks - 1) * PER_CHUNK
        val movieMs = (totalUs / 1000)
        return box("moov") {
            raw(box("mvhd") {
                int(0); int(0); int(0); int(1000); int(movieMs.toInt())
                int(0x00010000); short(0x0100); zeros(10); matrix(); zeros(24); int(2)
            })
            raw(box("trak") {
                raw(box("tkhd") {
                    int(7); int(0); int(0); int(1); int(0); int(movieMs.toInt())
                    zeros(8); short(0); short(0); short(0x0100); short(0); matrix(); int(0); int(0)
                })
                raw(box("mdia") {
                    raw(box("mdhd") { int(0x01000000); long(0); long(0); int(timescale); long(ticks); short(0x55C4); short(0) })
                    raw(box("hdlr") { int(0); int(0); ascii("soun"); zeros(12); ascii("Sound"); byte(0) })
                    raw(box("minf") {
                        raw(box("smhd") { zeros(8) })
                        raw(box("dinf") { raw(box("dref") { int(0); int(1); raw(box("url ") { int(1) }) }) })
                        raw(box("stbl") {
                            raw(stsd)
                            raw(box("stts") {
                                int(0)
                                val groups = ArrayList<IntArray>()
                                for (d in durations) {
                                    val last = groups.lastOrNull()
                                    if (last != null && last[1] == d) last[0]++ else groups.add(intArrayOf(1, d))
                                }
                                int(groups.size)
                                for (g in groups) { int(g[0]); int(g[1]) }
                            })
                            raw(box("stsc") {
                                int(0)
                                val uneven = chunks > 1 && lastChunk != PER_CHUNK
                                int(if (uneven) 2 else 1)
                                int(1); int(if (chunks == 1) count else PER_CHUNK); int(1)
                                if (uneven) { int(chunks); int(lastChunk); int(1) }
                            })
                            raw(box("stsz") { int(0); int(0); int(count); for (s in sizes) int(s) })
                            raw(box(if (long) "co64" else "stco") {
                                int(0)
                                int(chunks)
                                var at = mdat
                                for (i in 0 until count) {
                                    if (i % PER_CHUNK == 0) { if (long) long(at) else int(at.toInt()) }
                                    at += sizes[i]
                                }
                            })
                        })
                    })
                })
            })
        }
    }

    /** What we need to know about the sound track of one file. */
    private class Track(
        val timescale: Int,
        val stsd: ByteArray,
        val sizes: IntArray,
        val durations: IntArray,
        val offsets: LongArray,
        /** Time of the first frame (edit list), in ticks. */
        val firstTick: Long,
    )

    private class Writer {
        private var data = ByteArray(1024)
        private var size = 0
        private fun room(n: Int) {
            if (size + n > data.size) data = data.copyOf(maxOf(data.size * 2, size + n))
        }
        fun byte(v: Int) { room(1); data[size++] = v.toByte() }
        fun short(v: Int) { byte(v shr 8); byte(v) }
        fun int(v: Int) {
            room(4)
            data[size] = (v ushr 24).toByte()
            data[size + 1] = (v ushr 16).toByte()
            data[size + 2] = (v ushr 8).toByte()
            data[size + 3] = v.toByte()
            size += 4
        }
        fun long(v: Long) { int((v ushr 32).toInt()); int(v.toInt()) }
        fun zeros(n: Int) { room(n); repeat(n) { data[size++] = 0 } }
        fun ascii(s: String) = raw(s.toByteArray(Charsets.US_ASCII))
        fun raw(b: ByteArray) { room(b.size); b.copyInto(data, size); size += b.size }
        fun matrix() { int(0x10000); zeros(12); int(0x10000); zeros(12); int(0x40000000) }
        fun done() = data.copyOf(size)
    }

    companion object {
        private const val PER_CHUNK = 43 // about a second
        private const val MAX_INDEX = 96L * 1024 * 1024

        private fun box(type: String, fill: Writer.() -> Unit): ByteArray {
            val body = Writer().apply(fill).done()
            val out = ByteBuffer.allocate(8 + body.size)
            out.putInt(8 + body.size).put(type.toByteArray(Charsets.US_ASCII)).put(body)
            return out.array()
        }

        fun plan(parts: List<FilePart>): FileCut? {
            val tracks = HashMap<FileChannel, Track>()
            val runs = ArrayList<Run>()
            val ranges = ArrayList<Triple<Track, Int, Int>>()
            var first: Track? = null
            for (part in parts) {
                val track = tracks[part.channel] ?: (read(part.channel) ?: return null).also { tracks[part.channel] = it }
                if (first == null) first = track
                if (track.timescale != first.timescale || !track.stsd.contentEquals(first.stsd)) return null
                val start = part.startUs * track.timescale / 1_000_000 - track.firstTick
                val end = part.endUs?.let { it * track.timescale / 1_000_000 - track.firstTick } ?: Long.MAX_VALUE
                var tick = 0L
                var from = -1
                var to = track.sizes.size
                for (i in track.sizes.indices) {
                    if (from < 0 && tick + track.durations[i] / 2 >= start) from = i
                    if (tick >= end) { to = i; break }
                    tick += track.durations[i]
                }
                if (from < 0 || to <= from) return null
                ranges.add(Triple(track, from, to))
                var i = from
                while (i < to) {
                    val offset = track.offsets[i]
                    var next = offset
                    while (i < to && track.offsets[i] == next) next += track.sizes[i++]
                    runs.add(Run(part.channel, offset, next - offset))
                }
            }
            val count = ranges.sumOf { it.third - it.second }
            val sizes = IntArray(count)
            val durations = IntArray(count)
            var at = 0
            for ((track, from, to) in ranges) {
                track.sizes.copyInto(sizes, at, from, to)
                track.durations.copyInto(durations, at, from, to)
                at += to - from
            }
            return Mp4Cut(runs, sizes, durations, first!!.timescale, first.stsd)
        }

        private fun read(file: FileChannel): Track? {
            val size = file.size()
            var at = 0L
            var moov: ByteBuffer? = null
            while (at + 8 <= size) {
                val head = file.readFully(at, 8)
                var length = head.int.toLong() and 0xFFFFFFFFL
                val type = head.int
                var header = 8
                if (length == 1L) {
                    length = file.readFully(at + 8, 8).long
                    header = 16
                } else if (length == 0L) {
                    length = size - at
                }
                if (at == 0L && type != FTYP && type != MOOV && type != MDAT && type != FREE && type != WIDE) return null
                if (length < header) return null
                if (type == MOOF) return null // in fragments: the index is spread over the file
                if (type == MOOV) {
                    if (length > MAX_INDEX) return null
                    moov = file.readFully(at + header, (length - header).toInt())
                    break
                }
                at += length
            }
            val index = moov ?: return null
            if (find(index, "mvex") != null) return null
            return children(index, "trak").firstNotNullOfOrNull { track(it) }
        }

        private fun track(trak: ByteBuffer): Track? {
            val mdia = find(trak, "mdia") ?: return null
            val hdlr = find(mdia, "hdlr") ?: return null
            if (hdlr.getInt(8) != SOUN) return null
            val mdhd = find(mdia, "mdhd") ?: return null
            val timescale = if (mdhd.get(0).toInt() == 1) mdhd.getInt(20) else mdhd.getInt(12)
            if (timescale <= 0) return null
            val stbl = find(mdia, "minf")?.let { find(it, "stbl") } ?: return null

            val stsdBody = find(stbl, "stsd") ?: return null
            if (stsdBody.getInt(4) != 1 || stsdBody.getInt(12) != MP4A) return null
            val stsd = ByteBuffer.allocate(8 + stsdBody.remaining())
                .putInt(8 + stsdBody.remaining()).put("stsd".toByteArray(Charsets.US_ASCII)).put(stsdBody.duplicate()).array()

            val stsz = find(stbl, "stsz") ?: return null
            val same = stsz.getInt(4)
            val count = stsz.getInt(8)
            if (count <= 0) return null
            val sizes = IntArray(count) { if (same > 0) same else stsz.getInt(12 + it * 4) }

            val stts = find(stbl, "stts") ?: return null
            val durations = IntArray(count)
            var n = 0
            for (g in 0 until stts.getInt(4)) {
                val repeat = stts.getInt(8 + g * 8)
                val ticks = stts.getInt(12 + g * 8)
                repeat(repeat) { if (n < count) durations[n++] = ticks }
            }
            while (n in 1 until count) { durations[n] = durations[n - 1]; n++ }

            val stco = find(stbl, "stco")
            val co64 = find(stbl, "co64")
            val chunks = (stco ?: co64 ?: return null).getInt(4)
            val stsc = find(stbl, "stsc") ?: return null
            val groups = stsc.getInt(4)
            val offsets = LongArray(count)
            var sample = 0
            for (g in 0 until groups) {
                val from = stsc.getInt(8 + g * 12) - 1
                val perChunk = stsc.getInt(12 + g * 12)
                val until = if (g + 1 < groups) stsc.getInt(8 + (g + 1) * 12) - 1 else chunks
                for (c in from until until) {
                    var at = if (stco != null) stco.getInt(8 + c * 4).toLong() and 0xFFFFFFFFL else co64!!.getLong(8 + c * 8)
                    for (k in 0 until perChunk) {
                        if (sample >= count) break
                        offsets[sample] = at
                        at += sizes[sample++]
                    }
                }
            }
            if (sample < count) return null
            return Track(timescale, stsd, sizes, durations, offsets, firstTick(trak, timescale))
        }

        /** Edit list: how far the first frame sits from time 0 (usually the encoder's start-up samples, a little before 0). */
        private fun firstTick(trak: ByteBuffer, timescale: Int): Long {
            val elst = find(trak, "edts")?.let { find(it, "elst") } ?: return 0
            if (elst.get(0).toInt() != 0) return 0
            for (i in 0 until elst.getInt(4)) {
                val media = elst.getInt(8 + i * 12 + 4)
                if (media >= 0) return if (media < timescale) -media.toLong() else 0
            }
            return 0
        }

        private fun find(parent: ByteBuffer, type: String) = children(parent, type).firstOrNull()

        private fun children(parent: ByteBuffer, type: String): List<ByteBuffer> {
            val wanted = ByteBuffer.wrap(type.toByteArray(Charsets.US_ASCII)).int
            val out = ArrayList<ByteBuffer>()
            var at = 0
            while (at + 8 <= parent.limit()) {
                val size = parent.getInt(at)
                if (size < 8 || at + size > parent.limit()) break
                if (parent.getInt(at + 4) == wanted) {
                    val child = parent.duplicate()
                    child.position(at + 8)
                    child.limit(at + size)
                    out.add(child.slice())
                }
                at += size
            }
            return out
        }

        private const val FTYP = 0x66747970
        private const val MOOV = 0x6D6F6F76
        private const val MOOF = 0x6D6F6F66
        private const val MDAT = 0x6D646174
        private const val FREE = 0x66726565
        private const val WIDE = 0x77696465
        private const val SOUN = 0x736F756E
        private const val MP4A = 0x6D703461
    }
}

// ---- MP3 -----------------------------------------------------------------------------------------------------------

private class Mp3Cut(
    private val runs: List<Run>,
    private val frames: Int,
    /** Where every [PLACE_EVERY]th frame starts in the new file, without the information frame. */
    private val places: LongArray,
    private val info: ByteArray,
    private val tagAt: Int,
    override val totalUs: Long,
) : FileCut {
    override val extension = "mp3"
    override val bytes = runs.fold(0L) { sum, r -> sum + r.size }

    override fun write(out: File, cancelled: () -> Boolean, progress: (Double) -> Unit) {
        // The "Xing" information frame: length and places, so players show the right time and jump exactly.
        val all = bytes + info.size
        val b = ByteBuffer.wrap(info)
        b.position(tagAt)
        b.put("Xing".toByteArray(Charsets.US_ASCII)).putInt(7).putInt(frames).putInt(all.toInt())
        for (i in 0 until 100) {
            val place = places[((frames.toLong() * i / 100) / PLACE_EVERY).toInt().coerceIn(0, places.size - 1)] + info.size
            b.put((place * 256 / all).toInt().coerceIn(0, 255).toByte())
        }
        FileOutputStream(out).channel.use { file ->
            file.write(ByteBuffer.wrap(info))
            copyRuns(runs, file, bytes, cancelled, progress)
        }
    }

    /** One MP3 frame header. */
    private class Header(val version: Int, val rate: Int, val mono: Boolean, val size: Int, val samples: Int, val raw: Int)

    companion object {
        private const val PLACE_EVERY = 64

        /** Goes through a file frame by frame with big reads. */
        private class Walker(private val file: FileChannel) {
            private val block = ByteBuffer.allocateDirect(1 shl 20)
            private var blockAt = 0L
            val length = file.size()

            init {
                block.limit(0)
            }

            /** 4 bytes at [at], or null at the end. */
            fun int(at: Long): Int? {
                if (at + 4 > length) return null
                if (at < blockAt || at + 4 > blockAt + block.limit()) {
                    block.clear()
                    blockAt = at
                    while (block.hasRemaining()) if (file.read(block, at + block.position()) < 0) break
                    block.flip()
                    if (block.limit() < 4) return null
                }
                return block.getInt((at - blockAt).toInt())
            }
        }

        private fun header(v: Int?): Header? {
            if (v == null || (v ushr 21) != 0x7FF) return null
            val version = (v ushr 19) and 3
            if (version == 1 || ((v ushr 17) and 3) != 1) return null // Layer III only
            val bits = (v ushr 12) and 15
            val rateIndex = (v ushr 10) and 3
            if (bits == 0 || bits == 15 || rateIndex == 3) return null
            val rate = intArrayOf(44100, 48000, 32000)[rateIndex] / when (version) { 3 -> 1; 2 -> 2; else -> 4 }
            val kbps = (if (version == 3) KBPS_1 else KBPS_2)[bits - 1]
            val padding = (v ushr 9) and 1
            val size = (if (version == 3) 144 else 72) * kbps * 1000 / rate + padding
            return Header(version, rate, (v ushr 6) and 3 == 3, size, if (version == 3) 1152 else 576, v)
        }

        fun plan(parts: List<FilePart>): FileCut? {
            val runs = ArrayList<Run>()
            val places = ArrayList<Long>()
            var first: Header? = null
            var frames = 0
            var outAt = 0L
            for (part in parts) {
                val walker = Walker(part.channel)
                var at = firstFrame(walker) ?: return null
                val kind = header(walker.int(at))!!
                if (first == null) first = kind
                if (kind.version != first.version || kind.rate != first.rate || kind.mono != first.mono) return null
                if (isInfoFrame(walker, at, kind)) at += kind.size
                var samples = 0L
                val frameUs = kind.samples * 1_000_000L / kind.rate
                var runStart = -1L
                while (true) {
                    var h = header(walker.int(at))
                    if (h == null || h.rate != kind.rate || h.version != kind.version) {
                        // Damaged spot or a tag: close the run, look a little further for the next frame.
                        val again = resync(walker, at + 1, kind) ?: break
                        if (runStart >= 0) {
                            runs.add(Run(part.channel, runStart, at - runStart))
                            runStart = again
                        }
                        at = again
                        h = header(walker.int(at))!!
                    }
                    val timeUs = samples * 1_000_000 / kind.rate
                    if (part.endUs != null && timeUs >= part.endUs) break
                    if (at + h.size > walker.length) break
                    if (timeUs + frameUs / 2 >= part.startUs) {
                        if (runStart < 0) runStart = at
                        if (frames % PLACE_EVERY == 0) places.add(outAt)
                        frames++
                        outAt += h.size
                    }
                    samples += h.samples
                    at += h.size
                }
                if (runStart < 0) return null
                runs.add(Run(part.channel, runStart, at - runStart))
            }
            val kind = first ?: return null
            if (frames == 0) return null
            // An empty frame of the same kind, 128 kbit/s (or 80), to carry the information.
            val size = if (kind.version == 3) 144 * 128_000 / kind.rate else 72 * 80_000 / kind.rate
            val info = ByteArray(size)
            val raw = (kind.raw and 0xFFFF0DFF.toInt()) or (9 shl 12) or (1 shl 16)
            ByteBuffer.wrap(info).putInt(raw)
            val tagAt = 4 + if (kind.version == 3) (if (kind.mono) 17 else 32) else (if (kind.mono) 9 else 17)
            if (tagAt + 116 > size) return null
            return Mp3Cut(runs, frames, places.toLongArray(), info, tagAt, frames.toLong() * kind.samples * 1_000_000 / kind.rate)
        }

        private fun firstFrame(walker: Walker): Long? {
            var at = 0L
            val start = walker.int(0) ?: return null
            if (start ushr 8 == 0x494433) { // "ID3": skip the tag (may hold a big picture)
                val size = walker.int(6) ?: return null
                at = 10L + ((size ushr 24 and 0x7F) shl 21) + ((size ushr 16 and 0x7F) shl 14) +
                    ((size ushr 8 and 0x7F) shl 7) + (size and 0x7F)
            }
            for (i in 0 until 128 * 1024) if (isChain(walker, at + i, null)) return at + i
            return null
        }

        private fun resync(walker: Walker, from: Long, kind: Header): Long? {
            for (i in 0 until 64 * 1024) if (isChain(walker, from + i, kind)) return from + i
            return null
        }

        /** Three frames in a row (or the end of the file after one): really MP3, not a chance pattern. */
        private fun isChain(walker: Walker, from: Long, kind: Header?): Boolean {
            var at = from
            var like = kind
            for (n in 0 until 3) {
                val h = header(walker.int(at)) ?: return false
                if (like != null && (h.rate != like.rate || h.version != like.version)) return false
                like = h
                at += h.size
                if (n > 0 && at >= walker.length) return true
            }
            return true
        }

        private fun isInfoFrame(walker: Walker, at: Long, h: Header): Boolean {
            val tag = walker.int(at + 4 + if (h.version == 3) (if (h.mono) 17 else 32) else (if (h.mono) 9 else 17))
            return tag == 0x58696E67 || tag == 0x496E666F || walker.int(at + 36) == 0x56425249 // Xing, Info, VBRI
        }

        private val KBPS_1 = intArrayOf(32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320)
        private val KBPS_2 = intArrayOf(8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160)
    }
}

/** Opens each source once and closes them all. */
class OpenSources : Closeable {
    private val open = ArrayList<FileInputStream>()
    fun add(stream: FileInputStream): FileChannel {
        open.add(stream)
        return stream.channel
    }

    override fun close() = open.forEach {
        try {
            it.close()
        } catch (_: IOException) {
        }
    }
}
