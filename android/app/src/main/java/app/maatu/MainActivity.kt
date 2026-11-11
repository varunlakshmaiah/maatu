package app.maatu

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.text.InputType
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import org.json.JSONArray
import kotlin.concurrent.thread

/** Setup screen: gateway details, then the four permissions the bubble needs. */
class MainActivity : Activity() {
    private val steps = mutableListOf<Pair<Button, () -> Boolean>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pad = (16 * resources.displayMetrics.density).toInt()
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }

        val endpoint = EditText(this).apply {
            hint = "Endpoint URL (https://…workers.dev)"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            setText(Prefs.endpoint(this@MainActivity))
        }
        val token = EditText(this).apply {
            hint = if (Prefs.token(this@MainActivity).isEmpty()) "Token" else "Token (saved, leave blank to keep)"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        }
        val save = Button(this).apply {
            text = "Save gateway"
            setOnClickListener {
                Prefs.setEndpoint(this@MainActivity, endpoint.text.toString())
                if (token.text.isNotBlank()) Prefs.setToken(this@MainActivity, token.text.toString())
                token.text.clear()
                Toast.makeText(this@MainActivity, "Saved", Toast.LENGTH_SHORT).show()
            }
        }
        listOf(endpoint, token, save).forEach(column::addView)

        column.addView(TextView(this).apply {
            text = "\nAllow each of these. If Accessibility is greyed out, open Maatu's App info, tap ⋮ and choose \"Allow restricted settings\" first.\n"
        })
        step(column, "1. Microphone", ::hasMicrophone) {
            val permissions = mutableListOf(Manifest.permission.RECORD_AUDIO)
            if (Build.VERSION.SDK_INT >= 33) permissions += Manifest.permission.POST_NOTIFICATIONS
            requestPermissions(permissions.toTypedArray(), 1)
        }
        step(column, "2. Display over other apps", { Settings.canDrawOverlays(this) }) {
            startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
        }
        step(column, "3. Accessibility (turn on Maatu)", ::accessibilityOn) {
            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
        }
        step(column, "4. No battery restrictions", { getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName) }) {
            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
        }
        column.addView(TextView(this).apply {
            text = "\nThen focus any text field: tap the bubble to start, tap again to stop. Long-press it to change language, or to cancel while recording. Drag it to move. Select text first to speak an edit for it.\nAfter a restart, open Maatu once to re-enable the microphone.\n"
        })
        column.addView(EditText(this).apply { hint = "Try it here" })

        column.addView(TextView(this).apply { text = "\nLanguage (long-press the bubble to step through the first four)" })
        column.addView(choice(Prefs.ALL_LANGUAGES, Prefs.language(this)) { Prefs.setLanguage(this, it) })
        column.addView(TextView(this).apply { text = "Mode" })
        val modes = Spinner(this)
        column.addView(modes)
        loadModes(modes)
        column.addView(TextView(this).apply { text = "Cleanup" })
        column.addView(choice(listOf("full", "light", "off"), Prefs.cleanup(this)) { Prefs.setCleanup(this, it) })
        column.addView(TextView(this).apply { text = "Bubble size" })
        column.addView(choice(listOf("44", "56", "72"), Prefs.bubbleSize(this).toString()) { Prefs.setBubbleSize(this, it.toInt()) })
        column.addView(CheckBox(this).apply {
            text = "Save text history on the gateway"
            isChecked = Prefs.historyOn(this@MainActivity)
            setOnCheckedChangeListener { _, checked -> Prefs.setHistoryOn(this@MainActivity, checked) }
        })
        val hidden = EditText(this).apply {
            hint = "Hide the bubble in these apps (package names, comma-separated)"
            setText(Prefs.hiddenApps(this@MainActivity))
        }
        column.addView(hidden)
        column.addView(Button(this).apply {
            text = "Save hidden apps"
            isAllCaps = false
            setOnClickListener {
                Prefs.setHiddenApps(this@MainActivity, hidden.text.toString())
                Toast.makeText(this@MainActivity, "Saved", Toast.LENGTH_SHORT).show()
            }
        })
        column.addView(Button(this).apply {
            text = "Hide the bubble for 1 hour"
            isAllCaps = false
            setOnClickListener {
                Prefs.setSnoozedUntil(this@MainActivity, System.currentTimeMillis() + 3_600_000)
                Toast.makeText(this@MainActivity, "Hidden for 1 hour. Tap again in an hour, or press Show to bring it back.", Toast.LENGTH_LONG).show()
            }
        })
        column.addView(Button(this).apply {
            text = "Show the bubble again"
            isAllCaps = false
            setOnClickListener { Prefs.setSnoozedUntil(this@MainActivity, 0) }
        })
        column.addView(Button(this).apply {
            text = "History"
            isAllCaps = false
            setOnClickListener { startActivity(Intent(this@MainActivity, HistoryActivity::class.java)) }
        })
        setContentView(ScrollView(this).apply {
            // Android 15+ draws edge to edge; without this the first field sits under the status bar.
            fitsSystemWindows = true
            addView(column)
        })
    }

    override fun onResume() {
        super.onResume()
        for ((button, done) in steps) {
            button.text = button.text.toString().removePrefix("✓ ").let { if (done()) "✓ $it" else it }
        }
        // Started while the app is visible, which is what lets it keep the microphone in the background.
        if (hasMicrophone()) MicService.start(this)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) = onResume()

    private fun step(parent: LinearLayout, label: String, done: () -> Boolean, action: () -> Unit) {
        val button = Button(this).apply {
            text = label
            isAllCaps = false
            setOnClickListener { action() }
        }
        steps += button to done
        parent.addView(button)
    }

    /** Fills the mode picker from the gateway. "Automatic" lets the gateway choose by app. */
    private fun loadModes(spinner: Spinner) {
        thread {
            val rows = runCatching { JSONArray(Gateway.get(this, "modes")) }.getOrNull() ?: return@thread
            val ids = listOf("") + (0 until rows.length()).map { rows.getJSONObject(it).optString("id") }
            val names = listOf("Automatic") + (0 until rows.length()).map { rows.getJSONObject(it).optString("name") }
            runOnUiThread {
                spinner.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, names)
                spinner.setSelection(ids.indexOf(Prefs.modeId(this)).coerceAtLeast(0))
                spinner.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
                    override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) = Prefs.setModeId(this@MainActivity, ids[position])
                    override fun onNothingSelected(parent: AdapterView<*>?) {}
                }
            }
        }
    }

    private fun choice(options: List<String>, current: String, onPick: (String) -> Unit) = Spinner(this).apply {
        adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_spinner_dropdown_item, options)
        setSelection(options.indexOf(current).coerceAtLeast(0))
        onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) = onPick(options[position])
            override fun onNothingSelected(parent: AdapterView<*>?) {}
        }
    }

    private fun hasMicrophone() = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun accessibilityOn(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
        return enabled.contains("$packageName/")
    }
}
