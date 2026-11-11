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
