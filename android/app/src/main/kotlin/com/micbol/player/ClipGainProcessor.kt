package com.micbol.player

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer

/**
 * Volume and fade in / fade out for ONE piece of an export (S5).
 *
 * Media3's own GainProcessor is not used: on 16-bit sound it lets loud samples wrap around (a harsh crackle) when the
 * volume goes above 100 %. Here every sample is clamped instead.
 *
 * [forceEncode]: stay active even at 100 % with no fades, so the piece is re-encoded at the chosen quality instead
 * of being copied as it is.
 */
@OptIn(UnstableApi::class)
class ClipGainProcessor(
    private val fadeInUs: Long,
    private val fadeOutUs: Long,
    private val lengthUs: Long,
    private val gain: Float,
    private val forceEncode: Boolean,
) : BaseAudioProcessor() {
    /** Frames (one sample per channel) handled since this piece started. */
    private var frame = 0L

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        val encoding = inputAudioFormat.encoding
        if (encoding != C.ENCODING_PCM_16BIT && encoding != C.ENCODING_PCM_FLOAT) {
            throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }
        val works = forceEncode || gain != 1f || fadeInUs > 0 || fadeOutUs > 0
        return if (works) inputAudioFormat else AudioProcessor.AudioFormat.NOT_SET
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val format = inputAudioFormat
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return
        val out = replaceOutputBuffer(remaining)
        val channels = format.channelCount
        val rate = format.sampleRate
        val pcm16 = format.encoding == C.ENCODING_PCM_16BIT
        val frameBytes = format.bytesPerFrame
        while (inputBuffer.remaining() >= frameBytes) {
            val g = gainAt(frame, rate)
            for (c in 0 until channels) {
                if (pcm16) {
                    val v = inputBuffer.getShort() * g
                    out.putShort(v.coerceIn(Short.MIN_VALUE.toFloat(), Short.MAX_VALUE.toFloat()).toInt().toShort())
                } else {
                    out.putFloat((inputBuffer.getFloat() * g).coerceIn(-1f, 1f))
                }
            }
            frame++
        }
        // A broken last frame can't happen with Media3 (it checks); skip it to be safe.
        inputBuffer.position(inputBuffer.limit())
        out.flip()
    }

    private fun gainAt(frame: Long, rate: Int): Float {
        if (rate <= 0) return gain
        val t = frame * 1_000_000L / rate
        var f = 1f
        if (fadeInUs > 0 && t < fadeInUs) f *= t.toFloat() / fadeInUs
        if (fadeOutUs > 0 && lengthUs > 0) {
            val left = lengthUs - t
            if (left < fadeOutUs) f *= (left.coerceAtLeast(0L)).toFloat() / fadeOutUs
        }
        return gain * f
    }

    // Media3 has two flush hooks (old and new); reset the counter in both so each piece starts at 0.
    override fun onFlush(streamMetadata: AudioProcessor.StreamMetadata) {
        frame = 0
    }

    @Deprecated("Older Media3 flush hook")
    override fun onFlush() {
        frame = 0
    }

    override fun onReset() {
        frame = 0
    }
}
