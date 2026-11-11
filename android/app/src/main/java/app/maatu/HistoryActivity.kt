package app.maatu

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.os.Bundle
import android.widget.ArrayAdapter
import android.widget.ListView
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread

/** Recent dictations from the gateway. Tap one to copy it. */
class HistoryActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val list = ListView(this).apply { fitsSystemWindows = true }
        setContentView(list)
        thread {
            val result = runCatching {
                val week = JSONObject(Gateway.get(this, "stats")).getJSONObject("this_week")
                val speed = if (week.isNull("words_per_minute")) "" else ", ${week.optInt("words_per_minute")} words a minute"
                val summary = "This week: ${week.optInt("dictations")} dictations, ${week.optInt("words")} words$speed"
                val rows = JSONArray(Gateway.get(this, "history?limit=100"))
                listOf(summary) + (0 until rows.length()).map { rows.getJSONObject(it).optString("text") }
            }
            runOnUiThread {
                val texts = result.getOrElse { listOf(it.message ?: "Could not load history") }
                list.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, texts.ifEmpty { listOf("Nothing dictated yet") })
                if (result.isSuccess) {
                    list.setOnItemClickListener { _, _, position, _ ->
                        getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Maatu", texts[position]))
                        Toast.makeText(this, "Copied", Toast.LENGTH_SHORT).show()
                    }
                }
            }
        }
    }
}
