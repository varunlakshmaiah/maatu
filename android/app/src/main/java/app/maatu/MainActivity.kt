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
    internal lateinit var content: FrameLayout
    internal lateinit var nav: BottomNavigationView
    internal lateinit var root: View
    internal lateinit var toolbar: MaterialToolbar
    internal val dp get() = resources.displayMetrics.density
    /** The gateway's settings while the providers screen is open; null until loaded. */
    internal var remote: JSONObject? = null
    internal var providersOpen = false
    internal val closeProviders = object : androidx.activity.OnBackPressedCallback(false) {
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

    internal fun show(tab: Int) {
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
