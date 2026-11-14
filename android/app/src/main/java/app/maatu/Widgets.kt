package app.maatu
import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.text.InputType
import android.text.format.DateUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.updatePadding
import androidx.core.widget.NestedScrollView
import com.google.android.material.appbar.MaterialToolbar
import com.google.android.material.bottomnavigation.BottomNavigationView
import com.google.android.material.button.MaterialButton
import com.google.android.material.button.MaterialButtonToggleGroup
import com.google.android.material.chip.Chip
import com.google.android.material.chip.ChipDrawable
import com.google.android.material.chip.ChipGroup
import com.google.android.material.divider.MaterialDivider
import com.google.android.material.materialswitch.MaterialSwitch
import com.google.android.material.snackbar.Snackbar
import com.google.android.material.textfield.MaterialAutoCompleteTextView
import com.google.android.material.textfield.TextInputEditText
import com.google.android.material.textfield.TextInputLayout
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.concurrent.thread

// The view builders every page of MainActivity is made of.
/** A scrolling page with 16dp gutters. */
internal fun MainActivity.page(build: LinearLayout.() -> Unit): View {
    val column = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding((16 * dp).toInt(), (8 * dp).toInt(), (16 * dp).toInt(), (24 * dp).toInt())
        build()
    }
    return NestedScrollView(this).apply {
        addView(column)
        // The top bar lifts onto the sheet colour once content scrolls under it, as Material's top app bar does.
        setOnScrollChangeListener { _: NestedScrollView, _: Int, y: Int, _: Int, _: Int ->
            toolbar.setBackgroundColor(getColor(if (y > 0) R.color.sheet else R.color.paper))
        }
        toolbar.setBackgroundColor(getColor(R.color.paper))
    }
}

internal fun LinearLayout.add(view: View) {
    if (view.layoutParams == null) view.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
    addView(view)
}

internal fun MainActivity.sectionTitle(text: String) = TextView(this).apply {
    this.text = text
    setTextAppearance(R.style.Maatu_SectionTitle)
    setPadding(0, (24 * dp).toInt(), 0, (8 * dp).toInt())
    ViewCompat.setAccessibilityHeading(this, true)
}

internal fun MainActivity.label(text: String) = TextView(this).apply {
    this.text = text
    setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodyMedium)
    setTextColor(getColor(R.color.ink))
    setPadding(0, 0, 0, (6 * dp).toInt())
}

internal fun MainActivity.body(text: String) = TextView(this).apply {
    this.text = text
    setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodyLarge)
    setTextColor(getColor(R.color.ink))
}

internal fun MainActivity.caption(text: String) = TextView(this).apply {
    this.text = text
    setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodySmall)
    setTextColor(getColor(R.color.ink_secondary))
    setPadding(0, (4 * dp).toInt(), 0, 0)
}

internal fun MainActivity.statusLine(text: String, ready: Boolean) = LinearLayout(this).apply {
    orientation = LinearLayout.HORIZONTAL
    gravity = Gravity.CENTER_VERTICAL
    setPadding(0, (8 * dp).toInt(), 0, (12 * dp).toInt())
    // Unfinished setup is not a failure: amber stays reserved for a dictation that did not land.
    addView(View(context).apply { background = circle(getColor(if (ready) R.color.tint else R.color.ink_secondary)) },
        LinearLayout.LayoutParams((8 * dp).toInt(), (8 * dp).toInt()).apply { marginEnd = (10 * dp).toInt() })
    addView(TextView(context).apply {
        this.text = text
        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodyMedium)
        setTextColor(getColor(R.color.ink_secondary))
    })
}

/** Material 3's tonal button: this library version has the style but no attribute for it, so the colours are set here. */
internal fun MainActivity.tonalButton() = MaterialButton(this).apply {
    backgroundTintList = ColorStateList.valueOf(getColor(R.color.tint_container))
    setTextColor(getColor(R.color.on_tint_container))
}

internal fun MainActivity.choiceChip(text: String, checked: Boolean, onPick: () -> Unit) =
    Chip(this).apply {
        setChipDrawable(ChipDrawable.createFromAttributes(context, null, 0, com.google.android.material.R.style.Widget_Material3_Chip_Filter))
        this.text = text
        isCheckable = true
        isChecked = checked
        setOnCheckedChangeListener { _, on -> if (on) onPick() }
    }

internal fun MainActivity.toggleGroup(options: List<Pair<String, String>>, current: String, onPick: (String) -> Unit) =
    MaterialButtonToggleGroup(this).apply {
        isSingleSelection = true
        isSelectionRequired = true
        for ((value, title) in options) {
            val button = MaterialButton(context, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
                id = View.generateViewId()
                text = title
                tag = value
            }
            addView(button, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            if (value == current) check(button.id)
        }
        addOnButtonCheckedListener { group, id, checked -> if (checked) onPick(group.findViewById<View>(id).tag as String) }
    }

internal fun MainActivity.field(hint: String, value: String, type: Int) =
    TextInputLayout(this, null, com.google.android.material.R.attr.textInputOutlinedStyle).apply {
        this.hint = hint
        addView(TextInputEditText(context).apply {
            inputType = type
            // Password fields default to monospace; keep the hint in the same face as every other field.
            typeface = android.graphics.Typeface.DEFAULT
            setText(value)
        })
        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { bottomMargin = (8 * dp).toInt() }
    }

internal fun MainActivity.switchRow(title: String, detail: String, checked: Boolean, onChange: (Boolean) -> Unit) = LinearLayout(this).apply {
    orientation = LinearLayout.HORIZONTAL
    gravity = Gravity.CENTER_VERTICAL
    setPadding(0, (16 * dp).toInt(), 0, (8 * dp).toInt())
    val words = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        addView(label(title).apply { setPadding(0, 0, 0, 0) })
        addView(caption(detail))
    }
    addView(words, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
    addView(MaterialSwitch(context).apply {
        isChecked = checked
        contentDescription = title
        setOnCheckedChangeListener { _, on -> onChange(on) }
    })
}

internal fun MainActivity.emptyState(title: String, message: String) = LinearLayout(this).apply {
    orientation = LinearLayout.VERTICAL
    gravity = Gravity.CENTER_HORIZONTAL
    setPadding((16 * dp).toInt(), (48 * dp).toInt(), (16 * dp).toInt(), (48 * dp).toInt())
    addView(TextView(context).apply {
        text = title
        gravity = Gravity.CENTER
        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_TitleMedium)
        setTextColor(getColor(R.color.ink))
    })
    addView(caption(message).apply { gravity = Gravity.CENTER })
}

internal fun MainActivity.circle(color: Int) = android.graphics.drawable.GradientDrawable().apply { shape = android.graphics.drawable.GradientDrawable.OVAL; setColor(color) }

internal fun MainActivity.ring(color: Int) = android.graphics.drawable.GradientDrawable().apply {
    shape = android.graphics.drawable.GradientDrawable.OVAL
    setStroke((1.5f * dp).toInt(), color)
}

internal fun MainActivity.rounded(fill: Int, stroke: Int) = android.graphics.drawable.GradientDrawable().apply {
    cornerRadius = 16 * dp
    setColor(fill)
    setStroke((1 * dp).toInt(), stroke)
}

internal fun MainActivity.snack(message: String) = Snackbar.make(root, message, Snackbar.LENGTH_SHORT).setAnchorView(nav).show()

internal fun MainActivity.copy(text: String) {
    getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Maatu", text))
    // Android 13 and later show their own copy confirmation.
    if (Build.VERSION.SDK_INT < 33) snack(getString(R.string.copied))
}
