package app.maatu

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Client settings stay on the device. The token is encrypted with a key held in the Android Keystore. */
object Prefs {
    private const val KEY_ALIAS = "maatu-token"
    private const val IV_BYTES = 12
    /** Every language offered, each in its own name; auto-detect comes first and is named by the caller. */
    val LANGUAGE_NAMES = linkedMapOf(
        "en" to "English", "es" to "Español", "fr" to "Français", "de" to "Deutsch", "it" to "Italiano", "pt" to "Português",
        "nl" to "Nederlands", "pl" to "Polski", "sv" to "Svenska", "tr" to "Türkçe", "ru" to "Русский", "uk" to "Українська",
        "ar" to "العربية", "hi" to "हिन्दी", "id" to "Bahasa Indonesia", "vi" to "Tiếng Việt", "ja" to "日本語", "ko" to "한국어", "zh" to "中文",
    )
    val LANGUAGES = listOf("auto") + LANGUAGE_NAMES.keys

    private fun prefs(context: Context) = context.getSharedPreferences("maatu", Context.MODE_PRIVATE)

    fun endpoint(context: Context): String = prefs(context).getString("endpoint", "") ?: ""
    fun setEndpoint(context: Context, value: String) = prefs(context).edit().putString("endpoint", value.trim().trimEnd('/')).apply()

    // "Mixed" is gone: auto-detect covers speech in more than one language.
    fun language(context: Context): String = prefs(context).getString("language", "auto")?.takeIf { it != "mixed" } ?: "auto"
    fun setLanguage(context: Context, value: String) = prefs(context).edit().putString("language", value).apply()

    /** The last text that reached an app, for the home screen. Kept on the phone only. */
    data class Delivery(val text: String, val app: String, val time: Long)

    fun lastDelivery(context: Context): Delivery? {
        val p = prefs(context)
        val text = p.getString("lastText", null) ?: return null
        return Delivery(text, p.getString("lastApp", "") ?: "", p.getLong("lastTime", 0))
    }

    fun setLastDelivery(context: Context, delivery: Delivery) =
        prefs(context).edit().putString("lastText", delivery.text).putString("lastApp", delivery.app).putLong("lastTime", delivery.time).apply()

    /** Gateway mode id, or empty to let the gateway pick by app. */
    fun modeId(context: Context): String = prefs(context).getString("modeId", "") ?: ""
    fun setModeId(context: Context, value: String) = prefs(context).edit().putString("modeId", value).apply()

    fun cleanup(context: Context): String = prefs(context).getString("cleanup", "full") ?: "full"
    fun setCleanup(context: Context, value: String) = prefs(context).edit().putString("cleanup", value).apply()

    /** Private mode: speech is turned into text on this phone and nothing is sent to the gateway. */
    fun privateMode(context: Context): Boolean = prefs(context).getBoolean("privateMode", false)
    fun setPrivateMode(context: Context, value: Boolean) = prefs(context).edit().putBoolean("privateMode", value).apply()

    fun historyOn(context: Context): Boolean = prefs(context).getBoolean("history", true)
    fun setHistoryOn(context: Context, value: Boolean) = prefs(context).edit().putBoolean("history", value).apply()

    /** Bubble diameter in dp. */
    fun bubbleSize(context: Context): Int = prefs(context).getInt("bubbleSize", 56)
    fun setBubbleSize(context: Context, value: Int) = prefs(context).edit().putInt("bubbleSize", value).apply()

    /** Where the user dragged the bubble: offset from the right edge and from the vertical centre, in pixels. */
    fun bubblePosition(context: Context): Pair<Int, Int> = prefs(context).let { it.getInt("bubbleX", -1) to it.getInt("bubbleY", 0) }
    fun setBubblePosition(context: Context, x: Int, y: Int) = prefs(context).edit().putInt("bubbleX", x).putInt("bubbleY", y).apply()

    fun snoozedUntil(context: Context): Long = prefs(context).getLong("snoozedUntil", 0)
    fun setSnoozedUntil(context: Context, value: Long) = prefs(context).edit().putLong("snoozedUntil", value).apply()

    /** Packages where the bubble stays hidden, such as payment apps. */
    const val DEFAULT_HIDDEN_APPS = "com.google.android.apps.nbu.paisa.user, com.phonepe.app, net.one97.paytm"
    fun hiddenApps(context: Context): String = prefs(context).getString("hiddenApps", DEFAULT_HIDDEN_APPS) ?: ""
    fun setHiddenApps(context: Context, value: String) = prefs(context).edit().putString("hiddenApps", value).apply()

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val spec = KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply { init(spec) }.generateKey()
    }

    fun setToken(context: Context, token: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        val sealed = cipher.iv + cipher.doFinal(token.trim().toByteArray())
        prefs(context).edit().putString("token", Base64.encodeToString(sealed, Base64.NO_WRAP)).apply()
    }

    fun token(context: Context): String = try {
        val sealed = Base64.decode(prefs(context).getString("token", ""), Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, sealed, 0, IV_BYTES))
        String(cipher.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES))
    } catch (e: Exception) {
        "" // never saved, or the keystore key was wiped: ask for the token again
    }
}
