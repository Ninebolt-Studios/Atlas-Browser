package com.ninebolt.atlas

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/** Sites you've visited (on this phone only), newest first, at most 1000. */
object History {
    class Item(val url: String, var title: String, var time: Long)

    private var items: MutableList<Item>? = null
    private fun file(ctx: Context) = File(ctx.filesDir, "history.json")

    private fun all(ctx: Context): MutableList<Item> = items ?: runCatching {
        val a = JSONArray(file(ctx).readText())
        (0 until a.length()).map { a.getJSONObject(it).let { o -> Item(o.getString("u"), o.optString("t"), o.optLong("d")) } }.toMutableList()
    }.getOrDefault(mutableListOf()).also { items = it }

    private fun save(ctx: Context) {
        val a = JSONArray()
        all(ctx).forEach { a.put(JSONObject().put("u", it.url).put("t", it.title).put("d", it.time)) }
        runCatching { file(ctx).writeText(a.toString()) }
    }

    fun add(ctx: Context, url: String, title: String) {
        val list = all(ctx)
        list.take(20).firstOrNull { it.url == url }?.let { list.remove(it) }
        list.add(0, Item(url, title, System.currentTimeMillis()))
        while (list.size > 1000) list.removeAt(list.lastIndex)
        save(ctx)
    }

    /** Sites you keep coming back to: hosts with the most visits (at least 3), newest address for each. */
    fun mostVisited(ctx: Context, skipHosts: Set<String>, limit: Int): List<Item> {
        val counts = HashMap<String, Int>(); val newest = LinkedHashMap<String, Item>()
        for (h in all(ctx)) {
            val host = runCatching { java.net.URI(h.url).host?.removePrefix("www.") }.getOrNull() ?: continue
            if (host in skipHosts) continue
            counts[host] = (counts[host] ?: 0) + 1
            if (host !in newest) newest[host] = h
        }
        return counts.filter { it.value >= 3 }.entries.sortedByDescending { it.value }.take(limit).mapNotNull { newest[it.key] }
    }

    fun remove(ctx: Context, url: String) { all(ctx).removeAll { it.url == url }; save(ctx) }
    fun clear(ctx: Context) { all(ctx).clear(); save(ctx) }

    /** Matches the title or address, or the day: "tuesday", "yesterday", "last week", "nov 28". */
    fun search(ctx: Context, query: String, limit: Int): List<Item> {
        val q = query.trim().lowercase()
        val list = all(ctx)
        if (q.isEmpty()) return list.take(limit)
        val seen = HashSet<String>()
        return list.asSequence().filter { h ->
            h.title.lowercase().contains(q) || h.url.lowercase().contains(q) || (q.length >= 3 && dayWords(h.time).any { it.contains(q) || (it.length > 3 && q.contains(it)) })
        }.filter { seen.add(it.url) }.take(limit).toList()
    }

    private fun daysAgo(t: Long): Int {
        fun start(c: Calendar) = c.apply { set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0) }.timeInMillis
        val today = start(Calendar.getInstance())
        val then = start(Calendar.getInstance().apply { timeInMillis = t })
        return ((today - then) / 86_400_000L).toInt()
    }

    fun dayTitle(t: Long): String {
        val d = daysAgo(t)
        return when {
            d <= 0 -> "Today"
            d == 1 -> "Yesterday"
            d < 7 -> SimpleDateFormat("EEEE", Locale.getDefault()).format(t)
            else -> SimpleDateFormat("EEE, MMM d", Locale.getDefault()).format(t)
        }
    }

    private fun dayWords(t: Long): List<String> {
        val d = daysAgo(t)
        val words = mutableListOf(dayTitle(t).lowercase(), SimpleDateFormat("EEEE", Locale.getDefault()).format(t).lowercase(),
            SimpleDateFormat("MMM d", Locale.getDefault()).format(t).lowercase(), SimpleDateFormat("MMMM d", Locale.getDefault()).format(t).lowercase())
        if (d < 7) words.add("this week")
        if (d in 7..13) words.add("last week")
        return words
    }
}
