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
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast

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
            text = "\nThen focus any text field: tap the bubble to start, tap again to stop. Long-press it to change language.\nAfter a restart, open Maatu once to re-enable the microphone."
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

    private fun hasMicrophone() = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun accessibilityOn(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
        return enabled.contains("$packageName/")
    }
}
