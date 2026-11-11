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
    val LANGUAGES = listOf("auto", "en", "kn", "mixed")

    private fun prefs(context: Context) = context.getSharedPreferences("maatu", Context.MODE_PRIVATE)

    fun endpoint(context: Context): String = prefs(context).getString("endpoint", "") ?: ""
    fun setEndpoint(context: Context, value: String) = prefs(context).edit().putString("endpoint", value.trim().trimEnd('/')).apply()

    fun language(context: Context): String = prefs(context).getString("language", "auto") ?: "auto"
    fun setLanguage(context: Context, value: String) = prefs(context).edit().putString("language", value).apply()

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
