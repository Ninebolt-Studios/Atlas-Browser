package com.ninebolt.atlas

import android.annotation.SuppressLint
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.ComponentCallbacks2
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.os.SystemClock
import android.text.InputType
import android.text.TextUtils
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
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.GridLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.DateFormat
import java.util.Date
import java.util.concurrent.Executors

/**
 * Atlas for Android: a small tabbed browser. Tabs are WebViews (Android's own Chrome engine), created only when a tab
 * is opened and released when it sits unused. The home page, setup and settings are native views.
 */
class MainActivity : ComponentActivity() {

    private class Tab(var url: String, var title: String = "") {
        var view: WebView? = null
        @Volatile var host = ""   // the page's site, read by the ad blocker on its own thread
        var hiddenAt = 0L
    }

    private val tabs = mutableListOf<Tab>()
    private var current = -1
    private val closed = ArrayDeque<String>()
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    private val prefs by lazy { getSharedPreferences("atlas", Context.MODE_PRIVATE) }

    private lateinit var shell: FrameLayout
    private lateinit var container: FrameLayout
    private lateinit var address: EditText
    private lateinit var tabCount: TextView
    private lateinit var progress: ProgressBar
    private lateinit var tabStrip: HorizontalScrollView
    private lateinit var tabRow: LinearLayout
    private lateinit var bar: LinearLayout
    private lateinit var backBtn: TextView
    private lateinit var menuBtn: TextView
    private lateinit var home: ScrollView
    private lateinit var homeCol: LinearLayout
    private lateinit var clockTime: TextView
    private lateinit var clockDate: TextView
    private lateinit var setup: FrameLayout
    private lateinit var setupCard: LinearLayout

    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private val pickFile = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        fileCallback?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(r.resultCode, r.data))
        fileCallback = null
    }
    private val pickPhoto = registerForActivityResult(ActivityResultContracts.GetContent()) { uri -> if (uri != null) savePhoto(uri) }

    private val engines = linkedMapOf(
        "ddg" to ("DuckDuckGo" to "https://duckduckgo.com/?q="),
        "google" to ("Google" to "https://www.google.com/search?q="),
        "bing" to ("Bing" to "https://www.bing.com/search?q="),
        "brave" to ("Brave" to "https://search.brave.com/search?q="),
        "startpage" to ("Startpage" to "https://www.startpage.com/do/search?query="),
        "ecosia" to ("Ecosia" to "https://www.ecosia.org/search?q=")
    )
    private val shortcuts = mapOf(
        "w" to "https://en.wikipedia.org/w/index.php?search=", "yt" to "https://www.youtube.com/results?search_query=",
        "gh" to "https://github.com/search?q=", "r" to "https://www.reddit.com/search/?q=", "a" to "https://www.amazon.com/s?k=",
        "m" to "https://www.google.com/maps/search/", "g" to "https://www.google.com/search?q="
    )
    private val blocked = hashSetOf(
        // BLOCKLIST START (generated from tools/blocklist.txt by tools/blocklist.py)
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "google-analytics.com",
        "googletagmanager.com", "googletagservices.com", "adservice.google.com", "amazon-adsystem.com",
        "adnxs.com", "adsrvr.org", "criteo.com", "criteo.net",
        "taboola.com", "outbrain.com", "rubiconproject.com", "pubmatic.com",
        "openx.net", "casalemedia.com", "indexww.com", "bidswitch.net",
        "33across.com", "media.net", "adform.net", "advertising.com",
        "zedo.com", "popads.net", "propellerads.com", "mgid.com",
        "revcontent.com", "teads.tv", "yieldmo.com", "sharethrough.com",
        "smartadserver.com", "adroll.com", "contextweb.com", "gumgum.com",
        "lijit.com", "sovrn.com", "triplelift.com", "3lift.com",
        "sonobi.com", "spotxchange.com", "spotx.tv", "springserve.com",
        "tremorhub.com", "yieldlab.net", "adition.com", "smaato.net",
        "inmobi.com", "adcolony.com", "applovin.com", "vungle.com",
        "chartboost.com", "adzerk.net", "zemanta.com", "nativo.com",
        "onetag-sys.com", "emxdgt.com", "districtm.io", "id5-sync.com",
        "adsymptotic.com", "serving-sys.com", "flashtalking.com", "innovid.com",
        "doubleverify.com", "adsafeprotected.com", "moatads.com", "ads.yahoo.com",
        "analytics.yahoo.com", "ads.tiktok.com", "analytics.tiktok.com", "ads.linkedin.com",
        "px.ads.linkedin.com", "ads-twitter.com", "analytics.twitter.com", "ct.pinterest.com",
        "tr.snapchat.com", "sc-static.net", "connect.facebook.net", "bat.bing.com",
        "scorecardresearch.com", "quantserve.com", "quantcount.com", "crwdcntrl.net",
        "demdex.net", "everesttech.net", "omtrdc.net", "mathtag.com",
        "bluekai.com", "exelator.com", "krxd.net", "tapad.com",
        "agkn.com", "rlcdn.com", "liadm.com", "bidr.io",
        "adsco.re", "hotjar.com", "clarity.ms", "mouseflow.com",
        "crazyegg.com", "luckyorange.com", "inspectlet.com", "fullstory.com",
        "heapanalytics.com", "chartbeat.com", "api.amplitude.com", "api2.amplitude.com",
        "cdn.amplitude.com", "cdn.segment.com", "api.segment.io", "api-js.mixpanel.com",
        "cdn.mxpnl.com", "logx.optimizely.com", "js-agent.newrelic.com", "nr-data.net",
        "stats.wp.com", "pixel.wp.com"
        // BLOCKLIST END

    )
    private val defaultFavs = listOf(
        "Wikipedia" to "https://en.m.wikipedia.org", "YouTube" to "https://m.youtube.com",
        "GitHub" to "https://github.com", "Ninebolt" to "https://ninebolt-studios.github.io/Ninebolt-Studios-Website/"
    )
    private val DESKTOP_UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    private var mobileUA: String? = null

    // ---------------- Stored settings ----------------
    private var wp: String
        get() = prefs.getString("wp", "aurora") ?: "aurora"
        set(v) { prefs.edit().putString("wp", v).apply(); changed() }
    private var engineKey: String
        get() {
            val v = prefs.getString("engine", "ddg") ?: "ddg"
            return engines.keys.firstOrNull { it == v || engines[it]!!.first == v } ?: "ddg"
        }
        set(v) { prefs.edit().putString("engine", v).apply(); changed() }
    private var favs: MutableList<Pair<String, String>>
        get() {
            val raw = prefs.getString("favs", null) ?: return defaultFavs.toMutableList()
            val a = runCatching { JSONArray(raw) }.getOrNull() ?: return defaultFavs.toMutableList()
            return (0 until a.length()).mapNotNull { i -> a.optJSONArray(i)?.let { it.optString(0) to it.optString(1) } }.toMutableList()
        }
        set(v) {
            prefs.edit().putString("favs", JSONArray().apply { v.forEach { put(JSONArray().put(it.first).put(it.second)) } }.toString()).apply()
            changed()
        }

    // ---------------- Start ----------------
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        CookieManager.getInstance().setAcceptCookie(true)
        setContentView(buildLayout())
        applyLook()

        val saved = runCatching { JSONArray(prefs.getString("tabInfo", "[]")) }.getOrNull()
        if (saved != null) for (i in 0 until saved.length()) saved.optJSONObject(i)?.let { o ->
            val u = o.optString("url")
            if (u.startsWith("http")) tabs.add(Tab(u, o.optString("title")))
        }
        val launchUrl = intent?.data?.toString()
        when {
            launchUrl != null -> newTab(launchUrl)
            tabs.isEmpty() -> newTab("")
            else -> select(tabs.lastIndex)
        }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                val v = currentView()
                when {
                    setup.visibility == View.VISIBLE && setupStep != "0" -> { setupStep = "0"; setupPage() }
                    address.hasFocus() -> address.clearFocus()
                    v != null && v.canGoBack() -> v.goBack()
                    else -> { isEnabled = false; onBackPressedDispatcher.onBackPressed(); isEnabled = true }
                }
            }
        })

        // Earlier Atlas versions kept favorites and the save in the old web home page: bring them over once.
        if (!prefs.getBoolean("migrated", false)) migrate { startUp() } else startUp()
        main.postDelayed(trimTick, 60_000)
    }

    private fun startUp() {
        val fresh = !prefs.getBoolean("setupDone", false) && !prefs.contains("favs") && tabs.none { it.url.isNotEmpty() }
        if (fresh) openSetup() else { prefs.edit().putBoolean("setupDone", true).apply(); pull() }
        renderHome()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.data?.toString()?.let { newTab(it) }
    }

    private var lastPull = 0L
    override fun onResume() {
        super.onResume()
        currentView()?.onResume()
        tabs.firstNotNullOfOrNull { it.view }?.resumeTimers()
        if (SystemClock.elapsedRealtime() - lastPull > 30_000) pull()
    }

    override fun onPause() {
        super.onPause()
        saveSession()
        CookieManager.getInstance().flush()
        // Nothing runs in pages while Atlas is in the background: saves battery and CPU.
        currentView()?.onPause()
        tabs.firstNotNullOfOrNull { it.view }?.pauseTimers()
    }

    override fun onDestroy() {
        super.onDestroy()
        work.shutdown()
    }

    /** When Android runs low on memory, background tabs let go of their pages (they reload when opened). */
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW) tabs.forEachIndexed { i, t -> if (i != current) release(t) }
    }

    private val trimTick = object : Runnable {
        override fun run() {
            val now = SystemClock.elapsedRealtime()
            tabs.forEachIndexed { i, t -> if (i != current && t.view != null && now - t.hiddenAt > 20 * 60_000) release(t) }
            main.postDelayed(this, 60_000)
        }
    }

    private fun release(t: Tab) {
        val v = t.view ?: return
        t.url = v.url?.takeIf { it.startsWith("http") } ?: t.url
        container.removeView(v)
        v.destroy()
        t.view = null
    }

    // ---------------- Layout (built in code: no XML) ----------------
    private fun buildLayout(): View {
        shell = FrameLayout(this)
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        progress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            progressTintList = android.content.res.ColorStateList.valueOf(Look.accent)
            layoutParams = LinearLayout.LayoutParams(-1, dp(2))
            visibility = View.INVISIBLE
        }
        container = FrameLayout(this).apply { layoutParams = LinearLayout.LayoutParams(-1, 0, 1f) }
        address = EditText(this).apply {
            hint = "Search or type a URL"
            textSize = 16f
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = EditorInfo.IME_ACTION_GO
            setSelectAllOnFocus(true)
            setPadding(dp(18), 0, dp(18), 0)
            layoutParams = LinearLayout.LayoutParams(0, dp(44), 1f).apply { marginStart = dp(6); marginEnd = dp(6) }
            setOnEditorActionListener { _, actionId, event ->
                if (actionId == EditorInfo.IME_ACTION_GO || event?.keyCode == KeyEvent.KEYCODE_ENTER) { go(text.toString()); true } else false
            }
            setOnFocusChangeListener { _, has -> if (has) setText(curTab()?.url ?: "") else showUrl() }
        }
        tabCount = TextView(this).apply {
            textSize = 14f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(dp(28), dp(28)).apply { marginStart = dp(8); marginEnd = dp(8) }
            setOnClickListener { showTabs() }
        }
        backBtn = iconButton("‹") { currentView()?.let { if (it.canGoBack()) it.goBack() else showHomeIn(current) } }
        menuBtn = iconButton("⋯") { showMenu() }
        bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(6), dp(6), dp(8))
            addView(backBtn); addView(address); addView(tabCount); addView(menuBtn)
        }
        tabRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; setPadding(dp(8), dp(6), dp(8), 0) }
        tabStrip = HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false; addView(tabRow) }
        col.addView(progress); col.addView(container); col.addView(tabStrip); col.addView(bar)
        shell.addView(col, FrameLayout.LayoutParams(-1, -1))

        buildHome()
        setup = FrameLayout(this).apply { visibility = View.GONE; isClickable = true }
        setupCard = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(24), dp(26), dp(24), dp(24)) }
        val sc = ScrollView(this).apply { isFillViewport = true }
        val holder = FrameLayout(this)
        holder.addView(setupCard, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER_VERTICAL).apply { setMargins(dp(16), dp(24), dp(16), dp(24)) })
        sc.addView(holder, FrameLayout.LayoutParams(-1, -1))
        setup.addView(sc, FrameLayout.LayoutParams(-1, -1))
        shell.addView(setup, FrameLayout.LayoutParams(-1, -1))

        // Draw edge to edge: the wallpaper goes behind the status bar; content stays clear of bars and keyboard.
        ViewCompat.setOnApplyWindowInsetsListener(shell) { _, insets ->
            val sys = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            col.setPadding(sys.left, sys.top, sys.right, maxOf(sys.bottom, ime.bottom))
            setup.setPadding(sys.left, sys.top, sys.right, maxOf(sys.bottom, ime.bottom))
            insets
        }
        shell.addOnLayoutChangeListener { _, l, t, r, b, ol, ot, or, ob -> if (r - l != or - ol || b - t != ob - ot) paintWallpaper() }
        return shell
    }

    private fun iconButton(label: String, onClick: () -> Unit) = TextView(this).apply {
        text = label
        textSize = 22f
        gravity = Gravity.CENTER
        layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
        setOnClickListener { onClick() }
    }

    private fun paintWallpaper() {
        val w = shell.width.takeIf { it > 0 } ?: resources.displayMetrics.widthPixels
        val h = shell.height.takeIf { it > 0 } ?: resources.displayMetrics.heightPixels
        shell.background = Look.drawable(this, wp, w, h)
    }

    /** Recolors everything for the current wallpaper. */
    private fun applyLook() {
        val w = wp
        paintWallpaper()
        WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = !Look.isDark(w)
            isAppearanceLightNavigationBars = !Look.isDark(w)
        }
        address.background = Look.glass(this, w, 22, strong = true)
        address.setTextColor(Look.fg(w))
        address.setHintTextColor(Look.dim(w))
        backBtn.setTextColor(Look.fg(w))
        menuBtn.setTextColor(Look.fg(w))
        tabCount.setTextColor(Look.fg(w))
        tabCount.background = GradientDrawable().apply { setStroke(dp(2), Look.fg(w)); cornerRadius = dp(7).toFloat() }
        setupCard.background = Look.glass(this, w, 28, strong = true)
        setup.setBackgroundColor(if (Look.isDark(w)) Color.argb(90, 0, 0, 0) else Color.argb(70, 255, 255, 255))
        refreshTabBar()
        renderHome()
        if (setup.visibility == View.VISIBLE) setupPage()
    }

    // ---------------- Tabs ----------------
    private fun curTab() = tabs.getOrNull(current)
    private fun currentView(): WebView? = curTab()?.view

    @SuppressLint("SetJavaScriptEnabled")
    private fun makeWebView(tab: Tab): WebView {
        val view = WebView(this)
        view.setBackgroundColor(Color.WHITE)
        with(view.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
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
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(v: WebView, request: WebResourceRequest): Boolean {
                val uri = request.url
                val scheme = uri.scheme?.lowercase() ?: return false
                if (scheme == "http" || scheme == "https" || scheme == "about" || scheme == "data" || scheme == "javascript") return false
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
                if (request.isForMainFrame || !blockAds) return null
                var host = request.url.host ?: return null
                // Walk up the domain (ads.example.com → example.com) checking the block list: a few hash lookups.
                // A network's own website is left alone (only other sites can't load it).
                while (true) {
                    if (host in blocked) {
                        val page = tab.host
                        return if (page == host || page.endsWith(".$host")) null
                        else WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
                    }
                    val dot = host.indexOf('.')
                    if (dot < 0 || host.indexOf('.', dot + 1) < 0) return null
                    host = host.substring(dot + 1)
                }
            }

            override fun onPageStarted(v: WebView, url: String, favicon: Bitmap?) {
                if (url.startsWith("http")) { tab.url = url; tab.host = Uri.parse(url).host ?: "" }
                if (v == currentView()) showUrl()
            }

            override fun doUpdateVisitedHistory(v: WebView, url: String, isReload: Boolean) {
                if (url.startsWith("http")) tab.url = url
                if (v == currentView()) showUrl()
            }

            override fun onPageFinished(v: WebView, url: String) {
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
                tab.title = title ?: ""
                refreshTabBar()
            }

            // Links that open a new window become a new tab.
            override fun onCreateWindow(v: WebView, isDialog: Boolean, isUserGesture: Boolean, resultMsg: Message): Boolean {
                val t = Tab("about:blank")
                tabs.add(current + 1, t)
                t.view = makeWebView(t)
                select(current + 1)
                (resultMsg.obj as WebView.WebViewTransport).webView = t.view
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

    private val blockAds get() = prefs.getBoolean("blockAds", true)

    private fun newTab(url: String, select: Boolean = true): Tab {
        val tab = Tab(url)
        tabs.add(if (current in tabs.indices) current + 1 else tabs.size, tab)
        if (select) select(tabs.indexOf(tab)) else updateCount()
        saveSession()
        return tab
    }

    /** Shows a tab: its page (made now if needed) or, for a new tab, the home page. */
    private fun select(index: Int) {
        val old = curTab()
        if (old != null && tabs.indexOf(old) != index) {
            old.hiddenAt = SystemClock.elapsedRealtime()
            old.view?.onPause()
        }
        current = index
        container.removeAllViews()
        val t = curTab()
        if (t == null || t.url.isEmpty()) {
            container.addView(home, FrameLayout.LayoutParams(-1, -1))
            tickClock()
        } else {
            val v = t.view ?: makeWebView(t).also { t.view = it; it.loadUrl(t.url) }
            container.addView(v, FrameLayout.LayoutParams(-1, -1))
            v.onResume()
        }
        updateCount()
        showUrl()
    }

    private fun showHomeIn(index: Int) {
        val t = tabs.getOrNull(index) ?: return
        release(t)
        t.url = ""; t.title = ""
        select(index)
        saveSession()
    }

    private fun closeTab(index: Int) {
        if (index !in tabs.indices) return
        val tab = tabs.removeAt(index)
        tab.url.takeIf { it.startsWith("http") }?.let { closed.addLast(it) }
        tab.view?.let { container.removeView(it); it.destroy() }
        if (tabs.isEmpty()) { current = -1; newTab(""); return }
        current = -1
        select(index.coerceAtMost(tabs.lastIndex))
        saveSession()
    }

    private fun updateCount() { tabCount.text = tabs.size.toString(); refreshTabBar() }

    private fun tabLabel(t: Tab) = t.title.ifBlank { if (!t.url.startsWith("http")) "New Tab" else Uri.parse(t.url).host?.removePrefix("www.") ?: t.url }

    /** The row of open tabs above the address bar: tap to switch, hold to close. */
    private fun refreshTabBar() {
        if (!::tabRow.isInitialized) return
        val w = wp
        tabStrip.visibility = if (prefs.getBoolean("tabBar", true)) View.VISIBLE else View.GONE
        tabRow.removeAllViews()
        tabs.forEachIndexed { i, t ->
            tabRow.addView(TextView(this).apply {
                text = tabLabel(t)
                textSize = 13f
                maxWidth = dp(170)
                isSingleLine = true
                ellipsize = TextUtils.TruncateAt.END
                setTextColor(if (i == current) Look.fg(w) else Look.dim(w))
                background = if (i == current) Look.glass(this@MainActivity, w, 15, strong = true) else Look.glass(this@MainActivity, w, 15)
                setPadding(dp(14), dp(7), dp(14), dp(7))
                layoutParams = LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(6) }
                setOnClickListener { select(i) }
                setOnLongClickListener { closeTab(i); true }
            })
        }
        tabRow.addView(TextView(this).apply {
            text = "+"; textSize = 17f; setTextColor(Look.fg(w))
            background = Look.glass(this@MainActivity, w, 15)
            setPadding(dp(14), dp(4), dp(14), dp(4))
            setOnClickListener { newTab("") }
        })
        tabStrip.post { tabRow.getChildAt(current)?.let { tabStrip.smoothScrollTo(maxOf(0, it.left - dp(40)), 0) } }
    }

    private fun showUrl() {
        if (address.hasFocus()) return
        val url = curTab()?.url ?: ""
        address.setText(if (url.startsWith("http")) url else "")
    }

    private fun saveSession() {
        val info = JSONArray()
        tabs.forEach { t -> if (t.url.startsWith("http")) info.put(JSONObject().put("url", t.url).put("title", t.title)) }
        val s = info.toString()
        if (s != prefs.getString("tabInfo", null)) {
            prefs.edit().putString("tabInfo", s).apply()
            changed()
        }
    }

    // ---------------- Address bar ----------------
    private fun resolve(text: String): String? {
        val t = text.trim()
        if (t.isEmpty()) return null
        Regex("^(\\S+)\\s+(.+)$").find(t)?.let { m ->
            shortcuts[m.groupValues[1].lowercase()]?.let { return it + URLEncoder.encode(m.groupValues[2], "UTF-8") }
        }
        if (Regex("^[a-zA-Z][a-zA-Z0-9+.-]*://").containsMatchIn(t)) return t
        if (!t.contains(' ') && Regex("^[^\\s/]+\\.[a-zA-Z]{2,}(:\\d+)?([/?#].*)?$").matches(t)) return "https://$t"
        return engines.getValue(engineKey).second + URLEncoder.encode(t, "UTF-8")
    }

    private fun go(text: String) {
        val url = resolve(text) ?: return
        hideKeyboard()
        val t = curTab() ?: return run { newTab(url) }
        t.url = url
        val v = t.view
        if (v != null) { v.loadUrl(url); showUrl() } else select(current)
        saveSession()
    }

    private fun hideKeyboard() {
        address.clearFocus()
        currentFocus?.clearFocus()
        (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).hideSoftInputFromWindow(shell.windowToken, 0)
    }

    // ---------------- Home page (native) ----------------
    private var editing = false
    private var svMode = ""
    private lateinit var favGrid: GridLayout
    private lateinit var addBox: LinearLayout

    private fun buildHome() {
        homeCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(28), dp(20), dp(32)) }
        home = ScrollView(this).apply { isFillViewport = true; addView(homeCol) }
        clockTime = TextView(this).apply { textSize = 64f; typeface = Typeface.create("sans-serif-light", Typeface.NORMAL); gravity = Gravity.CENTER }
        clockDate = TextView(this).apply { textSize = 15f; gravity = Gravity.CENTER; setPadding(0, 0, 0, dp(22)) }
        favGrid = GridLayout(this).apply { columnCount = 4 }
        addBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; visibility = View.GONE }
    }

    private fun tickClock() {
        val n = Date()
        clockTime.text = DateFormat.getTimeInstance(DateFormat.SHORT).format(n).replace(Regex("\\s?[AaPp]\\.?[Mm]\\.?$"), "")
        clockDate.text = android.text.format.DateFormat.format("EEEE, MMMM d", n)
    }

    private val clockTick = object : Runnable {
        override fun run() {
            if (home.parent != null && !isFinishing) tickClock()
            main.postDelayed(this, 15_000)
        }
    }

    private fun text(s: String, size: Float = 15f, dim: Boolean = false, bold: Boolean = false) = TextView(this).apply {
        text = s; textSize = size
        setTextColor(if (dim) Look.dim(wp) else Look.fg(wp))
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

    private fun header(title: String, action: String? = null, onAction: (() -> Unit)? = null) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(4), dp(22), dp(4), dp(10))
        addView(text(title, 13f, dim = true, bold = true).apply { isAllCaps = true; letterSpacing = .06f }, LinearLayout.LayoutParams(0, -2, 1f))
        if (action != null) addView(text(action, 14f, bold = true).apply { setTextColor(Look.accent); setOnClickListener { onAction?.invoke() }; setPadding(dp(8), dp(4), dp(8), dp(4)) })
    }

    private fun field(hint: String, password: Boolean = false, url: Boolean = false) = EditText(this).apply {
        this.hint = hint
        isSingleLine = true
        textSize = 15f
        setTextColor(Look.fg(wp)); setHintTextColor(Look.dim(wp))
        background = Look.glass(this@MainActivity, wp, 14, strong = true)
        setPadding(dp(16), 0, dp(16), 0)
        inputType = when {
            password -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            url -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            else -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        }
        layoutParams = LinearLayout.LayoutParams(-1, dp(48)).apply { bottomMargin = dp(8) }
    }

    private fun button(label: String, primary: Boolean = false, onClick: () -> Unit) = TextView(this).apply {
        text = label
        textSize = 15f
        typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        val dark = Look.isDark(wp)
        if (primary) {
            setTextColor(if (dark) Color.parseColor("#1D1F23") else Color.WHITE)
            background = Look.solid(this@MainActivity, if (dark) Color.parseColor("#F2F4F6") else Color.parseColor("#1D1F23"), 14)
        } else {
            setTextColor(Look.fg(wp))
            background = Look.glass(this@MainActivity, wp, 14, strong = true)
        }
        setPadding(dp(16), 0, dp(16), 0)
        layoutParams = LinearLayout.LayoutParams(-1, dp(50)).apply { topMargin = dp(8) }
        setOnClickListener { onClick() }
    }

    private fun row(label: String, sub: String? = null, onClick: () -> Unit) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = Look.glass(this@MainActivity, wp, 14)
        setPadding(dp(16), dp(12), dp(16), dp(12))
        layoutParams = LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) }
        addView(text(label, 15f))
        if (sub != null) addView(text(sub, 12.5f, dim = true))
        setOnClickListener { onClick() }
    }

    private fun renderHome() {
        if (!::homeCol.isInitialized) return
        val w = wp
        homeCol.removeAllViews()
        clockTime.setTextColor(Look.fg(w)); clockDate.setTextColor(Look.dim(w))
        (clockTime.parent as? ViewGroup)?.removeView(clockTime); (clockDate.parent as? ViewGroup)?.removeView(clockDate)
        homeCol.addView(clockTime); homeCol.addView(clockDate)
        tickClock()
        main.removeCallbacks(clockTick); main.postDelayed(clockTick, 15_000)

        val search = field("Search or type a site", url = true).apply {
            layoutParams = LinearLayout.LayoutParams(-1, dp(54))
            background = Look.glass(this@MainActivity, w, 18, strong = true)
            imeOptions = EditorInfo.IME_ACTION_GO
            setOnEditorActionListener { v, _, _ -> val s = (v as EditText).text.toString(); v.setText(""); go(s); true }
        }
        homeCol.addView(search)

        homeCol.addView(header("Favorites", if (editing) "Done" else "Edit") { editing = !editing; renderHome() })
        (favGrid.parent as? ViewGroup)?.removeView(favGrid)
        favGrid.removeAllViews()
        val cell = (resources.displayMetrics.widthPixels - dp(40)) / 4
        val list = favs
        list.forEachIndexed { i, f -> favGrid.addView(tile(f.first, f.second, if (editing) "Remove" else f.first, cell) {
            if (editing) { favs = list.also { it.removeAt(i) }; if (list.isEmpty()) editing = false; renderHome() } else go(f.second)
        }) }
        favGrid.addView(tile("+", null, "Add", cell) { addBox.visibility = if (addBox.visibility == View.VISIBLE) View.GONE else View.VISIBLE })
        homeCol.addView(favGrid)

        (addBox.parent as? ViewGroup)?.removeView(addBox)
        addBox.removeAllViews()
        val an = field("Name")
        val au = field("example.com", url = true)
        addBox.addView(an); addBox.addView(au)
        addBox.addView(button("Add", primary = true) {
            var u = au.text.toString().trim()
            if (u.isEmpty()) return@button
            if (!u.startsWith("http")) u = "https://$u"
            val name = an.text.toString().trim().ifEmpty { Uri.parse(u).host?.removePrefix("www.") ?: u }
            favs = favs.also { it.add(name to u) }
            addBox.visibility = View.GONE
            hideKeyboard(); renderHome()
        })
        homeCol.addView(addBox)

        homeCol.addView(header("Wallpaper"))
        val swRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        val size = dp(52)
        (Look.wallpapers + "photo").forEach { k ->
            val v: View = if (k == "photo") text("Photo", 12f, bold = true).apply { gravity = Gravity.CENTER; background = Look.glass(this@MainActivity, w, 14, strong = true) }
            else ImageView(this).apply {
                setImageBitmap(Look.swatch(k, size)); scaleType = ImageView.ScaleType.CENTER_CROP
                clipToOutline = true
                background = Look.solid(this@MainActivity, Color.TRANSPARENT, 14)
            }
            val frame = FrameLayout(this).apply {
                setPadding(dp(3), dp(3), dp(3), dp(3))
                if (k == w) background = GradientDrawable().apply { setStroke(dp(2), Look.fg(w)); cornerRadius = dp(17).toFloat() }
                addView(v, FrameLayout.LayoutParams(size, size))
                setOnClickListener { if (k == "photo") pickPhoto.launch("image/*") else { wp = k; applyLook() } }
                contentDescription = k
            }
            swRow.addView(frame, LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(4) })
        }
        homeCol.addView(HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false; addView(swRow) })

        homeCol.addView(header("Auto-save"))
        renderSaves()

        homeCol.addView(header("Settings"))
        homeCol.addView(row("Search engine", engines.getValue(engineKey).first) { pickEngine() })
        homeCol.addView(row("More settings", "Ads, tab bar, desktop sites, clear data") { showSettings() })
        homeCol.addView(text("Tip: type yt, w, gh, r or g, a space, then your search to go straight to YouTube, Wikipedia, GitHub, Reddit or Google.", 13f, dim = true).apply { setPadding(dp(4), dp(16), dp(4), 0) })
    }

    private fun renderSaves() {
        val code = prefs.getString("saveCode", "") ?: ""
        if (code.isNotEmpty()) {
            val at = prefs.getLong("syncAt", 0)
            homeCol.addView(row("Saved as " + (prefs.getString("saveName", "") ?: "").ifEmpty { "your save" },
                if (at > 0) "Saved " + DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(at)) else "Not saved yet") {})
            homeCol.addView(row("Save now") { pull(force = true) })
            homeCol.addView(row("Turn off on this phone") {
                AlertDialog.Builder(this).setMessage("Turn off auto-save on this phone? Your stuff stays here and in your save.")
                    .setPositiveButton("Turn off") { _, _ -> prefs.edit().putString("saveCode", "").putString("saveName", "").apply(); renderHome() }
                    .setNegativeButton("Cancel", null).show()
            })
        } else if (svMode.isNotEmpty()) {
            val n = field("Save name")
            val p = field("Password", password = true)
            val err = text("", 13f).apply { setTextColor(Color.parseColor("#D92D20")) }
            homeCol.addView(n); homeCol.addView(p); homeCol.addView(err)
            lateinit var b: TextView
            b = button(if (svMode == "make") "Make save" else "Continue", primary = true) {
                b.isEnabled = false; b.text = "One moment…"
                val mode = svMode
                val done = { e: String? ->
                    if (e == null) { svMode = ""; hideKeyboard(); renderHome() }
                    else { b.isEnabled = true; b.text = if (mode == "make") "Make save" else "Continue"; err.text = e }
                }
                if (mode == "make") makeSave(n.text.toString(), p.text.toString(), done) else loadSave(n.text.toString(), p.text.toString(), done)
            }
            homeCol.addView(b)
            homeCol.addView(button("Cancel") { svMode = ""; renderHome() })
        } else {
            homeCol.addView(row("Make a save", "Pick a save name and a password") { svMode = "make"; renderHome() })
            homeCol.addView(row("Continue from a save", "Use the name and password from your other device") { svMode = "have"; renderHome() })
            homeCol.addView(text("Atlas saves your tabs, favorites and settings by itself, encrypted. Type the same name and password on your iPhone, iPad, Mac or PC to continue there.", 13f, dim = true).apply { setPadding(dp(4), dp(4), dp(4), 0) })
        }
    }

    private fun tile(name: String, url: String?, label: String, cell: Int, onClick: () -> Unit) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        setPadding(0, dp(6), 0, dp(10))
        val face = FrameLayout(this@MainActivity).apply { background = Look.glass(this@MainActivity, wp, 16, strong = true) }
        val letter = text(if (url == null) "+" else name.take(1).uppercase().ifEmpty { "•" }, 20f, bold = true).apply { gravity = Gravity.CENTER }
        face.addView(letter, FrameLayout.LayoutParams(-1, -1))
        if (url != null) {
            val img = ImageView(this@MainActivity)
            face.addView(img, FrameLayout.LayoutParams(dp(28), dp(28), Gravity.CENTER))
            loadIcon(Uri.parse(url).host ?: "", img, letter)
        }
        addView(face, LinearLayout.LayoutParams(dp(56), dp(56)))
        addView(text(label, 12f).apply { gravity = Gravity.CENTER; isSingleLine = true; ellipsize = TextUtils.TruncateAt.END; setPadding(dp(2), dp(6), dp(2), 0) }, LinearLayout.LayoutParams(cell, -2))
        layoutParams = GridLayout.LayoutParams().apply { width = cell }
        setOnClickListener { onClick() }
    }

    private val icons = HashMap<String, Bitmap>()

    /** Site icons are fetched once, kept in the cache folder, and held in memory while Atlas runs. */
    private fun loadIcon(host: String, img: ImageView, letter: View) {
        if (host.isEmpty()) return
        icons[host]?.let { img.setImageBitmap(it); letter.visibility = View.GONE; return }
        val f = File(cacheDir, "icons/$host.png")
        work.execute {
            if (!f.exists()) runCatching {
                f.parentFile?.mkdirs()
                val c = URL("https://www.google.com/s2/favicons?sz=64&domain=" + URLEncoder.encode(host, "UTF-8")).openConnection() as HttpURLConnection
                c.connectTimeout = 8000; c.readTimeout = 8000
                if (c.responseCode == 200) c.inputStream.use { i -> FileOutputStream(f).use { i.copyTo(it) } }
                c.disconnect()
            }
            val bmp = if (f.exists()) BitmapFactory.decodeFile(f.path) else null
            if (bmp != null) main.post { icons[host] = bmp; img.setImageBitmap(bmp); letter.visibility = View.GONE }
        }
    }

    private fun savePhoto(uri: Uri) {
        work.execute {
            val ok = runCatching {
                val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, o) }
                var s = 1
                while (maxOf(o.outWidth, o.outHeight) / (s * 2) >= 1600) s *= 2
                val bmp = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = s }) } ?: return@runCatching false
                val scale = minOf(1f, 1600f / maxOf(bmp.width, bmp.height))
                val out = if (scale < 1f) Bitmap.createScaledBitmap(bmp, (bmp.width * scale).toInt(), (bmp.height * scale).toInt(), true) else bmp
                FileOutputStream(Look.photoFile(this)).use { out.compress(Bitmap.CompressFormat.JPEG, 80, it) }
                true
            }.getOrDefault(false)
            main.post { if (ok) { wp = "photo"; applyLook() } }
        }
    }

    // ---------------- First-run setup (native) ----------------
    private var setupStep = "0"
    private var setupAutoSave = true

    private fun openSetup() {
        setupStep = "0"; setupAutoSave = true
        setup.visibility = View.VISIBLE
        setupPage()
    }

    private fun finishSetup() {
        prefs.edit().putBoolean("setupDone", true).apply()
        setup.visibility = View.GONE
        hideKeyboard()
        renderHome()
    }

    private fun setupPage() {
        val c = setupCard
        c.removeAllViews()
        fun h1(s: String) = c.addView(text(s, 28f, bold = true).apply { setPadding(0, dp(8), 0, dp(6)) })
        fun p(s: String) = c.addView(text(s, 15f, dim = true).apply { setPadding(0, 0, 0, dp(16)) })
        fun dots(n: Int) = c.addView(LinearLayout(this).apply {
            setPadding(0, 0, 0, dp(10))
            for (i in 1..3) addView(View(this@MainActivity).apply {
                background = Look.solid(this@MainActivity, if (i == n) Look.fg(wp) else Color.argb(40, 128, 128, 128), 4)
            }, LinearLayout.LayoutParams(dp(if (i == n) 20 else 7), dp(7)).apply { marginEnd = dp(5) })
        })
        fun footer(back: String, next: TextView) = c.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(10), 0, 0)
            addView(button("Back") { setupStep = back; setupPage() }, LinearLayout.LayoutParams(0, dp(50), 1f).apply { marginEnd = dp(10) })
            addView(next, LinearLayout.LayoutParams(0, dp(50), 1f))
        })
        fun err() = text("", 13f).apply { setTextColor(Color.parseColor("#D92D20")); setPadding(0, dp(4), 0, 0) }.also { c.addView(it) }

        when (setupStep) {
            "0" -> {
                c.addView(ImageView(this).apply { setImageResource(R.mipmap.ic_launcher) }, LinearLayout.LayoutParams(dp(64), dp(64)).apply { bottomMargin = dp(8) })
                h1("Welcome to Atlas")
                p("A small, fast browser. Want to start fresh, or pick up where you left off on another device?")
                c.addView(button("Start fresh", primary = true) { setupStep = "1"; setupPage() })
                c.addView(button("Continue from a save") { setupStep = "load"; setupPage() })
            }
            "load" -> {
                h1("Continue from a save")
                p("Type the save name and password you made on your other device.")
                val n = field("Save name"); val pw = field("Password", password = true)
                c.addView(n); c.addView(pw)
                val e = err()
                lateinit var go: TextView
                go = button("Continue", primary = true) {
                    go.isEnabled = false; go.text = "One moment…"
                    loadSave(n.text.toString(), pw.text.toString()) { m -> if (m == null) finishSetup() else { go.isEnabled = true; go.text = "Continue"; e.text = m } }
                }
                footer("0", go)
            }
            "1" -> {
                dots(1); h1("Search with"); p("What you type in the address bar searches here.")
                engines.forEach { (k, v) ->
                    c.addView(LinearLayout(this).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER_VERTICAL
                        background = if (k == engineKey) Look.glass(this@MainActivity, wp, 14, strong = true) else null
                        setPadding(dp(16), 0, dp(16), 0)
                        addView(text(v.first, 16f), LinearLayout.LayoutParams(0, -2, 1f))
                        if (k == engineKey) addView(text("✓", 16f, bold = true).apply { setTextColor(Look.accent) })
                        setOnClickListener { engineKey = k; setupPage() }
                    }, LinearLayout.LayoutParams(-1, dp(50)).apply { bottomMargin = dp(4) })
                }
                footer("0", button("Next", primary = true) { setupStep = "2"; setupPage() })
            }
            "2" -> {
                dots(2); h1("Pick a wallpaper"); p("Shows on every new tab. You can use your own photo too.")
                val grid = GridLayout(this).apply { columnCount = 4 }
                val size = dp(62)
                (Look.wallpapers + "photo").forEach { k ->
                    val v: View = if (k == "photo") text("Photo", 12f, bold = true).apply { gravity = Gravity.CENTER; background = Look.glass(this@MainActivity, wp, 14, strong = true) }
                    else ImageView(this).apply { setImageBitmap(Look.swatch(k, size)); clipToOutline = true; background = Look.solid(this@MainActivity, Color.TRANSPARENT, 14) }
                    grid.addView(FrameLayout(this).apply {
                        setPadding(dp(3), dp(3), dp(3), dp(3))
                        if (k == wp) background = GradientDrawable().apply { setStroke(dp(2), Look.fg(wp)); cornerRadius = dp(17).toFloat() }
                        addView(v, FrameLayout.LayoutParams(size, size))
                        setOnClickListener { if (k == "photo") pickPhoto.launch("image/*") else { wp = k; applyLook() } }
                    })
                }
                c.addView(grid)
                footer("1", button("Next", primary = true) { setupStep = "3"; setupPage() })
            }
            "3" -> {
                dots(3); h1("Auto-save")
                p("Saves your tabs, favorites and settings by itself, so you can continue on your iPhone, iPad, Mac or PC.")
                c.addView(LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    background = Look.glass(this@MainActivity, wp, 14, strong = true)
                    setPadding(dp(16), 0, dp(12), 0)
                    addView(text("Turn on auto-save", 15f), LinearLayout.LayoutParams(0, -2, 1f))
                    addView(Switch(this@MainActivity).apply { isChecked = setupAutoSave; setOnCheckedChangeListener { _, on -> setupAutoSave = on; setupPage() } })
                }, LinearLayout.LayoutParams(-1, dp(52)).apply { bottomMargin = dp(8) })
                var n: EditText? = null; var pw: EditText? = null
                if (setupAutoSave) {
                    n = field("Save name (like your first name)"); pw = field("Password (6+ characters)", password = true)
                    c.addView(n); c.addView(pw)
                    c.addView(text("Don't forget your password. It's the only way to open your save.", 13f, dim = true))
                }
                val e = err()
                lateinit var go: TextView
                go = button("Start browsing", primary = true) {
                    if (!setupAutoSave) { finishSetup(); return@button }
                    go.isEnabled = false; go.text = "One moment…"
                    makeSave(n!!.text.toString(), pw!!.text.toString()) { m -> if (m == null) finishSetup() else { go.isEnabled = true; go.text = "Start browsing"; e.text = m } }
                }
                footer("2", go)
            }
        }
    }

    // ---------------- Auto-save ----------------
    private val pushLater = Runnable { push() }
    private var applying = false

    /** Something in the save changed: note when, and send it a few seconds later. */
    private fun changed() {
        if (applying) return
        prefs.edit().putLong("changedAt", System.currentTimeMillis()).apply()
        if ((prefs.getString("saveCode", "") ?: "").isEmpty()) return
        main.removeCallbacks(pushLater); main.postDelayed(pushLater, 6000)
    }

    private fun remoteFile() = File(filesDir, "remote.json")
    private fun remote(): JSONObject = runCatching { JSONObject(remoteFile().readText()) }.getOrDefault(JSONObject())

    /** What this phone has now, merged over the last save so other devices' tabs and history aren't lost. */
    private fun snapshot(): JSONObject {
        val base = remote()
        val now = System.currentTimeMillis()
        val tabsOut = JSONArray()
        val mine = tabs.filter { it.url.startsWith("http") }
        mine.forEachIndexed { i, t -> tabsOut.put(JSONObject().put("id", "a" + now.toString(36) + i).put("kind", "site").put("label", tabLabel(t)).put("url", t.url).put("t", now)) }
        base.optJSONArray("tabs")?.let { old ->
            for (i in 0 until old.length()) { if (tabsOut.length() >= 40) break; val o = old.optJSONObject(i) ?: continue; if (mine.none { it.url == o.optString("url") }) tabsOut.put(o) }
        }
        val d = JSONObject(base.toString())
        d.put("app", "atlas").put("v", 1).put("at", now)
        d.put("favs", JSONArray().apply { favs.forEach { put(JSONObject().put("name", it.first).put("url", it.second)) } })
        d.put("tabs", tabsOut).put("engine", engineKey).put("wp", wp)
        val f = Look.photoFile(this)
        if (wp == "photo" && f.exists() && f.length() < 650_000) d.put("wpimg", "data:image/jpeg;base64," + android.util.Base64.encodeToString(f.readBytes(), android.util.Base64.NO_WRAP))
        else if (wp != "photo") d.put("wpimg", "")
        return d
    }

    private fun applyRemote(d: JSONObject, updated: Long, openTabs: Boolean = false) {
        if (d.optString("app") != "atlas") return
        applying = true
        try {
            remoteFile().writeText(d.toString())
            d.optJSONArray("favs")?.let { a ->
                favs = (0 until a.length()).mapNotNull { i -> a.optJSONObject(i) }.filter { it.optString("url").startsWith("http") }
                    .map { it.optString("name").ifEmpty { Uri.parse(it.optString("url")).host ?: "" } to it.optString("url") }.toMutableList()
            }
            d.optString("engine").takeIf { it in engines }?.let { engineKey = it }
            val w = d.optString("wp")
            val img = d.optString("wpimg")
            if (w == "photo" && img.startsWith("data:image")) {
                runCatching { Look.photoFile(this).writeBytes(android.util.Base64.decode(img.substringAfter(','), android.util.Base64.DEFAULT)); wp = "photo" }
            } else if (w in Look.wallpapers) wp = w
            if (openTabs) d.optJSONArray("tabs")?.let { a ->
                for (i in 0 until minOf(a.length(), 20)) {
                    val u = a.optJSONObject(i)?.optString("url") ?: continue
                    if (u.startsWith("http") && tabs.none { it.url == u }) tabs.add(Tab(u, a.optJSONObject(i)?.optString("label") ?: ""))
                }
                updateCount()
            }
            prefs.edit().putLong("changedAt", updated).putLong("syncAt", updated).putBoolean("setupDone", true).apply()
        } finally { applying = false }
        applyLook()
    }

    private fun pull(force: Boolean = false) {
        val code = prefs.getString("saveCode", "") ?: ""
        if (code.isEmpty()) return
        lastPull = SystemClock.elapsedRealtime()
        if (force) prefs.edit().putLong("changedAt", maxOf(prefs.getLong("changedAt", 0), prefs.getLong("syncAt", 0))).apply()
        work.execute {
            val k = Vault.keyFor(code)
            val r = Vault.get(k.id)
            main.post {
                when {
                    r.status == 404 -> push()
                    r.status != 200 || r.body == null -> renderHome()
                    else -> {
                        val updated = r.body.optLong("updated"); val local = prefs.getLong("changedAt", 0)
                        when {
                            updated > local && updated != prefs.getLong("syncAt", 0) -> work.execute {
                                val d = runCatching { Vault.unseal(r.body.optString("data"), k) }.getOrNull()
                                main.post { if (d != null) applyRemote(d, updated) }
                            }
                            local > updated -> push()
                            else -> { prefs.edit().putLong("syncAt", updated).apply(); renderHome() }
                        }
                    }
                }
            }
        }
    }

    private fun push() {
        val code = prefs.getString("saveCode", "") ?: ""
        if (code.isEmpty()) return
        val updated = prefs.getLong("changedAt", 0).takeIf { it > 0 } ?: System.currentTimeMillis()
        val snap = snapshot()
        work.execute {
            val k = Vault.keyFor(code)
            val r = Vault.put(k.id, Vault.seal(snap, k), updated)
            val theirs = if (r.status == 409 && r.body != null) runCatching { Vault.unseal(r.body.optString("data"), k) }.getOrNull() else null
            main.post {
                if (theirs != null) applyRemote(theirs, r.body!!.optLong("updated"))
                else if (r.status == 200) { prefs.edit().putLong("syncAt", updated).apply(); remoteFile().writeText(snap.toString()); if (home.parent != null) renderHome() }
            }
        }
    }

    private fun loadSave(name: String, pass: String, done: (String?) -> Unit) {
        val n = name.trim()
        if (n.isEmpty() || pass.isEmpty()) return done("Type your save name and password.")
        work.execute {
            val k = Vault.keyFor(Vault.secret(n, pass))
            val r = Vault.get(k.id)
            val d = if (r.status == 200 && r.body != null) runCatching { Vault.unseal(r.body.optString("data"), k) }.getOrNull() else null
            main.post {
                when {
                    r.status == 0 -> done("Couldn't reach your save. Check your internet.")
                    r.status == 404 -> done("No save with that name and password. Check them and try again.")
                    r.status != 200 -> done("Couldn't reach your save. Try again in a moment.")
                    d == null -> done("That didn't unlock the save. Check your password.")
                    else -> {
                        prefs.edit().putString("saveCode", k.code).putString("saveName", n).apply()
                        applyRemote(d, r.body!!.optLong("updated"), openTabs = true)
                        done(null)
                    }
                }
            }
        }
    }

    private fun makeSave(name: String, pass: String, done: (String?) -> Unit) {
        val n = name.trim()
        if (n.length < 3) return done("Use at least 3 letters for the save name.")
        if (pass.length < 6) return done("Use at least 6 characters for the password.")
        work.execute {
            val k = Vault.keyFor(Vault.secret(n, pass))
            val r = Vault.get(k.id)
            main.post {
                when {
                    r.status == 0 -> done("Couldn't reach saves. Check your internet.")
                    r.status == 200 -> AlertDialog.Builder(this).setMessage("You already have a save called \"$n\". Load it on this phone?")
                        .setPositiveButton("Load it") { _, _ -> loadSave(n, pass, done) }
                        .setNegativeButton("Cancel") { _, _ -> done("Pick a different save name or password.") }
                        .setOnCancelListener { done("Pick a different save name or password.") }.show()
                    else -> {
                        prefs.edit().putString("saveCode", k.code).putString("saveName", n).putLong("changedAt", System.currentTimeMillis()).apply()
                        push()
                        done(null)
                    }
                }
            }
        }
    }

    // ---------------- Moving over from the old web home page ----------------
    private inner class Migrate(val done: () -> Unit) {
        @Volatile private var finished = false
        @JavascriptInterface fun send(json: String) { main.post { finish(json) } }
        fun finish(json: String?) {
            if (finished) return
            finished = true
            runCatching {
                val o = JSONObject(json ?: "{}")
                val e = prefs.edit()
                fun js(k: String) = o.optString(k).takeIf { it.isNotEmpty() }?.let { runCatching { JSONArray("[$it]").get(0) }.getOrNull() }
                o.optString("favs").takeIf { it.startsWith("[") }?.let { e.putString("favs", it) }
                o.optString("wp").takeIf { it in Look.wallpapers || it == "photo" }?.let { e.putString("wp", it) }
                o.optString("wpimg").takeIf { it.startsWith("data:image") }?.let { img ->
                    runCatching { Look.photoFile(this@MainActivity).writeBytes(android.util.Base64.decode(img.substringAfter(','), android.util.Base64.DEFAULT)) }
                }
                (js("syncCode") as? String)?.takeIf { it.isNotEmpty() }?.let { e.putString("saveCode", it) }
                o.optString("saveName").takeIf { it.isNotEmpty() }?.let { e.putString("saveName", it) }
                if (js("setupDone") == true) e.putBoolean("setupDone", true)
                (js("changedAt") as? Number)?.let { e.putLong("changedAt", it.toLong()) }
                (js("syncAt") as? Number)?.let { e.putLong("syncAt", it.toLong()) }
                o.optString("remote").takeIf { it.startsWith("{") }?.let { remoteFile().writeText(it) }
                e.apply()
            }
            prefs.edit().putBoolean("migrated", true).apply()
            applyLook()
            done()
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun migrate(done: () -> Unit) {
        val m = Migrate(done)
        val v = WebView(this)
        v.settings.javaScriptEnabled = true
        v.settings.domStorageEnabled = true
        v.addJavascriptInterface(m, "AtlasMigrate")
        v.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView, url: String) { main.postDelayed({ view.destroy() }, 500) }
        }
        v.loadUrl("file:///android_asset/migrate.html")
        main.postDelayed({ m.finish(null) }, 3000)
    }

    // ---------------- Sheets ----------------
    private fun dialog() = AlertDialog.Builder(this, if (Look.isDark(wp)) android.R.style.Theme_DeviceDefault_Dialog_Alert else android.R.style.Theme_DeviceDefault_Light_Dialog_Alert)

    private fun showTabs() {
        val titles = tabs.mapIndexed { i, t -> (if (i == current) "●  " else "     ") + tabLabel(t) }.toTypedArray()
        val d = dialog()
            .setTitle("Tabs (${tabs.size}) · hold to close")
            .setItems(titles) { _, which -> select(which) }
            .setPositiveButton("New tab") { _, _ -> newTab("") }
            .setNeutralButton("Close all") { _, _ ->
                tabs.forEach { it.view?.destroy() }
                tabs.clear(); current = -1; container.removeAllViews(); newTab("")
            }
            .create()
        d.show()
        d.listView?.setOnItemLongClickListener { _, _, position, _ -> closeTab(position); d.dismiss(); showTabs(); true }
    }

    private fun showMenu() {
        val items = arrayOf("New tab", "Reopen closed tab", "Reload", "Forward", "Share", "Add to favorites", "Home page", "Settings")
        dialog().setItems(items) { _, which ->
            val v = currentView()
            val t = curTab()
            when (which) {
                0 -> newTab("")
                1 -> closed.removeLastOrNull()?.let { newTab(it) }
                2 -> v?.reload()
                3 -> if (v?.canGoForward() == true) v.goForward()
                4 -> t?.url?.takeIf { it.startsWith("http") }?.let {
                    startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, it), "Share"))
                }
                5 -> t?.url?.takeIf { it.startsWith("http") }?.let { u -> favs = favs.also { it.add(tabLabel(t) to u) }; renderHome() }
                6 -> showHomeIn(current)
                7 -> showSettings()
            }
        }.show()
    }

    private fun showSettings() {
        val labels = arrayOf("Block ads & trackers", "Tab bar above the address bar", "Desktop sites")
        val keys = arrayOf("blockAds", "tabBar", "desktop")
        val defaults = booleanArrayOf(true, true, false)
        val checked = BooleanArray(keys.size) { prefs.getBoolean(keys[it], defaults[it]) }
        dialog().setTitle("Settings")
            .setMultiChoiceItems(labels, checked) { _, which, on ->
                prefs.edit().putBoolean(keys[which], on).apply()
                when (keys[which]) {
                    "tabBar" -> refreshTabBar()
                    "desktop" -> tabs.forEach { t -> t.view?.let { it.settings.userAgentString = if (on) DESKTOP_UA else (mobileUA ?: it.settings.userAgentString); it.reload() } }
                    "blockAds" -> currentView()?.reload()
                }
            }
            .setPositiveButton("Search engine…") { _, _ -> pickEngine() }
            .setNeutralButton("Clear data…") { _, _ -> clearData() }
            .setNegativeButton("Done", null)
            .show()
    }

    private fun clearData() {
        dialog().setMessage("Clear cookies and website data? You will be signed out of websites.")
            .setPositiveButton("Clear") { _, _ ->
                CookieManager.getInstance().removeAllCookies(null)
                tabs.forEach { it.view?.let { v -> v.clearCache(true); v.clearHistory() } }
                android.webkit.WebStorage.getInstance().deleteAllData()
                File(cacheDir, "icons").deleteRecursively()
            }
            .setNeutralButton("Run setup again") { _, _ -> openSetup() }
            .setNegativeButton("Cancel", null).show()
    }

    private fun pickEngine() {
        val keys = engines.keys.toList()
        val names = keys.map { engines.getValue(it).first }.toTypedArray()
        dialog().setTitle("Search with").setSingleChoiceItems(names, keys.indexOf(engineKey).coerceAtLeast(0)) { d, which ->
            engineKey = keys[which]; d.dismiss(); renderHome()
        }.show()
    }

    private fun tryStart(intent: Intent) {
        try { startActivity(intent) } catch (_: ActivityNotFoundException) {}
    }
}
