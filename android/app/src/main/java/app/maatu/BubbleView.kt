package app.maatu

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.provider.Settings
import android.view.View
import android.view.animation.LinearInterpolator
import java.util.Date

/**
 * The floating bubble, drawn rather than assembled so every state reads at 44dp over any app:
 * ink with a microphone when ready, live red while listening, an ink ring while writing,
 * a postmark when the text lands, amber with a retry arrow when it did not.
 */
class BubbleView(context: Context) : View(context) {
    enum class State { READY, EDIT, LISTENING, WRITING, DELIVERED, HELD }

    var state = State.READY
        set(value) {
            field = value
            if (value == State.WRITING) spinner.start() else spinner.cancel()
            invalidate()
        }
    /** Shown in the small badge: the language the next dictation uses. */
    var language = "auto"
        set(value) { field = value; invalidate() }
    /** 0 to 1, drawn as a ring that grows with the voice. */
    var level = 0f
        set(value) { field = value; if (state == State.LISTENING) invalidate() }
    var deliveredTo = ""
    var deliveredAt = Date()

    private val density = resources.displayMetrics.density
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val badgeText = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        color = context.getColor(R.color.bubble_ink)
    }
    private val mic: Drawable = context.getDrawable(R.drawable.ic_mic)!!.mutate()
    private val edit: Drawable = context.getDrawable(R.drawable.ic_edit)!!.mutate()
    private val retry: Drawable = context.getDrawable(R.drawable.ic_retry)!!.mutate()
    private val postmark = PostmarkView(context)
    private var sweep = 0f
    private val reduceMotion = Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    private val spinner = ValueAnimator.ofFloat(0f, 360f).apply {
        duration = 900
        repeatCount = ValueAnimator.INFINITE
        interpolator = LinearInterpolator()
        addUpdateListener { sweep = it.animatedValue as Float; invalidate() }
    }

    override fun onDraw(canvas: Canvas) {
        val size = minOf(width, height).toFloat()
        val cx = width / 2f
        val cy = height / 2f
        // A margin inside the window leaves room for the level ring and the shadow-free edge.
        val radius = size / 2 - 5 * density

        when (state) {
            State.READY, State.EDIT -> {
                disc(canvas, cx, cy, radius, R.color.bubble_ink)
                icon(canvas, if (state == State.EDIT) edit else mic, cx, cy, radius)
                if (state == State.READY && language != "auto") badge(canvas, cx, cy, radius)
            }
            State.LISTENING -> {
                // Postage red is reserved for this one state: the microphone is live.
                stroke.color = context.getColor(R.color.bubble_live)
                stroke.alpha = 110
                stroke.strokeWidth = 2.5f * density
                canvas.drawCircle(cx, cy, radius - 2 * density + level * 5 * density, stroke)
                disc(canvas, cx, cy, radius - 3 * density, R.color.bubble_live)
                fill.color = 0xFFFFFFFF.toInt()
                val square = radius * 0.32f
                canvas.drawRoundRect(RectF(cx - square, cy - square, cx + square, cy + square), 3 * density, 3 * density, fill)
            }
            State.WRITING -> {
                disc(canvas, cx, cy, radius, R.color.bubble_ink)
                stroke.color = 0xFFFFFFFF.toInt()
                stroke.alpha = 255
                stroke.strokeWidth = 2.5f * density
                val inner = radius * 0.5f
                val start = if (reduceMotion) 0f else sweep
                canvas.drawArc(RectF(cx - inner, cy - inner, cx + inner, cy + inner), start, 270f, false, stroke)
            }
            State.DELIVERED -> {
                disc(canvas, cx, cy, radius, R.color.bubble_paper)
                postmark.color = context.getColor(R.color.bubble_ink)
                postmark.destination = deliveredTo
                postmark.date = deliveredAt
                val inset = (radius * 0.18f).toInt()
                postmark.layout(0, 0, (2 * radius).toInt() - 2 * inset, (2 * radius).toInt() - 2 * inset)
                canvas.save()
                canvas.translate(cx - radius + inset, cy - radius + inset)
                postmark.draw(canvas)
                canvas.restore()
            }
            State.HELD -> {
                disc(canvas, cx, cy, radius, R.color.bubble_held)
                icon(canvas, retry, cx, cy, radius)
            }
        }
    }

    private fun disc(canvas: Canvas, cx: Float, cy: Float, radius: Float, color: Int) {
        fill.color = context.getColor(color)
        // A soft, offset shadow lifts the bubble off app backgrounds that share its blue.
        fill.setShadowLayer(3 * density, 0f, 1.5f * density, 0x55000000)
        canvas.drawCircle(cx, cy, radius, fill)
        fill.clearShadowLayer()
    }

    init {
        // Shadow layers on shapes need software rendering.
        setLayerType(LAYER_TYPE_SOFTWARE, null)
    }

    private fun icon(canvas: Canvas, drawable: Drawable, cx: Float, cy: Float, radius: Float) {
        val half = (radius * 0.5f).toInt()
        drawable.setTint(0xFFFFFFFF.toInt())
        drawable.setBounds((cx - half).toInt(), (cy - half).toInt(), (cx + half).toInt(), (cy + half).toInt())
        drawable.draw(canvas)
    }

    /** A small paper badge at the lower right naming the language, when it is not auto-detect. */
    private fun badge(canvas: Canvas, cx: Float, cy: Float, radius: Float) {
        val label = mapOf("en" to "EN", "kn" to "ಕ", "mixed" to "ಕ+E").getOrElse(language) { language.uppercase().take(2) }
        val bx = cx + radius * 0.68f
        val by = cy + radius * 0.68f
        val br = radius * 0.42f
        fill.color = context.getColor(R.color.bubble_paper)
        canvas.drawCircle(bx, by, br, fill)
        badgeText.textSize = br * (if (label.length > 2) 0.72f else 0.95f)
        canvas.drawText(label, bx, by - (badgeText.descent() + badgeText.ascent()) / 2, badgeText)
    }

    override fun onDetachedFromWindow() {
        spinner.cancel()
        super.onDetachedFromWindow()
    }
}
