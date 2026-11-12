package app.maatu

import android.content.Context
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

/** Client for the Maatu Worker. Call off the main thread. */
object Gateway {
    /** GET a JSON route, such as "history?limit=50". Returns the response body. */
    fun get(context: Context, path: String): String {
        val endpoint = Prefs.endpoint(context)
        val token = Prefs.token(context)
        if (!endpoint.startsWith("https://") || token.isEmpty()) throw IOException("Set the endpoint and token first")
        val connection = URL("$endpoint/$path").openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 10_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("Authorization", "Bearer $token")
            if (connection.responseCode >= 300) throw IOException("Gateway error ${connection.responseCode}")
            return connection.inputStream.bufferedReader().use { it.readText() }
        } catch (e: java.net.UnknownHostException) {
            throw IOException("Offline: the gateway is unreachable")
        } finally {
            connection.disconnect()
        }
    }

    /** PUT a JSON body, such as settings. Returns the response body. */
    fun put(context: Context, path: String, body: JSONObject): String {
        val endpoint = Prefs.endpoint(context)
        val token = Prefs.token(context)
        if (!endpoint.startsWith("https://") || token.isEmpty()) throw IOException("Set the endpoint and token first")
        val connection = URL("$endpoint/$path").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "PUT"
            connection.connectTimeout = 10_000
            connection.readTimeout = 20_000
            connection.doOutput = true
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Content-Type", "application/json")
            connection.outputStream.use { it.write(body.toString().toByteArray()) }
            val status = connection.responseCode
            val text = (if (status < 300) connection.inputStream else connection.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            if (status >= 300) throw IOException(runCatching { JSONObject(text).optString("error") }.getOrNull()?.takeIf { it.isNotEmpty() } ?: "Gateway error $status")
            return text
        } catch (e: java.net.UnknownHostException) {
            throw IOException("Offline: the gateway is unreachable")
        } finally {
            connection.disconnect()
        }
    }

    /** Returns the cleaned text. Throws IOException with a message fit to show the user. */
    fun dictate(context: Context, wav: ByteArray, fields: Map<String, String>): String {
        val endpoint = Prefs.endpoint(context)
        val token = Prefs.token(context)
        if (!endpoint.startsWith("https://") || token.isEmpty()) throw IOException("Open Maatu and set the endpoint and token")

        val boundary = "maatu-${UUID.randomUUID()}"
        val body = ByteArrayOutputStream()
        for ((name, value) in fields) {
            body.write("--$boundary\r\nContent-Disposition: form-data; name=\"$name\"\r\n\r\n$value\r\n".toByteArray())
        }
        body.write("--$boundary\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".toByteArray())
        body.write(wav)
        body.write("\r\n--$boundary--\r\n".toByteArray())

        val connection = URL("$endpoint/dictate").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 10_000
            connection.readTimeout = 40_000
            connection.doOutput = true
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
            connection.setFixedLengthStreamingMode(body.size())
            connection.outputStream.use { body.writeTo(it) }

            val status = connection.responseCode
            val stream = if (status < 300) connection.inputStream else connection.errorStream
            val json = runCatching { JSONObject(stream?.bufferedReader()?.use { it.readText() } ?: "") }.getOrNull()
            if (status >= 300) throw IOException("Gateway error $status: ${json?.optString("error") ?: "request failed"}")
            return json?.optString("text") ?: throw IOException("Gateway sent an unreadable reply")
        } catch (e: java.net.UnknownHostException) {
            throw IOException("Offline: the gateway is unreachable")
        } catch (e: java.net.SocketTimeoutException) {
            throw IOException("The gateway timed out")
        } finally {
            connection.disconnect()
        }
    }
}
