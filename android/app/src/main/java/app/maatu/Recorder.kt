package app.maatu

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

/** Records 16 kHz mono PCM into memory. Nothing is written to disk. */
class Recorder {
    private val pcm = ByteArrayOutputStream()
    @Volatile private var recording = false
    private var worker: Thread? = null

    @SuppressLint("MissingPermission") // the caller checks RECORD_AUDIO
    fun start() {
        val bufferSize = AudioRecord.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val record = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufferSize * 2)
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            throw IllegalStateException("Microphone unavailable")
        }
        pcm.reset()
        recording = true
        record.startRecording()
        worker = thread {
            val buffer = ByteArray(bufferSize)
            // The size cap stops a forgotten recording from growing without limit.
            while (recording && pcm.size() < MAX_BYTES) {
                val read = record.read(buffer, 0, buffer.size)
                if (read > 0) pcm.write(buffer, 0, read) else if (read < 0) break
            }
            record.stop()
            record.release()
        }
    }

    /** Stops and returns the recording as a WAV file in memory. */
    fun stop(): ByteArray {
        recording = false
        worker?.join()
        val data = pcm.toByteArray()
        pcm.reset()
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            .put("RIFF".toByteArray()).putInt(36 + data.size)
            .put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
            .putInt(SAMPLE_RATE).putInt(SAMPLE_RATE * 2).putShort(2).putShort(16)
            .put("data".toByteArray()).putInt(data.size)
        return header.array() + data
    }

    companion object {
        const val SAMPLE_RATE = 16_000
        const val BYTES_PER_SECOND = SAMPLE_RATE * 2
        private const val MAX_BYTES = BYTES_PER_SECOND * 600 // 10 minutes, about 19 MB
    }
}
