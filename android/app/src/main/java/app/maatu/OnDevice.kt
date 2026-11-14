package app.maatu

import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import java.io.IOException
import kotlin.concurrent.thread

/**
 * Speech to text on the phone, through Android's on-device recognizer: the audio never leaves the phone.
 * Android 13 and later, with a speech service that recognises on device (Google's, on most phones).
 * Every call must be made on the main thread, as SpeechRecognizer requires.
 */
object OnDevice {
    private val main = Handler(Looper.getMainLooper())

    fun supported(context: Context) = Build.VERSION.SDK_INT >= 33 && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    /**
     * The recognizer locale for a Maatu language. Auto uses the phone's language. The phone's own region wins for its
     * own language (English on an Indian phone stays en-IN); otherwise the most common region.
     */
    fun locale(language: String): String? {
        if (language == "auto") return null
        java.util.Locale.getDefault().takeIf { it.language == language }?.let { return it.toLanguageTag() }
        return mapOf(
            "en" to "en-US", "es" to "es-ES", "fr" to "fr-FR", "de" to "de-DE", "it" to "it-IT", "pt" to "pt-BR", "nl" to "nl-NL",
            "pl" to "pl-PL", "sv" to "sv-SE", "tr" to "tr-TR", "ru" to "ru-RU", "uk" to "uk-UA", "ar" to "ar-SA", "hi" to "hi-IN",
            "id" to "id-ID", "vi" to "vi-VN", "ja" to "ja-JP", "ko" to "ko-KR", "zh" to "zh-CN",
        )[language] ?: language
    }

    private fun intent(language: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        locale(language)?.let { putExtra(RecognizerIntent.EXTRA_LANGUAGE, it) }
    }

    /** Transcribes 16 kHz mono 16-bit PCM recorded by [Recorder]. Calls [done] once, on the main thread. */
    fun transcribe(context: Context, pcm: ByteArray, language: String, done: (Result<String>) -> Unit) {
        if (!supported(context) || Build.VERSION.SDK_INT < 33) {
            return done(Result.failure(IOException(context.getString(R.string.offline_speech_needs_android_13))))
        }
        val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        val (source, sink) = ParcelFileDescriptor.createPipe()
        val parts = mutableListOf<String>()
        var finished = false
        lateinit var giveUp: Runnable
        fun finish(result: Result<String>) {
            if (finished) return
            finished = true
            main.removeCallbacks(giveUp)
            recognizer.destroy()
            runCatching { source.close() }
            done(result)
        }
        giveUp = Runnable { finish(Result.failure(IOException(context.getString(R.string.offline_speech_took_too_long)))) }

        recognizer.setRecognitionListener(object : RecognitionListener {
            private fun take(results: Bundle) {
                results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() }?.let { parts += it }
            }
            override fun onSegmentResults(segmentResults: Bundle) = take(segmentResults)
            override fun onEndOfSegmentedSession() = finish(Result.success(parts.joinToString(" ")))
            override fun onResults(results: Bundle) {
                take(results)
                finish(Result.success(parts.joinToString(" ")))
            }
            override fun onError(error: Int) {
                when (error) {
                    // Silence is not a failure: there was nothing to write.
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> finish(Result.success(parts.joinToString(" ")))
                    SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ->
                        finish(Result.failure(IOException(context.getString(R.string.this_language_is_not_downloaded))))
                    else -> finish(Result.failure(IOException(context.getString(R.string.offline_speech_failed_error, error))))
                }
            }
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onPartialResults(partialResults: Bundle?) {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
        })

        recognizer.startListening(intent(language).apply {
            // The recording is fed in rather than heard live: Maatu has already recorded it.
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, source)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, Recorder.SAMPLE_RATE)
            // One session for the whole recording, ending when the audio runs out, so pauses do not cut it short.
            putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
            putExtra(RecognizerIntent.EXTRA_ENABLE_FORMATTING, RecognizerIntent.FORMATTING_OPTIMIZE_QUALITY)
        })
        thread {
            runCatching { ParcelFileDescriptor.AutoCloseOutputStream(sink).use { it.write(pcm) } }
        }
        // Recognition runs faster than real time; this only catches a recognizer that never answers.
        main.postDelayed(giveUp, 30_000L + pcm.size / Recorder.BYTES_PER_SECOND * 1000L)
    }

    enum class Pack { READY, DOWNLOADING, AVAILABLE, UNSUPPORTED }

    /** Whether the language is installed for offline use. Calls back on the main thread. */
    fun pack(context: Context, language: String, done: (Pack) -> Unit) {
        if (!supported(context) || Build.VERSION.SDK_INT < 33) return done(Pack.UNSUPPORTED)
        val wanted = (locale(language) ?: java.util.Locale.getDefault().toLanguageTag()).lowercase()
        fun matches(list: List<String>) = list.any { it.lowercase() == wanted || it.lowercase().substringBefore('-') == wanted.substringBefore('-') && language != "en" }
        val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        recognizer.checkRecognitionSupport(intent(language), context.mainExecutor, object : RecognitionSupportCallback {
            override fun onSupportResult(support: RecognitionSupport) {
                recognizer.destroy()
                done(when {
                    matches(support.installedOnDeviceLanguages) -> Pack.READY
                    matches(support.pendingOnDeviceLanguages) -> Pack.DOWNLOADING
                    matches(support.supportedOnDeviceLanguages) -> Pack.AVAILABLE
                    else -> Pack.UNSUPPORTED
                })
            }
            override fun onError(error: Int) {
                recognizer.destroy()
                done(Pack.UNSUPPORTED)
            }
        })
    }

    /** Asks the speech service to download the language for offline use. */
    fun download(context: Context, language: String) {
        if (!supported(context) || Build.VERSION.SDK_INT < 33) return
        val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        recognizer.triggerModelDownload(intent(language))
        main.postDelayed({ recognizer.destroy() }, 5_000)
    }
}
