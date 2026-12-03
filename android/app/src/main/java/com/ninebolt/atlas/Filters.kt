package com.ninebolt.atlas

import android.content.Context
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * EasyList + EasyPrivacy (the lists uBlock Origin uses), downloaded on the phone and refreshed weekly.
 * Kept as three small lookups: blocked domains, allowed domains, and per-site things to hide.
 * Nothing is bundled, so the app stays tiny; until the first download the built-in list is used.
 */
object Filters {
    @Volatile var blocked: Set<String> = emptySet(); private set
    @Volatile var blockedFirstParty: Set<String> = emptySet(); private set
    @Volatile var allowed: Set<String> = emptySet(); private set
    @Volatile var hide: Map<String, String> = emptyMap(); private set
    @Volatile var genericCss: String = ""; private set
    @Volatile var updatedAt = 0L; private set
    val count get() = blocked.size + blockedFirstParty.size + hide.size

    private val sources = listOf(
        listOf("https://easylist.to/easylist/easylist.txt", "https://easylist-downloads.adblockplus.org/easylist.txt"),
        listOf("https://easylist.to/easylist/easyprivacy.txt", "https://easylist-downloads.adblockplus.org/easyprivacy.txt")
    )

    private fun file(ctx: Context) = File(ctx.filesDir, "filters.txt")

    /** Loads the last download (call off the main thread). */
    fun load(ctx: Context) {
        val f = file(ctx)
        if (f.exists()) runCatching { read(f.readText()) }
        updatedAt = ctx.getSharedPreferences("atlas", Context.MODE_PRIVATE).getLong("filtersAt", 0)
    }

    val stale get() = System.currentTimeMillis() - updatedAt > 7L * 24 * 3600 * 1000

    /** Downloads and converts the lists (off the main thread). Returns an error message, or null. */
    fun update(ctx: Context): String? {
        val texts = sources.map { mirrors -> mirrors.firstNotNullOfOrNull { fetch(it) } ?: return "Couldn't download the block lists." }
        val out = convert(texts)
        if (out.isEmpty()) return "The block lists were empty."
        file(ctx).writeText(out)
        read(out)
        updatedAt = System.currentTimeMillis()
        ctx.getSharedPreferences("atlas", Context.MODE_PRIVATE).edit().putLong("filtersAt", updatedAt).apply()
        return null
    }

    private fun fetch(url: String): String? = runCatching {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 20000; c.readTimeout = 40000
        val t = if (c.responseCode == 200) c.inputStream.bufferedReader().use { it.readText() } else null
        c.disconnect()
        t?.takeIf { it.contains("[Adblock") }
    }.getOrNull()

    /** Our compact format: "b domain", "f domain" (first-party too), "a domain", "h site\tselectors", "g selector". */
    private fun convert(texts: List<String>): String {
        val sb = StringBuilder()
        val generic = LinkedHashSet<String>()
        val site = HashMap<String, MutableList<String>>()
        val domainRule = Regex("^\\|\\|([a-z0-9.-]+\\.[a-z]{2,})\\^?(\\$(.*))?$")
        for (text in texts) for (raw in text.lineSequence()) {
            val line = raw.trim()
            if (line.isEmpty() || line[0] == '!' || line[0] == '[') continue
            val hash = line.indexOf("##")
            if (hash >= 0) {
                val sel = line.substring(hash + 2)
                if (!safeSelector(sel)) continue
                if (hash == 0) { generic.add(sel); continue }
                for (d in line.substring(0, hash).split(',')) if (!d.startsWith("~") && !d.contains('*')) site.getOrPut(d.lowercase()) { mutableListOf() }.add(sel)
                continue
            }
            if (line.contains("#@#") || line.contains("#?#") || line.contains("#$#")) continue
            val allow = line.startsWith("@@")
            val m = domainRule.matchEntire(if (allow) line.substring(2) else line) ?: continue
            val domain = m.groupValues[1]
            val opts = m.groupValues[3].split(',').filter { it.isNotEmpty() }
            if (allow) {
                if (opts.all { it in setOf("document", "elemhide", "generichide", "third-party", "script", "image", "xmlhttprequest", "subdocument", "stylesheet") }) sb.append("a ").append(domain).append('\n')
                continue
            }
            when {
                opts.isEmpty() -> sb.append("f ").append(domain).append('\n')
                opts.all { it == "third-party" || it == "3p" || it in typeOpts } -> sb.append("b ").append(domain).append('\n')
            }
        }
        for ((d, sels) in site) sb.append("h ").append(d).append('\t').append(sels.joinToString(",")).append('\n')
        for (g in generic.take(6000)) sb.append("g ").append(g).append('\n')
        return sb.toString()
    }

    private val typeOpts = setOf("script", "image", "stylesheet", "xmlhttprequest", "subdocument", "media", "font", "ping", "other", "websocket", "object")

    private fun safeSelector(s: String) = s.isNotEmpty() && s.length < 300 && !s.contains(":-abp") && !s.contains(":has") &&
        !s.contains(":contains") && !s.contains(":xpath") && !s.contains("{") && !s.contains(":style") && !s.contains(":remove") && !s.startsWith("+js")

    private fun read(text: String) {
        val b = HashSet<String>(); val f = HashSet<String>(); val a = HashSet<String>(); val h = HashMap<String, String>()
        val g = StringBuilder()
        for (line in text.lineSequence()) {
            if (line.length < 3) continue
            val v = line.substring(2)
            when (line[0]) {
                'b' -> b.add(v)
                'f' -> f.add(v)
                'a' -> a.add(v)
                'h' -> { val tab = v.indexOf('\t'); if (tab > 0) h[v.substring(0, tab)] = v.substring(tab + 1) }
                'g' -> { if (g.isNotEmpty()) g.append(','); g.append(v) }
            }
        }
        blocked = b; blockedFirstParty = f; allowed = a; hide = h
        // :is() skips selectors it doesn't understand instead of dropping the whole rule.
        genericCss = if (g.isEmpty()) "" else ":is($g){display:none!important}"
    }

    /** Whether a request to [host] from a page on [page] should be blocked. */
    fun shouldBlock(host: String, page: String): Boolean {
        if (blocked.isEmpty() && blockedFirstParty.isEmpty()) return false
        if (matches(page, allowed)) return false
        var h = host
        while (true) {
            if (h in blockedFirstParty) return true
            if (h in blocked) return !(page == h || page.endsWith(".$h"))
            if (h in allowed) return false
            val dot = h.indexOf('.')
            if (dot < 0 || h.indexOf('.', dot + 1) < 0) return false
            h = h.substring(dot + 1)
        }
    }

    private fun matches(host: String, set: Set<String>): Boolean {
        var h = host
        while (true) {
            if (h in set) return true
            val dot = h.indexOf('.')
            if (dot < 0) return false
            h = h.substring(dot + 1)
        }
    }

    /** CSS hiding the ads on this site (its own rules plus the general ones). */
    fun cssFor(host: String): String {
        if (matches(host, allowed)) return ""
        val sb = StringBuilder(genericCss)
        var h = host
        while (true) {
            hide[h]?.let { sb.append(":is(").append(it).append("){display:none!important}") }
            val dot = h.indexOf('.')
            if (dot < 0) break
            h = h.substring(dot + 1)
        }
        return sb.toString()
    }
}
