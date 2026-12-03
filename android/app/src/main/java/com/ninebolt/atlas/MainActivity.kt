package com.ninebolt.atlas

import android.annotation.SuppressLint
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Message
import android.text.InputType
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.ArrayAdapter
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.text.TextUtils
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.net.URLEncoder

/**
 * Atlas for Android: a small tabbed browser on black.
 * Each tab is a WebView; the new-tab page is assets/home.html.
 */
class MainActivity : ComponentActivity() {

    private class Tab(val view: WebView) {
        var title: String = ""
    }

    private val tabs = mutableListOf<Tab>()
    private var current = -1
    private val closed = ArrayDeque<String>()

    private lateinit var container: FrameLayout
    private lateinit var address: EditText
    private lateinit var tabCount: TextView
    private lateinit var progress: ProgressBar
    private lateinit var tabStrip: HorizontalScrollView
    private lateinit var tabRow: LinearLayout
    // Lets pages (and the new-tab page's wallpaper picker) choose a photo or file.
    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private val pickFile = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        fileCallback?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(r.resultCode, r.data))
        fileCallback = null
    }
    private val prefs by lazy { getSharedPreferences("atlas", Context.MODE_PRIVATE) }

    private val home = "file:///android_asset/home.html"
    private val accent = Color.parseColor("#2F6BFF")
    // Frosted-glass look: misty paper background, dark ink, milky white pills.
    private val paper = Color.parseColor("#DFE7EE")
    private val ink = Color.parseColor("#1D1F23")
    private fun glassPill(radius: Int) = GradientDrawable().apply {
        setColor(Color.parseColor("#B3FFFFFF")); setStroke(dp(1), Color.WHITE); cornerRadius = dp(radius).toFloat()
    }

    private val engines = linkedMapOf(
        "DuckDuckGo" to "https://duckduckgo.com/?q=",
        "Google" to "https://www.google.com/search?q=",
        "Bing" to "https://www.bing.com/search?q=",
        "Brave" to "https://search.brave.com/search?q=",
        "Startpage" to "https://www.startpage.com/do/search?query=",
        "Ecosia" to "https://www.ecosia.org/search?q="
    )
    private val shortcuts = mapOf(
        "w" to "https://en.wikipedia.org/w/index.php?search=",
        "yt" to "https://www.youtube.com/results?search_query=",
        "gh" to "https://github.com/search?q=",
        "r" to "https://www.reddit.com/search/?q=",
        "a" to "https://www.amazon.com/s?k=",
        "m" to "https://www.google.com/maps/search/",
        "g" to "https://www.google.com/search?q="
    )
    private val blocked = listOf(
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "google-analytics.com",
        "googletagmanager.com", "googletagservices.com", "adservice.google.com", "amazon-adsystem.com",
        "adnxs.com", "adsrvr.org", "criteo.com", "criteo.net", "taboola.com", "outbrain.com",
        "scorecardresearch.com", "quantserve.com", "rubiconproject.com", "pubmatic.com", "openx.net",
        "casalemedia.com", "moatads.com", "hotjar.com", "chartbeat.com", "ads-twitter.com",
        "yieldmo.com", "smartadserver.com", "33across.com", "media.net", "adform.net", "popads.net",
        "propellerads.com", "mgid.com", "revcontent.com", "teads.tv", "indexww.com", "bidswitch.net",
        "mathtag.com", "demdex.net", "omtrdc.net", "adsafeprotected.com", "clarity.ms"
    )

    // Engine names as the other Atlas apps (and saves) call them.
    private val engineKeys = mapOf("ddg" to "DuckDuckGo", "google" to "Google", "bing" to "Bing", "brave" to "Brave", "startpage" to "Startpage", "ecosia" to "Ecosia")

    /**
     * Lets the new-tab page (and only it) read and change a few things for first-run setup and auto-save.
     * Every call checks that the page asking is Atlas's own home page, never a website.
     */
    private inner class Bridge {
        @Volatile var pageUrl = ""
        private fun ok() = pageUrl.startsWith(home)

        @JavascriptInterface fun getEngine(): String {
            if (!ok()) return ""
            val name = prefs.getString("engine", "DuckDuckGo")
            return engineKeys.entries.firstOrNull { it.value == name }?.key ?: "ddg"
        }

        @JavascriptInterface fun setEngine(key: String) {
            if (!ok()) return
            engineKeys[key]?.let { prefs.edit().putString("engine", it).apply() }
        }

        @JavascriptInterface fun getTabs(): String {
            if (!ok()) return "[]"
            return prefs.getString("tabInfo", "[]") ?: "[]"
        }

        @JavascriptInterface fun openTabs(json: String) {
            if (!ok()) return
            val urls = runCatching { JSONArray(json) }.getOrNull() ?: return
            runOnUiThread {
                val have = tabs.mapNotNull { it.view.url }.toSet()
                for (i in 0 until minOf(urls.length(), 20)) {
                    val u = urls.optString(i)
                    if (u.startsWith("http") && u !in have) newTab(u, select = false)
                }
                saveSession()
            }
        }
    }

    private var mobileUA: String? = null
    private val DESKTOP_UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WebView.setWebContentsDebuggingEnabled(false)
        CookieManager.getInstance().setAcceptCookie(true)
        setContentView(buildLayout())
        window.statusBarColor = paper
        window.navigationBarColor = paper
        androidx.core.view.WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = true
            isAppearanceLightNavigationBars = true
        }

        val saved = runCatching { JSONArray(prefs.getString("session", "[]")) }.getOrNull()
        if (saved != null) for (i in 0 until saved.length()) newTab(saved.getString(i), select = false)
        val launchUrl = intent?.data?.toString()
        when {
            launchUrl != null -> newTab(launchUrl)
            tabs.isEmpty() -> newTab(home)
            else -> select(tabs.lastIndex)
        }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                val v = currentView()
                when {
                    address.hasFocus() -> address.clearFocus()
                    v != null && v.canGoBack() -> v.goBack()
                    else -> { isEnabled = false; onBackPressedDispatcher.onBackPressed(); isEnabled = true }
                }
            }
        })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.data?.toString()?.let { newTab(it) }
    }

    override fun onPause() {
        super.onPause()
        saveSession()
        CookieManager.getInstance().flush()
    }

    // ---------- Layout (built in code: no XML needed) ----------

    private fun pill(color: Int, radius: Int) = GradientDrawable().apply {
        setColor(color); cornerRadius = dp(radius).toFloat()
    }

    private fun iconButton(label: String, onClick: () -> Unit) = TextView(this).apply {
        text = label
        textSize = 22f
        setTextColor(ink)
        gravity = Gravity.CENTER
        layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
        setOnClickListener { onClick() }
    }

    private fun buildLayout(): View {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(paper)
            fitsSystemWindows = true
        }
        progress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            progressTintList = android.content.res.ColorStateList.valueOf(accent)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(2))
            visibility = View.INVISIBLE
        }
        container = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
            setBackgroundColor(paper)
        }
        address = EditText(this).apply {
            hint = "Search or type a URL"
            setHintTextColor(Color.parseColor("#8A9099"))
            setTextColor(ink)
            textSize = 16f
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = EditorInfo.IME_ACTION_GO
            setSelectAllOnFocus(true)
            background = glassPill(22)
            setPadding(dp(18), 0, dp(18), 0)
            layoutParams = LinearLayout.LayoutParams(0, dp(44), 1f).apply { marginStart = dp(6); marginEnd = dp(6) }
            setOnEditorActionListener { _, actionId, event ->
                if (actionId == EditorInfo.IME_ACTION_GO || event?.keyCode == KeyEvent.KEYCODE_ENTER) {
                    go(text.toString()); true
                } else false
            }
            setOnFocusChangeListener { _, has -> if (!has) showUrl() }
        }
        tabCount = TextView(this).apply {
            textSize = 14f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(ink)
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                setStroke(dp(2), ink); cornerRadius = dp(7).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(dp(28), dp(28)).apply { marginStart = dp(8); marginEnd = dp(8) }
            setOnClickListener { showTabs() }
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(8), dp(6), dp(8))
            setBackgroundColor(paper)
            addView(iconButton("‹") { currentView()?.let { if (it.canGoBack()) it.goBack() } })
            addView(address)
            addView(tabCount)
            addView(iconButton("⋯") { showMenu() })
        }
        tabRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(dp(8), dp(6), dp(8), 0)
        }
        tabStrip = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            setBackgroundColor(paper)
            addView(tabRow)
        }
        root.addView(progress)
        root.addView(container)
        root.addView(tabStrip)
        root.addView(bar)
        return root
    }

    // ---------- Tabs ----------

    private fun currentView(): WebView? = tabs.getOrNull(current)?.view

    @SuppressLint("SetJavaScriptEnabled")
    private fun makeWebView(): WebView {
        val view = WebView(this)
        view.setBackgroundColor(paper)
        with(view.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            loadWithOverviewMode = true
            useWideViewPort = true
            setSupportZoom(true)
            builtInZoomControls = true
            displayZoomControls = false
            setSupportMultipleWindows(true)
            javaScriptCanOpenWindowsAutomatically = false
            mediaPlaybackRequiresUserGesture = true
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            allowFileAccess = false
            // Look like regular Chrome so sites (Google sign-in, YouTube) treat Atlas as a normal browser.
            mobileUA = userAgentString.replace("; wv", "").replace(Regex(" Version/\\S+"), "")
            userAgentString = if (prefs.getBoolean("desktop", false)) DESKTOP_UA else mobileUA
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(view, true)
        val bridge = Bridge()
        view.addJavascriptInterface(bridge, "AtlasApp")
        view.webViewClient = object : WebViewClient() {
            override fun onPageStarted(v: WebView, url: String, favicon: android.graphics.Bitmap?) {
                bridge.pageUrl = url
            }

            override fun shouldOverrideUrlLoading(v: WebView, request: WebResourceRequest): Boolean {
                val uri = request.url
                val scheme = uri.scheme?.lowercase() ?: return false
                if (scheme == "http" || scheme == "https" || scheme == "file" || scheme == "about" || scheme == "data" || scheme == "javascript") {
                    return false // stays in Atlas (YouTube and friends don't jump to their apps)
                }
                if (scheme == "intent") {
                    runCatching { Intent.parseUri(uri.toString(), Intent.URI_INTENT_SCHEME) }.getOrNull()?.let { intent ->
                        val fallback = intent.getStringExtra("browser_fallback_url")
                        if (fallback != null) { v.loadUrl(fallback); return true }
                        tryStart(intent)
                    }
                    return true
                }
                tryStart(Intent(Intent.ACTION_VIEW, uri)) // tel:, mailto:, maps:, market: …
                return true
            }

            override fun shouldInterceptRequest(v: WebView, request: WebResourceRequest): WebResourceResponse? {
                val host = request.url.host ?: return null
                if (prefs.getBoolean("blockAds", true) && !request.isForMainFrame && blocked.any { host == it || host.endsWith(".$it") }) {
                    return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
                }
                return null
            }

            override fun onPageFinished(v: WebView, url: String) {
                bridge.pageUrl = v.url ?: url
                if (v == currentView()) { showUrl(); progress.visibility = View.INVISIBLE }
                saveSession()
            }
        }
        view.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(v: WebView, newProgress: Int) {
                if (v != currentView()) return
                progress.progress = newProgress
                progress.visibility = if (newProgress in 1..99) View.VISIBLE else View.INVISIBLE
            }

            override fun onReceivedTitle(v: WebView, title: String?) {
                tabs.firstOrNull { it.view == v }?.title = title ?: ""
                refreshTabBar()
            }

            // Links that open a new window become a new tab.
            override fun onCreateWindow(v: WebView, isDialog: Boolean, isUserGesture: Boolean, resultMsg: Message): Boolean {
                val tab = newTab(null)
                (resultMsg.obj as WebView.WebViewTransport).webView = tab.view
                resultMsg.sendToTarget()
                return true
            }

            override fun onShowFileChooser(v: WebView, cb: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
                fileCallback?.onReceiveValue(null)
                fileCallback = cb
                return try { pickFile.launch(params.createIntent()); true } catch (e: Exception) { fileCallback = null; false }
            }

            override fun onCloseWindow(window: WebView) {
                val i = tabs.indexOfFirst { it.view == window }
                if (i >= 0) closeTab(i)
            }
        }
        return view
    }

    private fun newTab(url: String?, select: Boolean = true): Tab {
        val tab = Tab(makeWebView())
        tabs.add(if (current in tabs.indices) current + 1 else tabs.size, tab)
        if (url != null) tab.view.loadUrl(url)
        if (select) select(tabs.indexOf(tab)) else updateCount()
        return tab
    }

    private fun select(index: Int) {
        current = index
        container.removeAllViews()
        currentView()?.let { container.addView(it, FrameLayout.LayoutParams(-1, -1)) }
        updateCount()
        showUrl()
    }

    private fun closeTab(index: Int) {
        if (index !in tabs.indices) return
        val tab = tabs.removeAt(index)
        tab.view.url?.takeIf { it.startsWith("http") }?.let { closed.addLast(it) }
        container.removeView(tab.view)
        tab.view.destroy()
        if (tabs.isEmpty()) { current = -1; newTab(home); return }
        select(index.coerceAtMost(tabs.lastIndex))
        saveSession()
    }

    private fun updateCount() { tabCount.text = tabs.size.toString(); refreshTabBar() }

    private fun tabLabel(t: Tab): String {
        val url = t.view.url ?: ""
        return t.title.ifBlank { if (url.startsWith("file:") || url.isEmpty()) "New Tab" else Uri.parse(url).host?.removePrefix("www.") ?: url }
    }

    /** The row of open tabs above the address bar: tap to switch, hold to close. */
    private fun refreshTabBar() {
        if (!::tabRow.isInitialized) return
        tabStrip.visibility = if (prefs.getBoolean("tabBar", true)) View.VISIBLE else View.GONE
        tabRow.removeAllViews()
        tabs.forEachIndexed { i, t ->
            tabRow.addView(TextView(this).apply {
                text = tabLabel(t)
                textSize = 13f
                maxWidth = dp(170)
                isSingleLine = true
                ellipsize = TextUtils.TruncateAt.END
                setTextColor(if (i == current) ink else Color.parseColor("#555B63"))
                background = GradientDrawable().apply {
                    setColor(if (i == this@MainActivity.current) Color.WHITE else Color.parseColor("#99FFFFFF")); cornerRadius = dp(15).toFloat()
                    setStroke(dp(1), if (i == this@MainActivity.current) Color.parseColor("#1D1F23") else Color.parseColor("#D9FFFFFF"))
                }
                setPadding(dp(14), dp(7), dp(14), dp(7))
                layoutParams = LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(6) }
                setOnClickListener { select(i) }
                setOnLongClickListener { closeTab(i); true }
            })
        }
        tabRow.addView(TextView(this).apply {
            text = "+"; textSize = 17f; setTextColor(ink)
            background = GradientDrawable().apply { setColor(Color.parseColor("#99FFFFFF")); setStroke(dp(1), Color.parseColor("#D9FFFFFF")); cornerRadius = dp(15).toFloat() }
            setPadding(dp(14), dp(4), dp(14), dp(4))
            setOnClickListener { newTab(home) }
        })
        tabStrip.post { tabRow.getChildAt(current)?.let { tabStrip.smoothScrollTo(maxOf(0, it.left - dp(40)), 0) } }
    }

    private fun showUrl() {
        if (address.hasFocus()) return
        val url = currentView()?.url
        address.setText(if (url == null || url.startsWith("file:")) "" else url)
    }

    private fun saveSession() {
        val urls = JSONArray()
        val info = JSONArray()
        tabs.forEach { t ->
            val u = t.view.url ?: return@forEach
            if (!u.startsWith("http")) return@forEach
            urls.put(u)
            info.put(JSONObject().put("url", u).put("title", t.title))
        }
        prefs.edit().putString("session", urls.toString()).putString("tabInfo", info.toString()).apply()
    }

    // ---------- Address bar ----------

    private fun resolve(text: String): String? {
        val t = text.trim()
        if (t.isEmpty()) return null
        Regex("^(\\S+)\\s+(.+)$").find(t)?.let { m ->
            shortcuts[m.groupValues[1].lowercase()]?.let { return it + URLEncoder.encode(m.groupValues[2], "UTF-8") }
        }
        if (Regex("^[a-zA-Z][a-zA-Z0-9+.-]*://").containsMatchIn(t)) return t
        if (!t.contains(' ') && Regex("^[^\\s/]+\\.[a-zA-Z]{2,}(:\\d+)?([/?#].*)?$").matches(t)) return "https://$t"
        val engine = engines[prefs.getString("engine", "DuckDuckGo")] ?: engines.values.first()
        return engine + URLEncoder.encode(t, "UTF-8")
    }

    private fun go(text: String) {
        val url = resolve(text) ?: return
        currentView()?.loadUrl(url) ?: newTab(url)
        address.clearFocus()
        (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).hideSoftInputFromWindow(address.windowToken, 0)
    }

    // ---------- Sheets ----------

    private fun dark() = AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Light_Dialog_Alert)

    private fun showTabs() {
        val titles = tabs.mapIndexed { i, t ->
            val url = t.view.url ?: ""
            val label = t.title.ifBlank { if (url.startsWith("file:") || url.isEmpty()) "New Tab" else Uri.parse(url).host ?: url }
            (if (i == current) "●  " else "     ") + label
        }
        val adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, titles)
        val dialog = dark()
            .setTitle("Tabs (${tabs.size}) · hold to close")
            .setAdapter(adapter) { _, which -> select(which) }
            .setPositiveButton("New tab") { _, _ -> newTab(home) }
            .setNeutralButton("Close all") { _, _ ->
                while (tabs.isNotEmpty()) { val t = tabs.removeAt(0); container.removeView(t.view); t.view.destroy() }
                current = -1; newTab(home); saveSession()
            }
            .create()
        dialog.show()
        dialog.listView?.setOnItemLongClickListener { _, _, position, _ ->
            closeTab(position); dialog.dismiss(); showTabs(); true
        }
    }

    private fun showMenu() {
        val items = arrayOf("New tab", "Reopen closed tab", "Reload", "Forward", "Share", "Add to favorites", "Settings", "Clear browsing data")
        dark().setItems(items) { _, which ->
            val v = currentView()
            when (which) {
                0 -> newTab(home)
                1 -> closed.removeLastOrNull()?.let { newTab(it) }
                2 -> v?.reload()
                3 -> if (v?.canGoForward() == true) v.goForward()
                4 -> v?.url?.takeIf { it.startsWith("http") }?.let {
                    startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, it), "Share"))
                }
                5 -> v?.url?.takeIf { it.startsWith("http") }?.let { addFavorite(tabs[current].title.ifBlank { Uri.parse(it).host ?: it }, it) }
                6 -> showSettings()
                7 -> {
                    CookieManager.getInstance().removeAllCookies(null)
                    tabs.forEach { it.view.clearCache(true); it.view.clearHistory() }
                    android.webkit.WebStorage.getInstance().deleteAllData()
                }
            }
        }.show()
    }

    private fun showSettings() {
        val labels = arrayOf("Block ads & trackers", "Tab bar above the address bar", "Desktop sites")
        val keys = arrayOf("blockAds", "tabBar", "desktop")
        val defaults = booleanArrayOf(true, true, false)
        val checked = BooleanArray(keys.size) { prefs.getBoolean(keys[it], defaults[it]) }
        dark().setTitle("Settings")
            .setMultiChoiceItems(labels, checked) { _, which, on ->
                prefs.edit().putBoolean(keys[which], on).apply()
                when (keys[which]) {
                    "tabBar" -> refreshTabBar()
                    "desktop" -> tabs.forEach { t ->
                        t.view.settings.userAgentString = if (on) DESKTOP_UA else (mobileUA ?: t.view.settings.userAgentString)
                        t.view.reload()
                    }
                    "blockAds" -> currentView()?.reload()
                }
            }
            .setPositiveButton("Search engine…") { _, _ -> pickEngine() }
            .setNegativeButton("Done", null)
            .show()
    }

    private fun pickEngine() {
        val names = engines.keys.toTypedArray()
        val cur = names.indexOf(prefs.getString("engine", "DuckDuckGo")).coerceAtLeast(0)
        dark().setTitle("Search with").setSingleChoiceItems(names, cur) { d, which ->
            prefs.edit().putString("engine", names[which]).apply(); d.dismiss()
        }.show()
    }

    /** Favorites live in the home page's own storage; this adds one from the current site. */
    private fun addFavorite(name: String, url: String) {
        val js = "(function(){try{var f=JSON.parse(localStorage.getItem('atlas.favs')||'null')||window.DEFAULT_FAVS.slice();" +
            "f.push([" + JSONObject.quote(name) + "," + JSONObject.quote(url) + "]);" +
            "localStorage.setItem('atlas.favs',JSON.stringify(f));}catch(e){}})()"
        val home = makeWebView()
        home.webViewClient = object : WebViewClient() {
            override fun onPageFinished(v: WebView, u: String) { v.evaluateJavascript(js) { v.destroy() } }
        }
        home.loadUrl(this.home)
    }

    private fun tryStart(intent: Intent) {
        try { startActivity(intent) } catch (_: ActivityNotFoundException) {}
    }
}
