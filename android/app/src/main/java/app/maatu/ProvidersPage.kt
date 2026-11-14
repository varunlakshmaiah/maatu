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

// The providers and API keys screen, opened from Settings.
internal data class Provider(val id: String, val name: String, val about: String, val keyStatus: String = id, val models: List<String> = emptyList())

internal val MainActivity.speechProviders get() = listOf(
    Provider("cloudflare", getString(R.string.cloudflare_whisper), getString(R.string.free_runs_on_your_worker)),
    Provider("groq", getString(R.string.groq_whisper), getString(R.string.the_quickest_to_answer)),
    Provider("elevenlabs", getString(R.string.elevenlabs_scribe), getString(R.string.recommended_for_kannada)),
    Provider("openai", getString(R.string.openai_compatible), getString(R.string.openai_or_any_server_with), keyStatus = "openai_stt"),
)

// shortcut: suggested model names are typed in by hand; any other name can be typed into the field.
internal val MainActivity.cleanupHosts get() = listOf(
    Provider("cloudflare", getString(R.string.cloudflare_workers_ai_free), "", models = listOf("@cf/meta/llama-3.3-70b-instruct-fp8-fast", "@cf/meta/llama-3.1-8b-instruct-fast")),
    Provider("anthropic", getString(R.string.claude), "", models = listOf("claude-haiku-5-5", "claude-sonnet-5-5")),
    Provider("openai", getString(R.string.openai), "", models = listOf("gpt-4.1-mini", "gpt-4.1")),
    Provider("gemini", getString(R.string.gemini), "", models = listOf("gemini-2.5-flash", "gemini-2.5-pro")),
    Provider("groq", getString(R.string.groq), "", models = listOf("llama-3.3-70b-versatile")),
)

/** Key name, where its status is reported, title, what it is used for. */
internal val MainActivity.keyRows get() = listOf(
    listOf("ELEVENLABS_API_KEY", "elevenlabs", getString(R.string.elevenlabs), getString(R.string.speech)),
    listOf("GROQ_API_KEY", "groq", getString(R.string.groq), getString(R.string.speech_and_cleanup)),
    listOf("OPENAI_API_KEY", "openai", getString(R.string.openai), getString(R.string.cleanup_and_openai_speech_when)),
    listOf("GEMINI_API_KEY", "gemini", getString(R.string.gemini), getString(R.string.cleanup)),
    listOf("ANTHROPIC_API_KEY", "anthropic", getString(R.string.claude), getString(R.string.cleanup)),
    listOf("OPENAI_STT_KEY", "openai_stt", getString(R.string.openai_compatible_speech), getString(R.string.the_server_set_below)),
)

internal fun MainActivity.openProviders(open: Boolean, tab: Int = R.id.nav_settings) {
    providersOpen = open
    closeProviders.isEnabled = open
    if (open) remote = null
    toolbar.title = if (open) getString(R.string.providers_and_keys) else getString(R.string.title_maatu)
    toolbar.navigationIcon = if (open) getDrawable(R.drawable.ic_back) else null
    toolbar.navigationContentDescription = if (open) getString(R.string.back) else null
    toolbar.setNavigationOnClickListener { openProviders(false) }
    if (nav.selectedItemId != tab) nav.selectedItemId = tab else show(tab)
}

/** The gateway's settings, shared by every device: what Maatu sends speech to, and the keys it uses. */
internal fun MainActivity.providersPage(): View = page {
    val settings = remote
    if (settings == null) {
        add(caption(getString(R.string.loading_your_gateway_s_settings)))
        thread {
            val result = runCatching { JSONObject(Gateway.get(this@providersPage, "settings")) }
            runOnUiThread {
                if (!providersOpen) return@runOnUiThread
                result.onSuccess { remote = it; refreshProviders() }
                result.onFailure { add(caption(it.message ?: getString(R.string.could_not_reach_the_gateway)).apply { setTextColor(getColor(R.color.held)) }) }
            }
        }
        return@page
    }
    val keys = settings.optJSONObject("keys")
    for ((setting, title) in listOf("providers_en" to getString(R.string.english_and_auto_detect), "providers_kn" to getString(R.string.kannada_and_mixed))) {
        add(sectionTitle(title))
        val order = settings.optString(setting).split(",").map { it.trim() }.filter { it.isNotEmpty() }
        add(card {
            val ids = order + speechProviders.map { it.id }.filter { it !in order }
            ids.forEachIndexed { index, id ->
                if (index > 0) addView(MaterialDivider(context))
                speechProviders.firstOrNull { it.id == id }?.let { addView(speechRow(it, order, setting, keys)) }
            }
        })
    }
    add(caption(getString(R.string.tried_from_the_top_when)))

    add(sectionTitle(getString(R.string.cleanup)))
    val (hostId, model) = cleanupModel(settings.optString("cleanup_model"))
    val host = cleanupHosts.firstOrNull { it.id == hostId } ?: cleanupHosts[0]
    add(dropdown(getString(R.string.provider), cleanupHosts.map { it.name }, host.name) { index ->
        val next = cleanupHosts[index]
        saveRemote("cleanup_model", modelValue(next.id, next.models[0]))
    })
    add(TextInputLayout(this@providersPage, null, com.google.android.material.R.attr.textInputOutlinedExposedDropdownMenuStyle).apply {
        hint = getString(R.string.model)
        helperText = getString(R.string.pick_one_or_type_any)
        addView(MaterialAutoCompleteTextView(context).apply {
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_DONE
            setSimpleItems(host.models.toTypedArray())
            setText(model, false)
            setOnItemClickListener { _, _, position, _ -> saveRemote("cleanup_model", modelValue(host.id, host.models[position])) }
            setOnEditorActionListener { view, _, _ ->
                view.text.toString().trim().takeIf { it.isNotEmpty() }?.let { saveRemote("cleanup_model", modelValue(host.id, it)) }
                false
            }
        })
        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = (12 * dp).toInt() }
    })
    if (hostId != "cloudflare" && keys?.optBoolean(hostId) == false) add(keyNeeded(getString(R.string.until_it_is_set_cleanup)))
    add(caption(getString(R.string.turns_what_you_said_into)))

    add(sectionTitle(getString(R.string.api_keys)))
    val saved = settings.optJSONArray("saved_keys")?.let { list -> (0 until list.length()).map { list.getString(it) } } ?: emptyList()
    add(card {
        keyRows.forEachIndexed { index, (name, status, title, use) ->
            if (index > 0) addView(MaterialDivider(context))
            addView(keyRow(name, title, use, keys?.optBoolean(status) == true, name in saved))
        }
    })
    add(sectionTitle(getString(R.string.openai_compatible_speech_server)))
    val server = field(getString(R.string.speech_server), settings.optString("OPENAI_STT_URL"), InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI).apply {
        placeholderText = "https://api.openai.com/v1/audio/transcriptions"
    }
    val sttModel = field(getString(R.string.speech_model), settings.optString("OPENAI_STT_MODEL"), InputType.TYPE_CLASS_TEXT).apply { placeholderText = "whisper-1" }
    add(server)
    add(sttModel)
    add(tonalButton().apply {
        text = getString(R.string.save)
        setOnClickListener {
            saveRemote(JSONObject().put("OPENAI_STT_URL", server.editText?.text.toString().trim()).put("OPENAI_STT_MODEL", sttModel.editText?.text.toString().trim()))
        }
        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
    })
    add(caption(getString(R.string.leave_both_empty_to_use)))
}

/** One speech provider: its place in the order, a switch, and arrows to move it. */
internal fun MainActivity.speechRow(provider: Provider, order: List<String>, setting: String, keys: JSONObject?): View {
    val position = order.indexOf(provider.id)
    val on = position >= 0
    val ready = provider.id == "cloudflare" || keys == null || keys.optBoolean(provider.keyStatus)
    val row = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(0, (10 * dp).toInt(), 0, (10 * dp).toInt())
    }
    row.addView(TextView(this).apply {
        text = if (on) "${position + 1}" else ""
        gravity = Gravity.CENTER
        setTextColor(getColor(if (on) R.color.on_tint else R.color.ink_secondary))
        background = if (on) circle(getColor(R.color.tint)) else ring(getColor(R.color.outline))
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }, LinearLayout.LayoutParams((26 * dp).toInt(), (26 * dp).toInt()).apply { marginEnd = (12 * dp).toInt() })
    val words = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    words.addView(label(provider.name).apply { setPadding(0, 0, 0, 0); setTextColor(getColor(if (on) R.color.ink else R.color.ink_secondary)) })
    words.addView(caption(provider.about).apply { setPadding(0, 0, 0, 0) })
    if (on && !ready) words.addView(keyNeeded(getString(R.string.skipped_until_it_is_set)))
    row.addView(words, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
    if (on && order.size > 1) {
        row.addView(arrow(R.drawable.ic_arrow_up, getString(R.string.try_earlier, provider.name), position > 0) { saveRemote(setting, order.toMutableList().apply { add(position - 1, removeAt(position)) }.joinToString(",")) })
        row.addView(arrow(R.drawable.ic_arrow_down, getString(R.string.try_later, provider.name), position < order.size - 1) { saveRemote(setting, order.toMutableList().apply { add(position + 1, removeAt(position)) }.joinToString(",")) })
    }
    row.addView(MaterialSwitch(this).apply {
        isChecked = on
        contentDescription = getString(R.string.use_provider, provider.name)
        // At least one provider must stay on, or nothing could hear you.
        isEnabled = !(on && order.size == 1)
        setOnCheckedChangeListener { _, checked -> saveRemote(setting, (if (checked) order + provider.id else order - provider.id).joinToString(",")) }
    })
    return row
}

internal fun MainActivity.arrow(icon: Int, description: String, enabled: Boolean, onClick: () -> Unit) = android.widget.ImageButton(this).apply {
    setImageResource(icon)
    imageTintList = ColorStateList.valueOf(getColor(R.color.ink_secondary))
    background = getDrawable(android.R.drawable.list_selector_background)
    contentDescription = description
    isEnabled = enabled
    alpha = if (enabled) 1f else 0.3f
    setOnClickListener { onClick() }
    layoutParams = LinearLayout.LayoutParams((40 * dp).toInt(), (48 * dp).toInt())
}

/** One key: whether it is set, a field to paste a new one, and Remove for a key saved from an app. */
internal fun MainActivity.keyRow(name: String, title: String, use: String, set: Boolean, savedHere: Boolean): View = LinearLayout(this).apply {
    orientation = LinearLayout.VERTICAL
    setPadding(0, (10 * dp).toInt(), 0, (10 * dp).toInt())
    val head = LinearLayout(context).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
    head.addView(LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        addView(label(title).apply { setPadding(0, 0, 0, 0) })
        addView(caption(use).apply { setPadding(0, 0, 0, 0) })
    }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
    head.addView(caption(if (set) (if (savedHere) getString(R.string.key_set_here) else getString(R.string.set_on_the_worker)) else getString(R.string.not_set)).apply {
        setTextColor(getColor(if (set) R.color.tint else R.color.ink_secondary))
    })
    addView(head)
    val input = field(if (set) getString(R.string.paste_a_new_key_to) else getString(R.string.paste_key), "", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD).apply {
        endIconMode = TextInputLayout.END_ICON_PASSWORD_TOGGLE
        (layoutParams as LinearLayout.LayoutParams).topMargin = (8 * dp).toInt()
    }
    addView(input)
    addView(LinearLayout(context).apply {
        orientation = LinearLayout.HORIZONTAL
        addView(tonalButton().apply {
            text = getString(R.string.save)
            setOnClickListener {
                val key = input.editText?.text.toString().trim()
                if (key.isNotEmpty()) saveRemote(name, key)
            }
        })
        if (savedHere) addView(MaterialButton(context, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
            text = getString(R.string.remove)
            setOnClickListener { saveRemote(name, "") }
        }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginStart = (8 * dp).toInt() })
    })
}

internal fun MainActivity.keyNeeded(consequence: String) = caption(getString(R.string.needs_a_key_add_it, consequence))

/** "" is the built-in default, a Workers AI id stays as it is, anything else is "host:model". */
internal fun MainActivity.cleanupModel(value: String): Pair<String, String> = when {
    value.isEmpty() -> "cloudflare" to cleanupHosts[0].models[0]
    value.startsWith("@cf/") -> "cloudflare" to value
    ":" in value -> value.substringBefore(":") to value.substringAfter(":")
    else -> "cloudflare" to value
}

internal fun MainActivity.modelValue(host: String, model: String) =
    if (host == "cloudflare") (if (model == cleanupHosts[0].models[0]) "" else model) else "$host:$model"

internal fun MainActivity.saveRemote(key: String, value: String) = saveRemote(JSONObject().put(key, value))

internal fun MainActivity.saveRemote(changes: JSONObject) {
    thread {
        val result = runCatching { JSONObject(Gateway.put(this, "settings", changes)) }
        runOnUiThread {
            result.onSuccess { remote = it; snack(getString(R.string.saved_for_every_device)) }
            result.onFailure { snack(it.message ?: getString(R.string.could_not_save)) }
            refreshProviders()
        }
    }
}

/** Rebuilds the providers screen where it was scrolled to. */
internal fun MainActivity.refreshProviders() {
    if (!providersOpen) return
    val scroll = (content.getChildAt(0) as? NestedScrollView)?.scrollY ?: 0
    show(nav.selectedItemId)
    (content.getChildAt(0) as? NestedScrollView)?.post { (content.getChildAt(0) as? NestedScrollView)?.scrollTo(0, scroll) }
}

internal fun MainActivity.card(build: LinearLayout.() -> Unit) = LinearLayout(this).apply {
    orientation = LinearLayout.VERTICAL
    background = rounded(getColor(R.color.sheet), getColor(R.color.rule))
    setPadding((16 * dp).toInt(), (4 * dp).toInt(), (12 * dp).toInt(), (4 * dp).toInt())
    build()
}

internal fun MainActivity.dropdown(hint: String, items: List<String>, current: String, onPick: (Int) -> Unit) =
    TextInputLayout(this, null, com.google.android.material.R.attr.textInputOutlinedExposedDropdownMenuStyle).apply {
        this.hint = hint
        addView(MaterialAutoCompleteTextView(context).apply {
            inputType = InputType.TYPE_NULL
            setSimpleItems(items.toTypedArray())
            setText(current, false)
            setOnItemClickListener { _, _, position, _ -> onPick(position) }
        })
    }

/** A row that opens another screen. */
internal fun MainActivity.linkRow(title: String, detail: String, onClick: () -> Unit) = LinearLayout(this).apply {
    orientation = LinearLayout.HORIZONTAL
    gravity = Gravity.CENTER_VERTICAL
    setPadding(0, (16 * dp).toInt(), 0, (12 * dp).toInt())
    isClickable = true
    isFocusable = true
    foreground = getDrawable(android.R.drawable.list_selector_background)
    contentDescription = "$title. $detail"
    setOnClickListener { onClick() }
    addView(LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        addView(label(title).apply { setPadding(0, 0, 0, 0) })
        addView(caption(detail))
    }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
    addView(ImageView(context).apply {
        setImageResource(R.drawable.ic_chevron_right)
        imageTintList = ColorStateList.valueOf(getColor(R.color.ink_secondary))
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    })
}

internal fun MainActivity.cleanupText(level: String) = when (level) {
    "light" -> getString(R.string.punctuation_and_capitals_only_every)
    "off" -> getString(R.string.exactly_what_was_heard_as)
    else -> getString(R.string.removes_um_and_uh_keeps)
}
