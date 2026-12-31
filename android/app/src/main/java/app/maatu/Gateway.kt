package app.maatu

import android.content.Context
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

/** No network, or the gateway's address does not resolve: offline speech can take over. */
class OfflineException(context: Context) : IOException(context.getString(R.string.offline_unreachable))

/** Client for the Maatu Worker. Call off the main thread. */
object Gateway {
    /** A gateway error in words the user can act on. */
    private fun failure(context: Context, status: Int, detail: String?) = IOException(
        when (status) {
            401 -> context.getString(R.string.token_does_not_match)
            429 -> context.getString(R.string.too_many_requests)
            else -> if (detail.isNullOrEmpty()) context.getString(R.string.gateway_error, status) else context.getString(R.string.gateway_error_detail, status, detail)
        },
    )

    /** GET a JSON route, such as "history?limit=50". Returns the response body. */
    fun get(context: Context, path: String): String {
        val endpoint = Prefs.endpoint(context)
        val token = Prefs.token(context)
        if (!endpoint.startsWith("https://") || token.isEmpty()) throw IOException(context.getString(R.string.set_the_endpoint_and_token))
        val connection = URL("$endpoint/$path").openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 10_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("Authorization", "Bearer $token")
            if (connection.responseCode >= 300) throw failure(context, connection.responseCode, null)
            return connection.inputStream.bufferedReader().use { it.readText() }
        } catch (e: java.net.UnknownHostException) {
            throw OfflineException(context)
        } catch (e: java.net.ConnectException) {
            // Aeroplane mode with the address still cached: no route, rather than no name.
            throw OfflineException(context)
        } catch (e: java.net.SocketTimeoutException) {
            throw IOException(context.getString(R.string.the_gateway_timed_out))
        } finally {
            connection.disconnect()
        }
    }

    /** PUT a JSON body, such as settings. Returns the response body. */
    fun put(context: Context, path: String, body: JSONObject): String {
        val endpoint = Prefs.endpoint(context)
        val token = Prefs.token(context)
        if (!endpoint.startsWith("https://") || token.isEmpty()) throw IOException(context.getString(R.string.set_the_endpoint_and_token))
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
            if (status >= 300) throw failure(context, status, runCatching { JSONObject(text).optString("error") }.getOrNull())
            return text
        } catch (e: java.net.UnknownHostException) {
            throw OfflineException(context)
        } catch (e: java.net.ConnectException) {
            // Aeroplane mode with the address still cached: no route, rather than no name.
            throw OfflineException(context)
        } catch (e: java.net.SocketTimeoutException) {
            throw IOException(context.getString(R.string.the_gateway_timed_out))
        } finally {
            connection.disconnect()
        }
    }

    /** Returns the cleaned text. Throws IOException with a message fit to show the user. */
    fun dictate(context: Context, wav: ByteArray, fields: Map<String, String>): String {
        val endpoint = Prefs.endpoint(context)
        val token = Prefs.token(context)
        if (!endpoint.startsWith("https://") || token.isEmpty()) throw IOException(context.getString(R.string.open_maatu_and_set_the))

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
            // A ten-minute recording is transcribed in pieces and can take over a minute.
            connection.readTimeout = 90_000
            connection.doOutput = true
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
            connection.setFixedLengthStreamingMode(body.size())
            connection.outputStream.use { body.writeTo(it) }

            val status = connection.responseCode
            val stream = if (status < 300) connection.inputStream else connection.errorStream
            val json = runCatching { JSONObject(stream?.bufferedReader()?.use { it.readText() } ?: "") }.getOrNull()
            if (status >= 300) throw failure(context, status, json?.optString("error"))
            return json?.optString("text") ?: throw IOException(context.getString(R.string.gateway_sent_an_unreadable_reply))
        } catch (e: java.net.UnknownHostException) {
            throw OfflineException(context)
        } catch (e: java.net.ConnectException) {
            // Aeroplane mode with the address still cached: no route, rather than no name.
            throw OfflineException(context)
        } catch (e: java.net.SocketTimeoutException) {
            throw IOException(context.getString(R.string.the_gateway_timed_out))
        } finally {
            connection.disconnect()
        }
    }
}
