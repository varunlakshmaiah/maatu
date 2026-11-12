package app.maatu

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.util.AttributeSet
import android.view.View
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * The signature: a double-ring postmark with the destination on the upper arc, the language on the lower one
 * and the time in the middle. Below 50dp the arcs would be unreadable, so a small postmark keeps only rings and time.
 */
class PostmarkView @JvmOverloads constructor(context: Context, attrs: AttributeSet? = null) : View(context, attrs) {
    var destination = ""
        set(value) { field = value; contentDescription = context.getString(R.string.delivered_to_at, value, time()); invalidate() }
    var caption = ""
        set(value) { field = value; invalidate() }
    var date: Date = Date()
        set(value) { field = value; contentDescription = context.getString(R.string.delivered_to_at, destination, time()); invalidate() }
    /** Rings only: the empty slot where a postmark will be, before anything has been delivered. */
    var blank = false
        set(value) { field = value; contentDescription = null; invalidate() }
    var color: Int = context.getColor(R.color.stamp)
        set(value) { field = value; paint.color = value; text.color = value; invalidate() }

    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = this@PostmarkView.color }
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = this@PostmarkView.color
        textAlign = Paint.Align.CENTER
        // Condensed caps, as franking machines print them.
        typeface = Typeface.create("sans-serif-condensed", Typeface.BOLD)
    }
    private val arc = Path()

    private fun time() = SimpleDateFormat("HH:mm", Locale.getDefault()).format(date)

    override fun onDraw(canvas: Canvas) {
        val size = minOf(width, height).toFloat()
        val density = resources.displayMetrics.density
        val arcs = size >= 50 * density
        val cx = width / 2f
        val cy = height / 2f
        canvas.save()
        canvas.rotate(-7f, cx, cy)

        paint.strokeWidth = maxOf(1.2f * density, size * 0.032f)
        canvas.drawCircle(cx, cy, size / 2 - paint.strokeWidth / 2, paint)
        paint.strokeWidth = maxOf(0.7f * density, size * 0.014f)
        canvas.drawCircle(cx, cy, size / 2 - size * (if (arcs) 0.2f else 0.12f), paint)

        if (blank) {
            canvas.restore()
            return
        }
        if (arcs) {
            val radius = size * 0.36f
            val oval = RectF(cx - radius, cy - radius, cx + radius, cy + radius)
            text.textSize = size * 0.11f
            text.letterSpacing = 0.12f
            arc.reset()
            arc.addArc(oval, 180f, 180f)
            canvas.drawTextOnPath(destination.uppercase(Locale.getDefault()).take(16), arc, 0f, 0f, text)
            // The lower arc runs right to left along the circle, so it is drawn on a reversed path to read upright.
            val lower = RectF(cx - radius - text.textSize * 0.75f, cy - radius - text.textSize * 0.75f, cx + radius + text.textSize * 0.75f, cy + radius + text.textSize * 0.75f)
            arc.reset()
            arc.addArc(lower, 180f, -180f)
            canvas.drawTextOnPath(caption.uppercase(Locale.getDefault()).take(16), arc, 0f, 0f, text)
        }

        text.letterSpacing = 0f
        text.textSize = size * (if (arcs) 0.19f else 0.27f)
        canvas.drawText(time(), cx, cy - (text.descent() + text.ascent()) / 2, text)
        canvas.restore()
    }
}
