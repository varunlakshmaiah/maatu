package app.maatu

import android.Manifest
import android.accessibilityservice.AccessibilityService
import android.content.ClipData
import android.content.ClipboardManager
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.TextView
import android.widget.Toast
import kotlin.concurrent.thread

/** Shows the bubble when a text field has focus, records on tap, and types the result into the field. */
class MaatuService : AccessibilityService() {
    private enum class State { IDLE, RECORDING, WORKING }

    private val main = Handler(Looper.getMainLooper())
    private val recorder = Recorder()
    private var bubble: TextView? = null
    private var state = State.IDLE
    private var startedAt = 0L
    private var targetApp: String? = null

    override fun onServiceConnected() {
        MicService.start(this)
        val size = (56 * resources.displayMetrics.density).toInt()
        val view = TextView(this).apply {
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            textSize = 13f
            visibility = View.GONE
            setOnClickListener { onTap() }
            setOnLongClickListener { cycleLanguage(); true }
        }
        val params = WindowManager.LayoutParams(
            size, size,
            // An accessibility overlay needs no extra permission and stays above the keyboard.
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            // Not focusable: the text field must keep focus while the bubble is tapped.
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            x = (12 * resources.displayMetrics.density).toInt()
        }
        getSystemService(WindowManager::class.java).addView(view, params)
        bubble = view
        render()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.packageName == packageName) return
        val field = findFocus(AccessibilityNodeInfo.FOCUS_INPUT)?.takeIf { it.isEditable }
        if (field != null) targetApp = field.packageName?.toString()
        // Stay visible mid-dictation even if focus moves, so the recording can always be stopped.
        bubble?.visibility = if (field != null || state != State.IDLE) View.VISIBLE else View.GONE
    }

    override fun onInterrupt() {}

    override fun onDestroy() {
        if (state == State.RECORDING) recorder.stop()
        bubble?.let { getSystemService(WindowManager::class.java).removeView(it) }
        super.onDestroy()
    }

    private fun onTap() {
        when (state) {
            State.IDLE -> startRecording()
            State.RECORDING -> finishRecording()
            State.WORKING -> {}
        }
    }

    private fun startRecording() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            return toast("Open Maatu and allow the microphone")
        }
        try {
            recorder.start()
            startedAt = System.currentTimeMillis()
            setState(State.RECORDING)
        } catch (e: Exception) {
            toast("${e.message}. Open Maatu once to re-enable the microphone.")
        }
    }

    private fun finishRecording() {
        val wav = recorder.stop()
        // A double tap, not speech.
        if (System.currentTimeMillis() - startedAt < 300) return setState(State.IDLE)
        setState(State.WORKING)
        val fields = mapOf("language" to Prefs.language(this), "device" to "android", "app" to (targetApp ?: ""))
        thread {
            val result = runCatching { Gateway.dictate(this, wav, fields) }
            main.post {
                setState(State.IDLE)
                result.onSuccess { if (it.isNotEmpty()) insert(it) }.onFailure { toast(it.message ?: "Dictation failed") }
            }
        }
    }

    private fun insert(text: String) {
        val field = findFocus(AccessibilityNodeInfo.FOCUS_INPUT)?.takeIf { it.isEditable }
        // Password fields report dots instead of their text, so rewriting the text would destroy it.
        if (field != null && !field.isPassword) {
            val current = if (field.isShowingHintText) "" else field.text?.toString() ?: ""
            val start = field.textSelectionStart.takeIf { it in 0..current.length } ?: current.length
            val end = field.textSelectionEnd.takeIf { it in start..current.length } ?: start
            val args = Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, current.substring(0, start) + text + current.substring(end))
            }
            if (field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)) {
                val cursor = Bundle().apply {
                    putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, start + text.length)
                    putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, start + text.length)
                }
                field.performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, cursor)
                return
            }
        }
        // Fallback: clipboard, pasted for the user when the field allows it.
        getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Maatu", text))
        if (field?.performAction(AccessibilityNodeInfo.ACTION_PASTE) != true) toast("Copied. Paste it where you need it.")
    }

    private fun cycleLanguage() {
        if (state != State.IDLE) return
        val next = Prefs.LANGUAGES[(Prefs.LANGUAGES.indexOf(Prefs.language(this)) + 1) % Prefs.LANGUAGES.size]
        Prefs.setLanguage(this, next)
        render()
    }

    private fun setState(next: State) {
        state = next
        render()
    }

    private fun render() {
        val view = bubble ?: return
        val language = Prefs.language(this)
        val (label, color, description) = when (state) {
            State.IDLE -> Triple(language.uppercase().take(3), 0xFF3F51B5.toInt(), "Start dictation, language $language. Long press to change language.")
            State.RECORDING -> Triple("■", 0xFFD32F2F.toInt(), "Stop dictation")
            State.WORKING -> Triple("…", 0xFF616161.toInt(), "Transcribing")
        }
        view.text = label
        view.contentDescription = description
        view.background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(color)
        }
    }

    private fun toast(message: String) = Toast.makeText(this, message, Toast.LENGTH_LONG).show()
}
