package app.maatu

import android.Manifest
import android.accessibilityservice.AccessibilityService
import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipboardManager
import android.content.pm.PackageManager
import android.graphics.PixelFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Toast
import kotlin.concurrent.thread
import kotlin.math.abs

/**
 * Shows the bubble when a text field has focus, records on tap, and types the result into the field.
 * Tap: start, then stop. Long press: push to talk, sending on release (idle), cancel (recording), dismiss (after a failure). Drag: move.
 * With text selected in the field, the recording is a Command Mode edit of that selection.
 */
class MaatuService : AccessibilityService() {
    private enum class State { IDLE, RECORDING, WORKING, FAILED }

    private val main = Handler(Looper.getMainLooper())
    private val recorder = Recorder()
    private var bubble: BubbleView? = null
    private var delivered = false
    private val meter = object : Runnable {
        override fun run() {
            bubble?.level = recorder.level
            if (state == State.RECORDING) main.postDelayed(this, 80)
        }
    }
    private var params: WindowManager.LayoutParams? = null
    private var state = State.IDLE
    private var startedAt = 0L
    private var targetApp: String? = null
    private var selectedText: String? = null
    private var contextBefore: String? = null
    // Kept in memory only, so a failed upload can be retried without speaking again.
    private var lastRequest: Pair<ByteArray, Map<String, String>>? = null

    @SuppressLint("ClickableViewAccessibility")
    override fun onServiceConnected() {
        MicService.start(this)
        val density = resources.displayMetrics.density
        val size = (Prefs.bubbleSize(this) * density).toInt()
        val view = BubbleView(this).apply { visibility = View.GONE }
        val (savedX, savedY) = Prefs.bubblePosition(this)
        val layout = WindowManager.LayoutParams(
            size, size,
            // An accessibility overlay needs no extra permission and stays above the keyboard.
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            // Not focusable: the text field must keep focus while the bubble is tapped.
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            x = if (savedX >= 0) savedX else (12 * density).toInt()
            y = savedY
        }
        view.setOnTouchListener(BubbleTouch(layout))
        getSystemService(WindowManager::class.java).addView(view, layout)
        bubble = view
        params = layout
        render()
    }

    /** One listener for tap, long press and drag, because a drag must not also count as a tap. */
    private inner class BubbleTouch(private val layout: WindowManager.LayoutParams) : View.OnTouchListener {
        private val slop = ViewConfiguration.get(this@MaatuService).scaledTouchSlop
        private var downX = 0f
        private var downY = 0f
        private var startX = 0
        private var startY = 0
        private var dragging = false
        private var longPressed = false
        // Push to talk: the long press started a recording that the release sends.
        private var holding = false
        private val longPress = Runnable {
            longPressed = true
            bubble?.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
            if (state == State.IDLE) {
                startRecording()
                holding = state == State.RECORDING
            } else onLongPress()
        }

        override fun onTouch(view: View, event: MotionEvent): Boolean {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.rawX; downY = event.rawY
                    startX = layout.x; startY = layout.y
                    dragging = false; longPressed = false; holding = false
                    main.postDelayed(longPress, ViewConfiguration.getLongPressTimeout().toLong())
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (!dragging && !longPressed && (abs(dx) > slop || abs(dy) > slop)) {
                        dragging = true
                        main.removeCallbacks(longPress)
                    }
                    if (dragging) {
                        // Gravity is END, so x grows leftwards.
                        layout.x = (startX - dx.toInt()).coerceAtLeast(0)
                        layout.y = startY + dy.toInt()
                        getSystemService(WindowManager::class.java).updateViewLayout(view, layout)
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    main.removeCallbacks(longPress)
                    if (dragging) Prefs.setBubblePosition(this@MaatuService, layout.x, layout.y)
                    else if (holding) {
                        holding = false
                        if (state == State.RECORDING) finishRecording()
                    } else if (!longPressed && event.actionMasked == MotionEvent.ACTION_UP) onTap()
                }
            }
            return true
        }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        val field = focusedField()
        if (field != null) targetApp = field.packageName?.toString()
        val hidden = System.currentTimeMillis() < Prefs.snoozedUntil(this) ||
            Prefs.hiddenApps(this).split(",").any { it.trim().isNotEmpty() && it.trim() == targetApp }
        // Stay visible mid-dictation even if focus moves, so the recording can always be stopped.
        bubble?.visibility = if (state != State.IDLE || (field != null && !hidden)) View.VISIBLE else View.GONE
        // Size can change in settings while the service runs.
        val size = (Prefs.bubbleSize(this) * resources.displayMetrics.density).toInt()
        params?.takeIf { it.width != size }?.let {
            it.width = size; it.height = size
            getSystemService(WindowManager::class.java).updateViewLayout(bubble, it)
        }
        if (state == State.IDLE) render()
    }

    override fun onInterrupt() {}

    override fun onDestroy() {
        if (state == State.RECORDING) recorder.stop()
        bubble?.let { getSystemService(WindowManager::class.java).removeView(it) }
        super.onDestroy()
    }

    private fun focusedField() = findFocus(AccessibilityNodeInfo.FOCUS_INPUT)?.takeIf { it.isEditable }

    private fun selectionOf(field: AccessibilityNodeInfo?): String? {
        if (field == null || field.isPassword || field.isShowingHintText) return null
        val text = field.text?.toString() ?: return null
        val start = field.textSelectionStart
        val end = field.textSelectionEnd
        return if (start in 0 until end && end <= text.length) text.substring(start, end) else null
    }

    private fun onTap() {
        when (state) {
            State.IDLE -> startRecording()
            State.RECORDING -> finishRecording()
            State.FAILED -> lastRequest?.let { (wav, fields) -> send(wav, fields) } ?: setState(State.IDLE)
            State.WORKING -> {}
        }
    }

    private fun onLongPress() {
        when (state) {
            State.IDLE -> {}
            State.RECORDING -> {
                recorder.stop()
                setState(State.IDLE)
                toast(getString(R.string.cancelled))
            }
            State.FAILED -> {
                lastRequest = null
                setState(State.IDLE)
            }
            State.WORKING -> {}
        }
    }

    private fun startRecording() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            return toast(getString(R.string.open_maatu_and_allow_the))
        }
        val field = focusedField()
        selectedText = selectionOf(field)
        // Text before the cursor helps cleanup match names and tone. Password fields are never read.
        contextBefore = field?.takeIf { !it.isPassword && !it.isShowingHintText }?.let { node ->
            val text = node.text?.toString() ?: return@let null
            text.take(node.textSelectionStart.takeIf { it in 0..text.length } ?: text.length).takeLast(1500)
        }
        try {
            recorder.start()
            startedAt = System.currentTimeMillis()
            bubble?.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            setState(State.RECORDING)
        } catch (e: Exception) {
            toast(getString(R.string.microphone_blocked))
        }
    }

    private fun finishRecording() {
        val wav = recorder.stop()
        val audioMs = System.currentTimeMillis() - startedAt
        bubble?.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        // A double tap, not speech.
        if (audioMs < 300) return setState(State.IDLE)
        val fields = mutableMapOf(
            "language" to Prefs.language(this),
            "cleanup" to Prefs.cleanup(this),
            "history" to if (Prefs.historyOn(this)) "on" else "off",
            "device" to "android",
            "app" to (targetApp ?: ""),
            "audio_ms" to audioMs.toString(),
        )
        val command = selectedText
        if (command != null) {
            fields["mode"] = "command"
            fields["selected_text"] = command
        } else {
            Prefs.modeId(this).takeIf { it.isNotEmpty() }?.let { fields["mode_id"] = it }
        }
        contextBefore?.takeIf { it.isNotBlank() }?.let { fields["context_field"] = it }
        send(wav, fields)
    }

    private fun send(wav: ByteArray, fields: Map<String, String>) {
        setState(State.WORKING)
        lastRequest = wav to fields
        if (Prefs.privateMode(this)) return transcribeHere(wav, fields)
        thread {
            val result = runCatching { Gateway.dictate(this, wav, fields) }
            main.post {
                // No network: the phone's own recognizer takes over, without cleanup.
                val offline = result.exceptionOrNull() is OfflineException
                if (offline && OnDevice.supported(this) && fields["mode"] != "command") transcribeHere(wav, fields) else finish(result)
            }
        }
    }

    /** Speech to text on the phone. The audio never leaves it; there is no cleanup and no history. */
    private fun transcribeHere(wav: ByteArray, fields: Map<String, String>) {
        if (fields["mode"] == "command") return finish(Result.failure(java.io.IOException(getString(R.string.editing_selected_text_needs_the))))
        // Recorder.stop() returns a WAV: the recognizer wants the samples after its 44-byte header.
        OnDevice.transcribe(this, wav.copyOfRange(44, wav.size), fields["language"] ?: "auto") { finish(it) }
    }

    private fun finish(result: Result<String>) {
        result.onSuccess {
            lastRequest = null
            setState(State.IDLE)
            if (it.isNotEmpty()) {
                insert(it)
                stamp(it)
            }
        }.onFailure {
            // Keep the audio: tapping the bubble sends it again.
            setState(State.FAILED)
            toast(getString(R.string.dictation_held, it.message ?: getString(R.string.dictation_failed)))
        }
    }

    private fun insert(text: String) {
        // Android 13 and later: type through the field's own input connection, as a keyboard does. The text goes in
        // at the cursor and replaces a selection; formatting and the rest of the field are left alone.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            inputMethod?.currentInputConnection?.let { return it.commitText(text, 1, null) }
        }
        val field = focusedField()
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
        if (field?.performAction(AccessibilityNodeInfo.ACTION_PASTE) != true) toast(getString(R.string.copied_paste_it_where_you))
    }

    /** Shows the postmark for the app the text reached, and remembers it for the home screen. */
    private fun stamp(text: String) {
        val app = targetApp?.let { packageName ->
            runCatching { packageManager.getApplicationLabel(packageManager.getApplicationInfo(packageName, 0)).toString() }.getOrNull()
        } ?: getString(R.string.the_app)
        val now = System.currentTimeMillis()
        Prefs.setLastDelivery(this, Prefs.Delivery(text, app, now))
        bubble?.deliveredTo = app
        bubble?.deliveredAt = java.util.Date(now)
        delivered = true
        render()
        bubble?.announceForAccessibility(getString(R.string.sent_to_app, app))
        main.postDelayed({
            delivered = false
            render()
        }, 1300)
    }

    private fun setState(next: State) {
        state = next
        delivered = false
        if (next == State.RECORDING) main.post(meter)
        render()
    }

    private fun render() {
        val view = bubble ?: return
        val language = Prefs.language(this)
        val editing = state == State.IDLE && selectionOf(focusedField()) != null
        view.language = language
        view.state = when {
            delivered -> BubbleView.State.DELIVERED
            state == State.RECORDING -> BubbleView.State.LISTENING
            state == State.WORKING -> BubbleView.State.WRITING
            state == State.FAILED -> BubbleView.State.HELD
            editing -> BubbleView.State.EDIT
            else -> BubbleView.State.READY
        }
        view.contentDescription = when (view.state) {
            BubbleView.State.READY -> getString(R.string.dictate_in_long_press_to, languageName(language))
            BubbleView.State.EDIT -> getString(R.string.speak_an_edit_for_the)
            BubbleView.State.LISTENING -> getString(R.string.listening_tap_to_send_long)
            BubbleView.State.WRITING -> getString(R.string.writing)
            BubbleView.State.DELIVERED -> getString(R.string.sent_to_app, view.deliveredTo)
            BubbleView.State.HELD -> getString(R.string.not_sent_tap_to_retry)
        }
    }

    private fun languageName(code: String) =
        mapOf("auto" to getString(R.string.any_language), "en" to getString(R.string.english), "kn" to getString(R.string.kannada_name), "mixed" to getString(R.string.kannada_and_english)).getOrElse(code) { code }

    private fun toast(message: String) = Toast.makeText(this, message, Toast.LENGTH_LONG).show()
}
