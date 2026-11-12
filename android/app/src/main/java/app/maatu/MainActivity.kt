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

/** Home, History and Settings behind a bottom navigation bar. The bubble does the dictating; this is where it is set up. */
class MainActivity : AppCompatActivity() {
    private lateinit var content: FrameLayout
    private lateinit var nav: BottomNavigationView
    private lateinit var root: View
    private lateinit var toolbar: MaterialToolbar
    private val dp get() = resources.displayMetrics.density
    /** The gateway's settings while the providers screen is open; null until loaded. */
    private var remote: JSONObject? = null
    private var providersOpen = false
    private val closeProviders = object : androidx.activity.OnBackPressedCallback(false) {
        override fun handleOnBackPressed() = openProviders(false)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)

        toolbar = MaterialToolbar(this).apply {
            setBackgroundColor(getColor(R.color.paper))
            title = getString(R.string.title_maatu)
            setTitleTextAppearance(context, com.google.android.material.R.style.TextAppearance_Material3_TitleLarge)
        }
        content = FrameLayout(this)
        nav = BottomNavigationView(this).apply {
            inflateMenu(R.menu.bottom_nav)
            setOnItemSelectedListener { show(it.itemId); true }
        }
        root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(getColor(R.color.paper))
            addView(toolbar, LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            addView(content, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(nav, LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        }
        // Edge to edge: the toolbar clears the status bar, the navigation bar pads itself, the keyboard lifts the content.
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            toolbar.updatePadding(top = bars.top, left = bars.left, right = bars.right)
            nav.updatePadding(bottom = bars.bottom, left = bars.left, right = bars.right)
            nav.visibility = if (ime.bottom > 0) View.GONE else View.VISIBLE
            content.updatePadding(bottom = maxOf(0, ime.bottom - bars.bottom).takeIf { ime.bottom > 0 } ?: 0)
            insets
        }
        setContentView(root)
        onBackPressedDispatcher.addCallback(this, closeProviders)
        nav.selectedItemId = savedInstanceState?.getInt("tab") ?: R.id.nav_home
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putInt("tab", nav.selectedItemId)
    }

    override fun onResume() {
        super.onResume()
        // Started while the app is visible, which is what lets it keep the microphone in the background.
        if (hasMicrophone()) MicService.start(this)
        show(nav.selectedItemId)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        show(nav.selectedItemId)
    }

    private fun show(tab: Int) {
        if (tab != R.id.nav_settings && providersOpen) return openProviders(false, tab)
        content.removeAllViews()
        val page = if (providersOpen) providersPage() else when (tab) {
            R.id.nav_history -> historyPage()
            R.id.nav_settings -> settingsPage()
            else -> homePage()
        }
        content.addView(page, FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
    }

    // MARK: Home

    private fun homePage(): View = page {
        val missing = missingSteps()
        add(statusLine(if (missing.isEmpty()) getString(R.string.ready_tap_the_bubble_in) else getString(R.string.a_few_steps_before_the), missing.isEmpty()))
        if (missing.isNotEmpty()) add(setupCard())

        add(sectionTitle(getString(R.string.speak_in)))
        val languages = ChipGroup(this@MainActivity).apply {
            isSingleSelection = true
            isSelectionRequired = true
            val current = Prefs.language(this@MainActivity)
            val options = listOf("auto" to getString(R.string.auto), "en" to getString(R.string.english), "kn" to getString(R.string.kannada_native), "mixed" to getString(R.string.mixed)) +
                (if (current !in Prefs.LANGUAGES) listOf(current to languageLabel(current)) else emptyList())
            for ((code, label) in options) {
                addView(choiceChip(label, code == current) { Prefs.setLanguage(this@MainActivity, code) })
            }
        }
        add(languages)
        add(caption(getString(R.string.long_press_the_bubble_to)))

        add(sectionTitle(getString(R.string.mode)))
        val modes = ChipGroup(this@MainActivity).apply { isSingleSelection = true; isSelectionRequired = true; isSingleLine = true }
        modes.addView(choiceChip(getString(R.string.automatic), Prefs.modeId(this@MainActivity).isEmpty()) { Prefs.setModeId(this@MainActivity, "") })
        add(HorizontalScrollView(this@MainActivity).apply { isHorizontalScrollBarEnabled = false; addView(modes) })
        loadModes(modes)

        add(sectionTitle(getString(R.string.try_it)))
        add(TextInputLayout(this@MainActivity, null, com.google.android.material.R.attr.textInputOutlinedStyle).apply {
            hint = getString(R.string.tap_here_then_tap_the)
            addView(TextInputEditText(context).apply { minLines = 3; gravity = Gravity.TOP or Gravity.START })
        })

        add(sectionTitle(getString(R.string.last_dictation)))
        add(lastDelivery())
    }

    /** The last text that reached an app, with its postmark. */
    private fun lastDelivery(): View {
        val delivery = Prefs.lastDelivery(this)
        val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        val text = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val postmark = PostmarkView(this).apply { contentDescription = null }
        if (delivery == null) {
            postmark.color = getColor(R.color.rule)
            postmark.blank = true
            text.addView(body(getString(R.string.your_last_dictation_shows_here)))
        } else {
            postmark.destination = delivery.app
            postmark.date = Date(delivery.time)
            text.addView(body(delivery.text).apply { maxLines = 5 })
            text.addView(caption(getString(R.string.sent_to_when, delivery.app, DateUtils.getRelativeTimeSpanString(delivery.time)).replace(" 0 minutes ago", " just now")))
            text.addView(MaterialButton(this, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
                this.text = getString(R.string.copy)
                setIconResource(R.drawable.ic_copy)
                setOnClickListener { copy(delivery.text) }
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = (8 * dp).toInt() })
        }
        row.addView(text, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        row.addView(postmark, LinearLayout.LayoutParams((64 * dp).toInt(), (64 * dp).toInt()).apply { marginStart = (16 * dp).toInt() })
        return row
    }

    // MARK: Setup

    private enum class Step { GATEWAY, MICROPHONE, OVERLAY, ACCESSIBILITY, BATTERY }

    private fun missingSteps(): List<Step> = buildList {
        if (!gatewaySet()) add(Step.GATEWAY)
        if (!hasMicrophone()) add(Step.MICROPHONE)
        if (!Settings.canDrawOverlays(this@MainActivity)) add(Step.OVERLAY)
        if (!accessibilityOn()) add(Step.ACCESSIBILITY)
        if (!getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)) add(Step.BATTERY)
    }

    /** The steps still to do, each with the one button that does it. Disappears once everything is allowed. */
    private fun setupCard(): View = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = rounded(getColor(R.color.sheet), getColor(R.color.rule))
        setPadding((16 * dp).toInt(), (12 * dp).toInt(), (16 * dp).toInt(), (12 * dp).toInt())
        val missing = missingSteps()
        val all = listOf(Step.GATEWAY, Step.MICROPHONE, Step.OVERLAY, Step.ACCESSIBILITY, Step.BATTERY)
        all.forEachIndexed { index, step ->
            if (index > 0) addView(MaterialDivider(context))
            addView(stepRow(index + 1, step, step !in missing))
        }
        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { bottomMargin = (8 * dp).toInt() }
    }

    private fun stepRow(number: Int, step: Step, done: Boolean): View {
        val (title, detail, action) = when (step) {
            Step.GATEWAY -> Triple(getString(R.string.connect_your_gateway), getString(R.string.the_address_and_token_of), getString(R.string.connect))
            Step.MICROPHONE -> Triple(getString(R.string.allow_the_microphone), getString(R.string.maatu_listens_only_while_the), getString(R.string.allow))
            Step.OVERLAY -> Triple(getString(R.string.show_over_other_apps), getString(R.string.so_the_bubble_can_float), getString(R.string.allow))
            Step.ACCESSIBILITY -> Triple(getString(R.string.turn_on_maatu_in_accessibility), getString(R.string.this_is_how_text_reaches), getString(R.string.open))
            Step.BATTERY -> Triple(getString(R.string.let_it_run_in_the), getString(R.string.stops_android_from_closing_the), getString(R.string.allow))
        }
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, (10 * dp).toInt(), 0, (10 * dp).toInt())
        }
        val marker = if (done) ImageView(this).apply {
            setImageResource(R.drawable.ic_check)
            imageTintList = ColorStateList.valueOf(getColor(R.color.on_tint))
            background = circle(getColor(R.color.tint))
            setPadding((5 * dp).toInt(), (5 * dp).toInt(), (5 * dp).toInt(), (5 * dp).toInt())
            contentDescription = getString(R.string.step_done)
        } else TextView(this).apply {
            text = number.toString()
            gravity = Gravity.CENTER
            setTextColor(getColor(R.color.ink_secondary))
            background = ring(getColor(R.color.outline))
        }
        row.addView(marker, LinearLayout.LayoutParams((28 * dp).toInt(), (28 * dp).toInt()).apply { marginEnd = (14 * dp).toInt() })
        val words = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        words.addView(TextView(this).apply {
            text = title
            setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_TitleSmall)
            setTextColor(getColor(if (done) R.color.ink_secondary else R.color.ink))
        })
        if (!done) words.addView(caption(detail))
        row.addView(words, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        if (!done) row.addView(tonalButton().apply {
            text = action
            setOnClickListener { act(step) }
        })
        return row
    }

    private fun act(step: Step) {
        when (step) {
            Step.GATEWAY -> nav.selectedItemId = R.id.nav_settings
            Step.MICROPHONE -> {
                val permissions = mutableListOf(Manifest.permission.RECORD_AUDIO)
                if (Build.VERSION.SDK_INT >= 33) permissions += Manifest.permission.POST_NOTIFICATIONS
                requestPermissions(permissions.toTypedArray(), 1)
            }
            Step.OVERLAY -> startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
            Step.ACCESSIBILITY -> startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            Step.BATTERY -> startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
        }
    }

    // MARK: History

    private fun historyPage(): View = page {
        val stats = caption(getString(R.string.loading))
        add(stats)
        val list = LinearLayout(this@MainActivity).apply { orientation = LinearLayout.VERTICAL }
        add(list)
        thread {
            val result = runCatching {
                val week = JSONObject(Gateway.get(this@MainActivity, "stats")).getJSONObject("this_week")
                val rows = JSONArray(Gateway.get(this@MainActivity, "history?limit=100"))
                week to (0 until rows.length()).map { rows.getJSONObject(it) }
            }
            runOnUiThread {
                result.onFailure { stats.text = it.message ?: getString(R.string.could_not_load_history) }
                result.onSuccess { (week, rows) ->
                    val speed = if (week.isNull("words_per_minute")) "" else getString(R.string.words_a_minute, week.optInt("words_per_minute"))
                    stats.text = getString(R.string.this_week_stats, week.optInt("dictations"), week.optInt("words"), speed)
                    if (rows.isEmpty()) {
                        list.addView(emptyState(getString(R.string.nothing_dictated_yet), getString(R.string.tap_the_bubble_in_any)))
                    }
                    var day = ""
                    for (row in rows) {
                        val date = gatewayDate(row.optString("created_at"))
                        val label = DateUtils.getRelativeTimeSpanString(date.time, System.currentTimeMillis(), DateUtils.DAY_IN_MILLIS).toString()
                        if (label != day) {
                            day = label
                            list.addView(sectionTitle(label))
                        }
                        list.addView(historyRow(row, date))
                    }
                }
            }
        }
    }

    /** A dictation: its text and where it came from, the postmark on the right. Tap to copy. */
    private fun historyRow(row: JSONObject, date: Date): View {
        val text = row.optString("text")
        val app = appLabel(if (row.isNull("app")) "" else row.optString("app"))
        val language = languageLabel(row.optString("language"))
        val item = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = (72 * dp).toInt()
            setPadding(0, (10 * dp).toInt(), 0, (10 * dp).toInt())
            isClickable = true
            isFocusable = true
            foreground = getDrawable(android.R.drawable.list_selector_background)
            contentDescription = getString(R.string.history_row_description, text, app, language)
            setOnClickListener { copy(text) }
        }
        val words = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        words.addView(body(text).apply { maxLines = 4 })
        val device = if (row.optString("device") == "mac") getString(R.string.from_your_mac) else ""
        words.addView(caption(getString(R.string.history_row_detail, app, language, row.optInt("words"), device)))
        item.addView(words, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        item.addView(PostmarkView(this).apply {
            destination = app
            caption = language
            this.date = date
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }, LinearLayout.LayoutParams((58 * dp).toInt(), (58 * dp).toInt()).apply { marginStart = (14 * dp).toInt() })
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(item)
            addView(MaterialDivider(context))
        }
    }

    // MARK: Settings

    private fun settingsPage(): View = page {
        add(sectionTitle(getString(R.string.gateway)))
        val endpoint = field(getString(R.string.gateway_address), Prefs.endpoint(this@MainActivity), InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI)
        val token = field(getString(R.string.token), "", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD).apply {
            endIconMode = TextInputLayout.END_ICON_PASSWORD_TOGGLE
            if (Prefs.token(this@MainActivity).isNotEmpty()) helperText = getString(R.string.saved_leave_empty_to_keep)
        }
        add(endpoint)
        add(token)
        val result = caption("")
        add(MaterialButton(this@MainActivity).apply {
            text = getString(R.string.save_and_connect)
            setOnClickListener {
                Prefs.setEndpoint(this@MainActivity, endpoint.editText?.text.toString())
                token.editText?.text?.toString()?.takeIf { it.isNotBlank() }?.let { Prefs.setToken(this@MainActivity, it) }
                token.editText?.text?.clear()
                result.text = getString(R.string.connecting)
                thread {
                    val check = runCatching { JSONObject(Gateway.get(this@MainActivity, "stats")) }
                    runOnUiThread {
                        result.text = check.fold({ getString(R.string.connected) }, { it.message ?: getString(R.string.could_not_connect) })
                        result.setTextColor(getColor(if (check.isSuccess) R.color.tint else R.color.held))
                    }
                }
            }
        })
        add(result)
        add(caption(getString(R.string.your_own_cloudflare_worker_the)))
        add(linkRow(getString(R.string.providers_and_api_keys), getString(R.string.speech_providers_and_their_order)) { openProviders(true) })

        add(sectionTitle(getString(R.string.private_mode)))
        val packLine = caption("")
        val download = tonalButton().apply { text = getString(R.string.download_for_offline); visibility = View.GONE }
        fun refreshPack() {
            val language = Prefs.language(this@MainActivity)
            val name = if (language == "auto") getString(R.string.your_phone_s_language) else languageLabel(language)
            OnDevice.pack(this@MainActivity, language) { pack ->
                packLine.text = when (pack) {
                    OnDevice.Pack.READY -> getString(R.string.works_offline_on_this_phone, name)
                    OnDevice.Pack.DOWNLOADING -> getString(R.string.is_downloading_for_offline_use, name)
                    OnDevice.Pack.AVAILABLE -> getString(R.string.is_not_downloaded_for_offline, name)
                    // Google's offline speech has English (India) and Hindi but no other Indian language.
                    OnDevice.Pack.UNSUPPORTED -> if (OnDevice.supported(this@MainActivity)) getString(R.string.is_not_offered_for_offline, name)
                        else getString(R.string.this_phone_cannot_recognise_speech)
                }
                download.visibility = if (pack == OnDevice.Pack.AVAILABLE) View.VISIBLE else View.GONE
            }
        }
        download.setOnClickListener {
            OnDevice.download(this@MainActivity, Prefs.language(this@MainActivity))
            packLine.text = getString(R.string.downloading_android_may_ask_you)
            download.visibility = View.GONE
        }
        add(switchRow(getString(R.string.keep_speech_on_this_phone), getString(R.string.turned_into_text_by_the), Prefs.privateMode(this@MainActivity)) {
            Prefs.setPrivateMode(this@MainActivity, it)
        })
        add(packLine)
        add(download.apply { layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = (8 * dp).toInt() } })
        add(caption(getString(R.string.without_private_mode_offline_speech)))
        refreshPack()

        add(sectionTitle(getString(R.string.writing)))
        add(label(getString(R.string.cleanup)))
        val cleanupNote = caption(cleanupText(Prefs.cleanup(this@MainActivity)))
        add(toggleGroup(listOf("full" to getString(R.string.full), "light" to getString(R.string.light), "off" to getString(R.string.off)), Prefs.cleanup(this@MainActivity)) {
            Prefs.setCleanup(this@MainActivity, it)
            cleanupNote.text = cleanupText(it)
        })
        add(cleanupNote)
        add(TextInputLayout(this@MainActivity, null, com.google.android.material.R.attr.textInputOutlinedExposedDropdownMenuStyle).apply {
            hint = getString(R.string.language)
            val codes = Prefs.ALL_LANGUAGES
            val view = MaterialAutoCompleteTextView(context).apply {
                inputType = InputType.TYPE_NULL
                setSimpleItems(codes.map { languageLabel(it) }.toTypedArray())
                setText(languageLabel(Prefs.language(this@MainActivity)), false)
                setOnItemClickListener { _, _, position, _ ->
                    Prefs.setLanguage(this@MainActivity, codes[position])
                    refreshPack()
                }
            }
            addView(view)
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = (16 * dp).toInt() }
        })
        add(switchRow(getString(R.string.keep_a_text_history), getString(R.string.text_only_on_your_gateway), Prefs.historyOn(this@MainActivity)) { Prefs.setHistoryOn(this@MainActivity, it) })

        add(sectionTitle(getString(R.string.bubble)))
        add(label(getString(R.string.size)))
        add(toggleGroup(listOf("44" to getString(R.string.small), "56" to getString(R.string.medium), "72" to getString(R.string.large)), Prefs.bubbleSize(this@MainActivity).toString()) {
            Prefs.setBubbleSize(this@MainActivity, it.toInt())
        })
        val hidden = field(getString(R.string.hide_in_these_apps), Prefs.hiddenApps(this@MainActivity), InputType.TYPE_CLASS_TEXT).apply {
            helperText = getString(R.string.package_names_separated_by_commas)
        }
        add(hidden)
        add(LinearLayout(this@MainActivity).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(tonalButton().apply {
                text = getString(R.string.save)
                setOnClickListener {
                    Prefs.setHiddenApps(this@MainActivity, hidden.editText?.text.toString())
                    snack(getString(R.string.saved))
                }
            })
            addView(MaterialButton(context, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
                text = if (System.currentTimeMillis() < Prefs.snoozedUntil(this@MainActivity)) getString(R.string.show_it_again) else getString(R.string.hide_for_an_hour)
                setOnClickListener {
                    val snoozed = System.currentTimeMillis() < Prefs.snoozedUntil(this@MainActivity)
                    Prefs.setSnoozedUntil(this@MainActivity, if (snoozed) 0 else System.currentTimeMillis() + 3_600_000)
                    text = if (snoozed) getString(R.string.hide_for_an_hour) else getString(R.string.show_it_again)
                    snack(if (snoozed) getString(R.string.the_bubble_is_back) else getString(R.string.hidden_for_an_hour))
                }
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginStart = (8 * dp).toInt() })
        })
        add(caption(getString(R.string.tap_to_start_and_again)))

        add(sectionTitle(getString(R.string.permissions)))
        add(setupCard())
        add(caption(getString(R.string.after_the_phone_restarts_open)))
    }

    // MARK: Providers

    private data class Provider(val id: String, val name: String, val about: String, val keyStatus: String = id, val models: List<String> = emptyList())

    private val speechProviders get() = listOf(
        Provider("cloudflare", getString(R.string.cloudflare_whisper), getString(R.string.free_runs_on_your_worker)),
        Provider("groq", getString(R.string.groq_whisper), getString(R.string.the_quickest_to_answer)),
        Provider("elevenlabs", getString(R.string.elevenlabs_scribe), getString(R.string.recommended_for_kannada)),
        Provider("openai", getString(R.string.openai_compatible), getString(R.string.openai_or_any_server_with), keyStatus = "openai_stt"),
    )

    // shortcut: suggested model names are typed in by hand; any other name can be typed into the field.
    private val cleanupHosts get() = listOf(
        Provider("cloudflare", getString(R.string.cloudflare_workers_ai_free), "", models = listOf("@cf/meta/llama-3.3-70b-instruct-fp8-fast", "@cf/meta/llama-3.1-8b-instruct-fast")),
        Provider("anthropic", getString(R.string.claude), "", models = listOf("claude-haiku-5-5", "claude-sonnet-5-5")),
        Provider("openai", getString(R.string.openai), "", models = listOf("gpt-4.1-mini", "gpt-4.1")),
        Provider("gemini", getString(R.string.gemini), "", models = listOf("gemini-2.5-flash", "gemini-2.5-pro")),
        Provider("groq", getString(R.string.groq), "", models = listOf("llama-3.3-70b-versatile")),
    )

    /** Key name, where its status is reported, title, what it is used for. */
    private val keyRows get() = listOf(
        listOf("ELEVENLABS_API_KEY", "elevenlabs", getString(R.string.elevenlabs), getString(R.string.speech)),
        listOf("GROQ_API_KEY", "groq", getString(R.string.groq), getString(R.string.speech_and_cleanup)),
        listOf("OPENAI_API_KEY", "openai", getString(R.string.openai), getString(R.string.cleanup_and_openai_speech_when)),
        listOf("GEMINI_API_KEY", "gemini", getString(R.string.gemini), getString(R.string.cleanup)),
        listOf("ANTHROPIC_API_KEY", "anthropic", getString(R.string.claude), getString(R.string.cleanup)),
        listOf("OPENAI_STT_KEY", "openai_stt", getString(R.string.openai_compatible_speech), getString(R.string.the_server_set_below)),
    )

    private fun openProviders(open: Boolean, tab: Int = R.id.nav_settings) {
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
    private fun providersPage(): View = page {
        val settings = remote
        if (settings == null) {
            add(caption(getString(R.string.loading_your_gateway_s_settings)))
            thread {
                val result = runCatching { JSONObject(Gateway.get(this@MainActivity, "settings")) }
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
        add(TextInputLayout(this@MainActivity, null, com.google.android.material.R.attr.textInputOutlinedExposedDropdownMenuStyle).apply {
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
    private fun speechRow(provider: Provider, order: List<String>, setting: String, keys: JSONObject?): View {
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

    private fun arrow(icon: Int, description: String, enabled: Boolean, onClick: () -> Unit) = android.widget.ImageButton(this).apply {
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
    private fun keyRow(name: String, title: String, use: String, set: Boolean, savedHere: Boolean): View = LinearLayout(this).apply {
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

    private fun keyNeeded(consequence: String) = caption(getString(R.string.needs_a_key_add_it, consequence))

    /** "" is the built-in default, a Workers AI id stays as it is, anything else is "host:model". */
    private fun cleanupModel(value: String): Pair<String, String> = when {
        value.isEmpty() -> "cloudflare" to cleanupHosts[0].models[0]
        value.startsWith("@cf/") -> "cloudflare" to value
        ":" in value -> value.substringBefore(":") to value.substringAfter(":")
        else -> "cloudflare" to value
    }

    private fun modelValue(host: String, model: String) =
        if (host == "cloudflare") (if (model == cleanupHosts[0].models[0]) "" else model) else "$host:$model"

    private fun saveRemote(key: String, value: String) = saveRemote(JSONObject().put(key, value))

    private fun saveRemote(changes: JSONObject) {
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
    private fun refreshProviders() {
        if (!providersOpen) return
        val scroll = (content.getChildAt(0) as? NestedScrollView)?.scrollY ?: 0
        show(nav.selectedItemId)
        (content.getChildAt(0) as? NestedScrollView)?.post { (content.getChildAt(0) as? NestedScrollView)?.scrollTo(0, scroll) }
    }

    private fun card(build: LinearLayout.() -> Unit) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = rounded(getColor(R.color.sheet), getColor(R.color.rule))
        setPadding((16 * dp).toInt(), (4 * dp).toInt(), (12 * dp).toInt(), (4 * dp).toInt())
        build()
    }

    private fun dropdown(hint: String, items: List<String>, current: String, onPick: (Int) -> Unit) =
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
    private fun linkRow(title: String, detail: String, onClick: () -> Unit) = LinearLayout(this).apply {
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

    private fun cleanupText(level: String) = when (level) {
        "light" -> getString(R.string.punctuation_and_capitals_only_every)
        "off" -> getString(R.string.exactly_what_was_heard_as)
        else -> getString(R.string.removes_um_and_uh_keeps)
    }

    // MARK: Building blocks

    /** A scrolling page with 16dp gutters. */
    private fun page(build: LinearLayout.() -> Unit): View {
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

    private fun LinearLayout.add(view: View) {
        if (view.layoutParams == null) view.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        addView(view)
    }

    private fun sectionTitle(text: String) = TextView(this).apply {
        this.text = text
        setTextAppearance(R.style.Maatu_SectionTitle)
        setPadding(0, (24 * dp).toInt(), 0, (8 * dp).toInt())
        ViewCompat.setAccessibilityHeading(this, true)
    }

    private fun label(text: String) = TextView(this).apply {
        this.text = text
        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodyMedium)
        setTextColor(getColor(R.color.ink))
        setPadding(0, 0, 0, (6 * dp).toInt())
    }

    private fun body(text: String) = TextView(this).apply {
        this.text = text
        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodyLarge)
        setTextColor(getColor(R.color.ink))
    }

    private fun caption(text: String) = TextView(this).apply {
        this.text = text
        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodySmall)
        setTextColor(getColor(R.color.ink_secondary))
        setPadding(0, (4 * dp).toInt(), 0, 0)
    }

    private fun statusLine(text: String, ready: Boolean) = LinearLayout(this).apply {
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
    private fun tonalButton() = MaterialButton(this).apply {
        backgroundTintList = ColorStateList.valueOf(getColor(R.color.tint_container))
        setTextColor(getColor(R.color.on_tint_container))
    }

    private fun choiceChip(text: String, checked: Boolean, onPick: () -> Unit) =
        Chip(this).apply {
            setChipDrawable(ChipDrawable.createFromAttributes(context, null, 0, com.google.android.material.R.style.Widget_Material3_Chip_Filter))
            this.text = text
            isCheckable = true
            isChecked = checked
            setOnCheckedChangeListener { _, on -> if (on) onPick() }
        }

    private fun toggleGroup(options: List<Pair<String, String>>, current: String, onPick: (String) -> Unit) =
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

    private fun field(hint: String, value: String, type: Int) =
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

    private fun switchRow(title: String, detail: String, checked: Boolean, onChange: (Boolean) -> Unit) = LinearLayout(this).apply {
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

    private fun emptyState(title: String, message: String) = LinearLayout(this).apply {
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

    private fun circle(color: Int) = android.graphics.drawable.GradientDrawable().apply { shape = android.graphics.drawable.GradientDrawable.OVAL; setColor(color) }

    private fun ring(color: Int) = android.graphics.drawable.GradientDrawable().apply {
        shape = android.graphics.drawable.GradientDrawable.OVAL
        setStroke((1.5f * dp).toInt(), color)
    }

    private fun rounded(fill: Int, stroke: Int) = android.graphics.drawable.GradientDrawable().apply {
        cornerRadius = 16 * dp
        setColor(fill)
        setStroke((1 * dp).toInt(), stroke)
    }

    private fun snack(message: String) = Snackbar.make(root, message, Snackbar.LENGTH_SHORT).setAnchorView(nav).show()

    private fun copy(text: String) {
        getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Maatu", text))
        // Android 13 and later show their own copy confirmation.
        if (Build.VERSION.SDK_INT < 33) snack(getString(R.string.copied))
    }

    // MARK: Data

    /** Fills the mode chips from the gateway. "Automatic" lets the gateway choose by app. */
    private fun loadModes(group: ChipGroup) {
        thread {
            val rows = runCatching { JSONArray(Gateway.get(this, "modes")) }.getOrNull() ?: return@thread
            runOnUiThread {
                for (i in 0 until rows.length()) {
                    val mode = rows.getJSONObject(i)
                    val id = mode.optString("id")
                    group.addView(choiceChip(mode.optString("name"), id == Prefs.modeId(this)) { Prefs.setModeId(this, id) })
                }
            }
        }
    }

    private fun languageLabel(code: String) = mapOf(
        "auto" to getString(R.string.auto_detect), "en" to getString(R.string.english), "kn" to getString(R.string.kannada_both), "mixed" to getString(R.string.mixed_kannada_and_english), "hi" to getString(R.string.hindi),
        "ta" to getString(R.string.tamil), "te" to getString(R.string.telugu), "ml" to getString(R.string.malayalam), "mr" to getString(R.string.marathi), "bn" to getString(R.string.bengali),
        "es" to getString(R.string.spanish), "fr" to getString(R.string.french), "de" to getString(R.string.german), "ja" to "日本語",
    ).getOrElse(code) { code.uppercase() }

    private fun appLabel(id: String): String {
        if (id.isBlank() || id == "null") return getString(R.string.unknown_app)
        runCatching { return packageManager.getApplicationLabel(packageManager.getApplicationInfo(id, 0)).toString() }
        // A Mac app or a site: keep a site as it is, otherwise the last part of the id.
        val parts = id.split(".")
        return if (parts.size <= 2 || parts[0] !in setOf("com", "org", "net", "app", "io", "dev")) id
        else parts.last().replaceFirstChar { it.uppercase() }
    }

    private fun gatewayDate(text: String): Date = runCatching {
        SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.parse(text)
    }.getOrNull() ?: Date()

    private fun gatewaySet() = Prefs.endpoint(this).startsWith("https://") && Prefs.token(this).isNotEmpty()

    private fun hasMicrophone() = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun accessibilityOn(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
        return enabled.contains("$packageName/")
    }
}
