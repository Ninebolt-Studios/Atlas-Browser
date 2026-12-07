package com.ninebolt.atlas

import android.annotation.SuppressLint
import android.app.Dialog
import android.app.DownloadManager
import android.app.PictureInPictureParams
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.text.Editable
import android.text.TextWatcher
import android.util.Rational
import android.view.GestureDetector
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.WindowManager
import android.webkit.URLUtil
import android.widget.Toast
import androidx.swiperefreshlayout.widget.SwipeRefreshLayout
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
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

    private class Tab(var url: String, var title: String = "", var group: String = "") {
        var view: WebView? = null
        @Volatile var host = ""   // the page's site, read by the ad blocker on its own thread
        var hiddenAt = 0L
    }

    private val tabs = mutableListOf<Tab>()
    private var current = -1
    private val closed = ArrayDeque<String>()
    /** Tab groups besides the main one (""), and the one being shown. */
    private var groups = mutableListOf<String>()
    private var group = ""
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
    private lateinit var refresher: SwipeRefreshLayout
    private lateinit var sugg: LinearLayout
    private lateinit var mini: TextView
    private var fullscreen: View? = null
    private var fullscreenCallback: WebChromeClient.CustomViewCallback? = null
    private var barsHidden = false

    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private val pickFile = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        fileCallback?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(r.resultCode, r.data))
        fileCallback = null
    }
    private val pickPhoto = registerForActivityResult(ActivityResultContracts.GetContent()) { uri -> if (uri != null) savePhoto(uri) }
    private val pickBookmarks = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> if (uri != null) importBookmarks(uri) }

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
        get() = prefs.getString("wp", "wick") ?: "wick"
        set(v) { prefs.edit().putString("wp", v).apply(); changed() }
    private var accentKey: String
        get() = prefs.getString("accent", "orange")?.takeIf { it in Look.accents } ?: "orange"
        set(v) { prefs.edit().putString("accent", v).apply(); Look.setAccent(v); changed() }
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
        Look.setAccent(prefs.getString("accent", "orange"))
        setContentView(buildLayout())
        applyLook()

        groups = runCatching { JSONArray(prefs.getString("groups", "[]")).let { a -> (0 until a.length()).map { a.getString(it) } } }
            .getOrDefault(emptyList()).filter { it.isNotBlank() }.distinct().toMutableList()
        group = (prefs.getString("group", "") ?: "").takeIf { it in groups } ?: ""
        val saved = runCatching { JSONArray(prefs.getString("tabInfo", "[]")) }.getOrNull()
        if (saved != null) for (i in 0 until saved.length()) saved.optJSONObject(i)?.let { o ->
            val u = o.optString("url")
            val g = o.optString("group").takeIf { it in groups } ?: ""
            if (u.startsWith("http")) tabs.add(Tab(u, o.optString("title"), g))
        }
        val launchUrl = intent?.data?.toString()
        when {
            launchUrl != null -> newTab(launchUrl)
            visible().isEmpty() -> newTab("")
            else -> select(visible().last())
        }
        handleWidget(intent)
        work.execute {
            Filters.load(this)
            if (Filters.stale && prefs.getBoolean("blockAds", true)) Filters.update(this)
        }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                val v = currentView()
                when {
                    fullscreen != null -> exitFullscreen()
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
        handleWidget(intent)
    }

    /** Buttons on the home screen widget. */
    private fun handleWidget(i: Intent?) {
        when (i?.action) {
            AtlasWidget.SEARCH -> { if (curTab()?.url?.isEmpty() != true) newTab(""); main.postDelayed({ focusSearch() }, 250) }
            AtlasWidget.NEW_TAB -> newTab("")
        }
    }

    private fun focusSearch() {
        address.requestFocus()
        (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).showSoftInput(address, InputMethodManager.SHOW_IMPLICIT)
    }

    private var lastPull = 0L
    override fun onResume() {
        super.onResume()
        currentView()?.onResume()
        tabs.firstNotNullOfOrNull { it.view }?.resumeTimers()
        if (SystemClock.elapsedRealtime() - lastPull > 30_000) pull()
        if (current >= 0 && curTab()?.url?.isEmpty() == true) { Look.animate = true; shell.background?.invalidateSelf() }
    }

    override fun onPause() {
        super.onPause()
        Look.animate = false
        saveSession()
        CookieManager.getInstance().flush()
        if (Build.VERSION.SDK_INT >= 24 && isInPictureInPictureMode) return
        // Nothing runs in pages while Atlas is in the background (saves battery and CPU),
        // unless music or a video is playing: then it keeps playing.
        val v = currentView() ?: return
        v.evaluateJavascript("[...document.querySelectorAll('video,audio')].some(m=>!m.paused&&!m.muted)") { playing ->
            if (playing != "true" && !hasWindowFocus()) {
                v.onPause()
                v.pauseTimers()
            }
        }
    }

    /** Leaving Atlas while a video is full screen: keep watching in a small window. */
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (fullscreen != null && Build.VERSION.SDK_INT >= 26) {
            runCatching { enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build()) }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        work.shutdown()
    }

    /** When Android runs low on memory, background tabs let go of their pages (they reload when opened). */
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        @Suppress("DEPRECATION")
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
        container = FrameLayout(this)
        // Pull down at the top of a page to reload it.
        refresher = SwipeRefreshLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(-1, 0, 1f)
            setColorSchemeColors(Look.accent)
            addView(container, ViewGroup.LayoutParams(-1, -1))
            setOnChildScrollUpCallback { _, _ -> fullscreen != null || currentView()?.canScrollVertically(-1) ?: true }
            setOnRefreshListener { tap(); currentView()?.reload(); main.postDelayed({ isRefreshing = false }, 900) }
        }
        sugg = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; visibility = View.GONE; setPadding(dp(10), dp(6), dp(10), dp(2)) }
        mini = TextView(this).apply {
            textSize = 12.5f
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(0, dp(6), 0, dp(8))
            setOnClickListener { showBars(true) }
        }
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
            setOnFocusChangeListener { _, has -> if (has) setText(curTab()?.url ?: "") else { showUrl(); showSuggestions("") } }
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(e: Editable?) { if (hasFocus()) showSuggestions(e?.toString() ?: "") }
            })
        }
        // Swipe the address bar sideways to go to the next or previous tab.
        val swipe = GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
            override fun onFling(e1: MotionEvent?, e2: MotionEvent, vx: Float, vy: Float): Boolean {
                val dx = e2.x - (e1?.x ?: e2.x)
                if (address.hasFocus() || kotlin.math.abs(dx) < dp(60) || kotlin.math.abs(vx) < kotlin.math.abs(vy) * 1.5f) return false
                main.post { hideKeyboard(); switchTab(if (dx < 0) 1 else -1) }
                return true
            }
        })
        address.setOnTouchListener { _, ev -> swipe.onTouchEvent(ev); false }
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
        col.addView(progress); col.addView(refresher); col.addView(sugg); col.addView(tabStrip); col.addView(bar); col.addView(mini)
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
    /** Recolors the bits that use the accent and redraws the home page. */
    private fun recreateAccent() {
        progress.progressTintList = android.content.res.ColorStateList.valueOf(Look.accent)
        refresher.setColorSchemeColors(Look.accent)
        applyLook()
    }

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
        mini.setTextColor(Look.fg(w))
        mini.background = Look.glass(this, w, 0)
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
        // Scripts that run before each page: keep media playing in the background, and dark mode if it's on.
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            WebViewCompat.addDocumentStartJavaScript(view, Scripts.keepPlaying, setOf("*"))
            if (prefs.getBoolean("darkWebsites", false)) WebViewCompat.addDocumentStartJavaScript(view, Scripts.darkMode, setOf("*"))
        }
        view.addJavascriptInterface(BlobSaver(), "AtlasDownload")
        view.setDownloadListener { url, ua, disposition, mime, _ -> download(url, ua, disposition, mime) }
        view.setOnLongClickListener { linkMenu(view) }
        // The bars tuck away while scrolling down a page, and come back when scrolling up.
        var travel = 0
        view.setOnScrollChangeListener { _, _, y, _, oldY ->
            if (view != currentView()) return@setOnScrollChangeListener
            val dy = y - oldY
            travel = if ((dy > 0) == (travel > 0)) travel + dy else dy
            when {
                y < dp(40) -> showBars(true)
                travel > dp(24) -> showBars(false)
                travel < -dp(36) -> showBars(true)
            }
        }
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
                // EasyList + EasyPrivacy, once downloaded.
                if (Filters.shouldBlock(host, tab.host)) return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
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
                if (v == currentView()) { showUrl(); showBars(true) }
                // Older Android WebViews can't run scripts at document start: add them now instead.
                if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
                    v.evaluateJavascript(Scripts.keepPlaying, null)
                    if (prefs.getBoolean("darkWebsites", false)) v.evaluateJavascript(Scripts.darkMode, null)
                }
            }

            override fun onPageCommitVisible(v: WebView, url: String) {
                hideAds(v, url)
            }

            override fun doUpdateVisitedHistory(v: WebView, url: String, isReload: Boolean) {
                if (url.startsWith("http")) tab.url = url
                if (v == currentView()) showUrl()
            }

            override fun onPageFinished(v: WebView, url: String) {
                if (v == currentView()) { showUrl(); progress.visibility = View.INVISIBLE; refresher.isRefreshing = false }
                hideAds(v, url)
                if (url.startsWith("http")) History.add(this@MainActivity, url, v.title ?: "")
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
                val t = Tab("about:blank", "", tab.group)
                tabs.add(current + 1, t)
                t.view = makeWebView(t)
                select(current + 1)
                (resultMsg.obj as WebView.WebViewTransport).webView = t.view
                resultMsg.sendToTarget()
                return true
            }

            // Full-screen video (and picture-in-picture when you leave Atlas).
            override fun onShowCustomView(view: View, callback: CustomViewCallback) {
                if (fullscreen != null) { callback.onCustomViewHidden(); return }
                fullscreen = view
                fullscreenCallback = callback
                view.setBackgroundColor(Color.BLACK)
                shell.addView(view, FrameLayout.LayoutParams(-1, -1))
                WindowCompat.getInsetsController(window, window.decorView).apply {
                    hide(WindowInsetsCompat.Type.systemBars())
                    systemBarsBehavior = androidx.core.view.WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                }
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }

            override fun onHideCustomView() { exitFullscreen() }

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

    private fun exitFullscreen() {
        val f = fullscreen ?: return
        shell.removeView(f)
        fullscreen = null
        fullscreenCallback?.onCustomViewHidden()
        fullscreenCallback = null
        WindowCompat.getInsetsController(window, window.decorView).show(WindowInsetsCompat.Type.systemBars())
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    /** Hides ads inside the page with EasyList's element rules. */
    private fun hideAds(v: WebView, url: String) {
        if (!blockAds || !url.startsWith("http")) return
        val host = Uri.parse(url).host ?: return
        val css = Filters.cssFor(host)
        if (css.isNotEmpty()) v.evaluateJavascript(Scripts.hideCss(css), null)
    }

    /** Shows the full bars, or tucks them away to a slim site name while reading. */
    private fun showBars(show: Boolean) {
        val hide = !show && prefs.getBoolean("autoHideBars", true) && curTab()?.url?.startsWith("http") == true && !address.hasFocus()
        if (hide == barsHidden) return
        barsHidden = hide
        bar.visibility = if (hide) View.GONE else View.VISIBLE
        tabStrip.visibility = if (hide || !prefs.getBoolean("tabBar", true)) View.GONE else View.VISIBLE
        mini.text = (curTab()?.url?.let { Uri.parse(it).host?.removePrefix("www.") } ?: "")
        mini.visibility = if (hide) View.VISIBLE else View.GONE
    }

    private fun tap() {
        if (prefs.getBoolean("haptics", true)) shell.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    /** Indexes of the tabs in the group being shown. */
    private fun visible() = tabs.indices.filter { tabs[it].group == group }

    private fun newTab(url: String, select: Boolean = true): Tab {
        val tab = Tab(url, "", group)
        freshTab = tab
        tabs.add(if (current in tabs.indices) current + 1 else tabs.size, tab)
        tap()
        if (select) select(tabs.indexOf(tab)) else updateCount()
        saveSession()
        return tab
    }

    /** Swiping the address bar: the next or previous tab in this group. */
    private fun switchTab(by: Int) {
        val list = visible()
        val at = list.indexOf(current)
        val next = list.getOrNull(at + by)
        if (next == null) { shell.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); return }
        tap()
        select(next)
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
        if (t != null && t.group != group) { group = t.group; prefs.edit().putString("group", group).apply() }
        barsHidden = true; showBars(true)
        val shown: View
        if (t == null || t.url.isEmpty()) {
            shown = home
            container.addView(home, FrameLayout.LayoutParams(-1, -1))
            tickClock()
        } else {
            val v = t.view ?: makeWebView(t).also { t.view = it; it.loadUrl(t.url) }
            shown = v
            container.addView(v, FrameLayout.LayoutParams(-1, -1))
            v.onResume()
        }
        Look.animate = shown === home
        if (Look.animate) shell.background?.invalidateSelf()
        // A quick fade between tabs.
        shown.animate().cancel()
        shown.alpha = 0f
        shown.animate().alpha(1f).setDuration(120).setInterpolator(android.view.animation.DecelerateInterpolator()).withLayer().start()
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
        tap()
        current = -1
        // The neighbor in the same group, or a new tab if the group is now empty.
        val list = visible()
        val next = list.firstOrNull { it >= index } ?: list.lastOrNull()
        if (next == null) { newTab(""); return }
        select(next)
        saveSession()
    }

    private fun updateCount() { tabCount.text = visible().size.toString(); refreshTabBar() }

    private fun tabLabel(t: Tab) = t.title.ifBlank { if (!t.url.startsWith("http")) "New Tab" else Uri.parse(t.url).host?.removePrefix("www.") ?: t.url }

    /** The row of open tabs above the address bar: tap to switch, hold to close. */
    private fun refreshTabBar() {
        if (!::tabRow.isInitialized) return
        val w = wp
        tabStrip.visibility = if (prefs.getBoolean("tabBar", true) && !barsHidden) View.VISIBLE else View.GONE
        tabRow.removeAllViews()
        if (groups.isNotEmpty()) tabRow.addView(TextView(this).apply {
            text = "▤ " + group.ifEmpty { "Tabs" }
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Look.accent)
            background = Look.solid(this@MainActivity, Color.argb(38, 47, 107, 255), 15)
            setPadding(dp(12), dp(7), dp(12), dp(7))
            layoutParams = LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(6) }
            setOnClickListener { showGroups() }
        })
        for (i in visible()) {
            val t = tabs[i]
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
                setOnLongClickListener { v -> closeChip(v, i); true }
                if (t === freshTab) {
                    freshTab = null
                    alpha = 0f; scaleX = 0.85f; scaleY = 0.85f
                    animate().alpha(1f).scaleX(1f).scaleY(1f).setDuration(160).setInterpolator(android.view.animation.DecelerateInterpolator()).withLayer().start()
                }
            })
        }
        tabRow.addView(TextView(this).apply {
            text = "+"; textSize = 17f; setTextColor(Look.fg(w))
            background = Look.glass(this@MainActivity, w, 15)
            setPadding(dp(14), dp(4), dp(14), dp(4))
            setOnClickListener { newTab("") }
        })
        val pos = visible().indexOf(current) + if (groups.isNotEmpty()) 1 else 0
        tabStrip.post { tabRow.getChildAt(pos)?.let { tabStrip.smoothScrollTo(maxOf(0, it.left - dp(40)), 0) } }
    }

    private var freshTab: Tab? = null
    private var chipClosing = false

    /** Shrinks and fades a tab in the strip, then closes it. */
    private fun closeChip(v: View, i: Int) {
        if (chipClosing) return
        chipClosing = true
        tap()
        v.isEnabled = false
        v.animate().alpha(0f).scaleX(0.8f).scaleY(0.8f).setDuration(110)
            .setInterpolator(android.view.animation.AccelerateInterpolator()).withLayer()
            .withEndAction { chipClosing = false; closeTab(i) }.start()
    }

    private fun showUrl() {
        if (address.hasFocus()) return
        val url = curTab()?.url ?: ""
        address.setText(if (url.startsWith("http")) url else "")
    }

    private fun saveSession() {
        val info = JSONArray()
        tabs.forEach { t -> if (t.url.startsWith("http")) info.put(JSONObject().put("url", t.url).put("title", t.title).put("group", t.group)) }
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

        val most = History.mostVisited(this, list.mapNotNull { Uri.parse(it.second).host?.removePrefix("www.") }.toSet(), 4)
        if (most.isNotEmpty()) {
            homeCol.addView(header("Most visited"))
            homeCol.addView(GridLayout(this).apply {
                columnCount = 4
                most.forEach { h -> val host = Uri.parse(h.url).host?.removePrefix("www.") ?: h.url; addView(tile(host, h.url, host, cell) { go(h.url) }) }
            })
        }

        val unread = reading.filter { !it.optBoolean("read") }
        if (unread.isNotEmpty()) {
            homeCol.addView(header("Reading list", if (reading.size > 3) "Show all" else null) { showReading() })
            unread.take(3).forEach { o -> homeCol.addView(row(o.optString("title").ifEmpty { o.optString("url") }, Uri.parse(o.optString("url")).host) { openReading(o.optString("url")) }) }
        }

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

        homeCol.addView(header("Color"))
        val acRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; setPadding(dp(2), 0, 0, 0) }
        Look.accents.forEach { (k, hex) ->
            acRow.addView(FrameLayout(this).apply {
                setPadding(dp(3), dp(3), dp(3), dp(3))
                if (k == accentKey) background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setStroke(dp(2), Look.fg(w)) }
                addView(View(this@MainActivity).apply {
                    background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor(hex)); if (k == "white") setStroke(dp(1), Look.rim(w)) }
                }, FrameLayout.LayoutParams(dp(34), dp(34)))
                contentDescription = k
                setOnClickListener { accentKey = k; recreateAccent() }
            }, LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(6) })
        }
        homeCol.addView(acRow)

        homeCol.addView(header("Auto-save"))
        renderSaves()

        homeCol.addView(header("Settings"))
        homeCol.addView(row("Search engine", engines.getValue(engineKey).first) { pickEngine() })
        homeCol.addView(row("History", "Search by site or by day") { showHistory() })
        homeCol.addView(row("Reading list", "Pages you saved for later") { showReading() })
        homeCol.addView(row("Import bookmarks", "From Chrome, Firefox or Samsung Internet: export them as a file first") { pickBookmarks.launch(arrayOf("text/html", "application/octet-stream", "*/*")) })
        homeCol.addView(row("Downloads") { showDownloads() })
        homeCol.addView(row("More settings", "Ads, dark websites, tab bar, clear data") { showSettings() })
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
            homeCol.addView(text("Wick saves your tabs, favorites and settings by itself, encrypted. Type the same name and password on your iPhone, iPad, Mac or PC to continue there.", 13f, dim = true).apply { setPadding(dp(4), dp(4), dp(4), 0) })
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
                // DuckDuckGo's icon service, like iOS: Google's would learn every site you open.
                val c = URL("https://icons.duckduckgo.com/ip3/" + URLEncoder.encode(host, "UTF-8") + ".ico").openConnection() as HttpURLConnection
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
                h1("Welcome to Wick")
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
        mine.forEachIndexed { i, t ->
            val o = JSONObject().put("id", "a" + now.toString(36) + i).put("kind", "site").put("label", tabLabel(t)).put("url", t.url).put("t", now)
            if (t.group.isNotEmpty()) o.put("group", t.group)
            tabsOut.put(o)
        }
        base.optJSONArray("tabs")?.let { old ->
            for (i in 0 until old.length()) { if (tabsOut.length() >= 40) break; val o = old.optJSONObject(i) ?: continue; if (mine.none { it.url == o.optString("url") }) tabsOut.put(o) }
        }
        val d = JSONObject(base.toString())
        d.put("app", "atlas").put("v", 1).put("at", now)
        d.put("favs", JSONArray().apply { favs.forEach { put(JSONObject().put("name", it.first).put("url", it.second)) } })
        d.put("reading", runCatching { JSONArray(prefs.getString("reading", "[]")) }.getOrDefault(JSONArray()))
        d.put("tabs", tabsOut).put("engine", engineKey).put("wp", wp).put("accent", accentKey).put("groups", JSONArray(groups))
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
            d.optJSONArray("reading")?.let { prefs.edit().putString("reading", it.toString()).apply() }
            val w = d.optString("wp")
            val img = d.optString("wpimg")
            if (w == "photo" && img.startsWith("data:image")) {
                runCatching { Look.photoFile(this).writeBytes(android.util.Base64.decode(img.substringAfter(','), android.util.Base64.DEFAULT)); wp = "photo" }
            } else if (w in Look.wallpapers) wp = w
            d.optString("accent").takeIf { it in Look.accents && it != accentKey }?.let { accentKey = it; recreateAccent() }
            d.optJSONArray("groups")?.let { a ->
                val list = (0 until a.length()).map { a.optString(it).trim() }.filter { it.isNotEmpty() }.distinct()
                if (list != groups) {
                    tabs.forEach { if (it.group !in list) it.group = "" }
                    groups = list.toMutableList()
                    if (group !in groups) group = ""
                    prefs.edit().putString("groups", JSONArray(groups).toString()).putString("group", group).apply()
                    refreshTabBar()
                }
            }
            if (openTabs) d.optJSONArray("tabs")?.let { a ->
                for (i in 0 until minOf(a.length(), 20)) {
                    val o = a.optJSONObject(i) ?: continue
                    val u = o.optString("url")
                    val g = o.optString("group").takeIf { it in groups } ?: ""
                    if (u.startsWith("http") && tabs.none { it.url == u }) tabs.add(Tab(u, o.optString("label"), g))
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
                o.optString("accent").takeIf { it in Look.accents }?.let { e.putString("accent", it); Look.setAccent(it) }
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
        val list = visible()
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(4), dp(16), dp(8)) }
        val q = field("Search tabs")
        val rows = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        if (tabs.size > 4) col.addView(q)
        col.addView(rows)
        lateinit var d: AlertDialog
        fun draw(query: String) {
            rows.removeAllViews()
            // Searching looks through every tab, in all groups.
            val pool = if (query.isEmpty()) list else tabs.indices.toList()
            val hits = pool.filter { i -> query.isEmpty() || (tabLabel(tabs[i]) + " " + tabs[i].url).lowercase().contains(query.lowercase()) }
            if (hits.isEmpty()) rows.addView(text("No tabs match.", 14f, dim = true).apply { setPadding(0, dp(12), 0, 0) })
            for (i in hits) {
                val t = tabs[i]
                rows.addView(LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(0, dp(9), 0, dp(9))
                    addView(text((if (i == current) "●  " else "") + tabLabel(t), 15f, bold = i == current).apply { isSingleLine = true; ellipsize = TextUtils.TruncateAt.END })
                    val where = if (t.group != group) t.group.ifEmpty { "Tabs" } + " · " else ""
                    if (t.url.startsWith("http")) addView(text(where + (Uri.parse(t.url).host?.removePrefix("www.") ?: ""), 12f, dim = true))
                    setOnClickListener {
                        d.dismiss()
                        if (t.group != group) switchGroup(t.group)
                        select(tabs.indexOf(t))
                    }
                    setOnLongClickListener { closeTab(tabs.indexOf(t)); d.dismiss(); showTabs(); true }
                })
            }
        }
        q.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(e: Editable?) { draw(e?.toString()?.trim() ?: "") }
        })
        draw("")
        d = dialog()
            .setTitle(group.ifEmpty { "Tabs" } + " (${list.size}) · hold to close")
            .setView(ScrollView(this).apply { addView(col) })
            .setPositiveButton("New tab") { _, _ -> newTab("") }
            .setNeutralButton("Groups…") { _, _ -> showGroups() }
            .setNegativeButton("Close all") { _, _ ->
                list.sortedDescending().forEach { i -> tabs[i].view?.destroy(); tabs.removeAt(i) }
                current = -1; container.removeAllViews(); newTab("")
            }
            .create()
        d.show()
    }

    // ---------------- Reading list ----------------
    /** Saved as the same JSON the save uses: [{url, title, t, read?}], newest first. */
    private val reading: List<JSONObject>
        get() = runCatching { JSONArray(prefs.getString("reading", "[]")).let { a -> (0 until a.length()).mapNotNull { a.optJSONObject(it) } } }.getOrDefault(emptyList())

    private fun saveReading(list: List<JSONObject>) {
        prefs.edit().putString("reading", JSONArray().apply { list.take(200).forEach { put(it) } }.toString()).apply()
        changed(); renderHome()
    }

    private fun addReading(url: String, title: String) =
        saveReading(listOf(JSONObject().put("url", url).put("title", title).put("t", System.currentTimeMillis())) + reading.filter { it.optString("url") != url })

    private fun openReading(url: String) {
        saveReading(reading.map { if (it.optString("url") == url) JSONObject(it.toString()).put("read", true) else it })
        go(url)
    }

    private fun showReading() {
        val items = reading
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(4), dp(16), dp(8)) }
        lateinit var d: AlertDialog
        if (items.isEmpty()) col.addView(text("Nothing saved yet. Open the menu on any page and tap \"Save to reading list\".", 14f, dim = true).apply { setPadding(0, dp(8), 0, 0) })
        for (o in items) {
            val url = o.optString("url")
            col.addView(LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(0, dp(9), 0, dp(9))
                alpha = if (o.optBoolean("read")) .6f else 1f
                addView(text(o.optString("title").ifEmpty { url }, 15f, bold = !o.optBoolean("read")).apply { isSingleLine = true; ellipsize = TextUtils.TruncateAt.END })
                addView(text((Uri.parse(url).host?.removePrefix("www.") ?: "") + if (o.optBoolean("read")) " · read" else "", 12f, dim = true))
                setOnClickListener { d.dismiss(); openReading(url) }
                setOnLongClickListener { saveReading(reading.filter { it.optString("url") != url }); d.dismiss(); showReading(); true }
            })
        }
        d = dialog().setTitle("Reading list" + if (items.isNotEmpty()) " · hold to remove" else "")
            .setView(ScrollView(this).apply { addView(col) })
            .setNegativeButton("Done", null).create()
        d.show()
    }

    // ---------------- Bookmark import ----------------
    /** Reads a bookmarks file exported from another browser and adds the links to your favorites. */
    private fun importBookmarks(uri: Uri) {
        val html = runCatching { contentResolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) } }.getOrNull()
        if (html == null) { Toast.makeText(this, "That file couldn't be read.", Toast.LENGTH_SHORT).show(); return }
        val list = favs
        val have = list.map { it.second }.toHashSet()
        var added = 0
        Regex("<a\\s[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)).findAll(html).forEach { m ->
            val url = android.text.Html.fromHtml(m.groupValues[1], 0).toString()
            if (added >= 150 || !url.startsWith("http") || !have.add(url)) return@forEach
            val name = android.text.Html.fromHtml(m.groupValues[2], 0).toString().trim().ifEmpty { Uri.parse(url).host ?: url }
            list.add(name.take(60) to url); added++
        }
        if (added == 0) { Toast.makeText(this, "No new bookmarks found in that file.", Toast.LENGTH_SHORT).show(); return }
        favs = list
        renderHome()
        Toast.makeText(this, "Added $added bookmark" + (if (added == 1) "" else "s") + " to your favorites.", Toast.LENGTH_LONG).show()
    }

    // ---------------- Tab groups ----------------
    private fun saveGroups() {
        prefs.edit().putString("groups", JSONArray(groups).toString()).putString("group", group).apply()
        saveSession(); changed()
    }

    private fun switchGroup(g: String) {
        group = g
        prefs.edit().putString("group", g).apply()
        val list = visible()
        if (list.isEmpty()) newTab("") else select(list.maxByOrNull { tabs[it].hiddenAt } ?: list.last())
    }

    private fun showGroups() {
        val names = listOf("") + groups
        val labels = names.map { g -> (if (g == group) "●  " else "     ") + g.ifEmpty { "Tabs" } + "  ·  " + tabs.count { it.group == g } }.toTypedArray()
        val b = dialog().setTitle("Tab groups")
            .setItems(labels) { _, which -> switchGroup(names[which]) }
            .setPositiveButton("New group") { _, _ -> nameGroup(null) }
        if (group.isNotEmpty()) b.setNeutralButton("Rename or delete…") { _, _ ->
            dialog().setTitle(group).setItems(arrayOf("Rename", "Delete (move tabs to Tabs)", "Delete and close its tabs")) { _, w ->
                when (w) {
                    0 -> nameGroup(group)
                    else -> {
                        val old = group
                        groups.remove(old)
                        if (w == 2) tabs.indices.reversed().filter { tabs[it].group == old }.forEach { tabs[it].view?.destroy(); tabs.removeAt(it) }
                        else tabs.forEach { if (it.group == old) it.group = "" }
                        current = -1
                        saveGroups(); switchGroup("")
                    }
                }
            }.show()
        }
        b.show()
    }

    private fun nameGroup(old: String?) {
        val f = field("School, Games, Shopping…").apply { old?.let { setText(it) } }
        val box = FrameLayout(this).apply { setPadding(dp(20), dp(8), dp(20), 0); addView(f) }
        dialog().setTitle(if (old == null) "New tab group" else "Rename group").setView(box)
            .setPositiveButton(if (old == null) "Create" else "Rename") { _, _ ->
                val n = f.text.toString().trim()
                if (n.isEmpty() || n in groups) return@setPositiveButton
                if (old == null) { groups.add(n); saveGroups(); switchGroup(n) }
                else { groups[groups.indexOf(old)] = n; tabs.forEach { if (it.group == old) it.group = n }; group = n; saveGroups(); refreshTabBar() }
            }.setNegativeButton("Cancel", null).show()
    }

    // ---------------- Suggestions while typing ----------------
    private fun showSuggestions(raw: String) {
        sugg.removeAllViews()
        val q = raw.trim().lowercase()
        if (q.isEmpty() || !address.hasFocus()) { sugg.visibility = View.GONE; return }
        val w = wp
        fun hit(title: String, url: String) = title.lowercase().contains(q) || url.lowercase().contains(q)
        fun add(icon: String, title: String, sub: String, onClick: () -> Unit) = sugg.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = Look.glass(this@MainActivity, w, 12, strong = true)
            setPadding(dp(12), dp(8), dp(12), dp(8))
            addView(text(icon, 15f).apply { setTextColor(Look.accent); minWidth = dp(26) })
            addView(LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(text(title, 14.5f).apply { isSingleLine = true; ellipsize = TextUtils.TruncateAt.END })
                addView(text(sub, 12f, dim = true).apply { isSingleLine = true; ellipsize = TextUtils.TruncateAt.END })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            setOnClickListener { onClick() }
        }, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(4) })
        val seen = HashSet<String>()
        // Open tabs first: jump to them instead of opening a copy.
        tabs.forEachIndexed { i, t ->
            if (i != current && t.url.startsWith("http") && hit(t.title, t.url) && seen.size < 3 && seen.add(t.url))
                add("⇥", tabLabel(t), "Switch to tab" + if (t.group.isNotEmpty()) " · ${t.group}" else "") { hideKeyboard(); select(i) }
        }
        var n = 0
        favs.forEach { f -> if (n < 3 && hit(f.first, f.second) && seen.add(f.second)) { n++; add("★", f.first, Uri.parse(f.second).host ?: f.second) { go(f.second) } } }
        History.search(this, q, 8).forEach { h -> if (n < 6 && seen.add(h.url)) { n++; add("↺", h.title.ifEmpty { h.url }, Uri.parse(h.url).host ?: h.url) { go(h.url) } } }
        sugg.visibility = if (sugg.childCount > 0) View.VISIBLE else View.GONE
    }

    // ---------------- Press and hold a link ----------------
    private fun linkMenu(v: WebView): Boolean {
        val r = v.hitTestResult
        if (r.type != WebView.HitTestResult.SRC_ANCHOR_TYPE && r.type != WebView.HitTestResult.SRC_IMAGE_ANCHOR_TYPE) return false
        val msg = main.obtainMessage()
        v.requestFocusNodeHref(msg)
        val url = msg.data.getString("url")?.takeIf { it.startsWith("http") } ?: r.extra?.takeIf { it.startsWith("http") } ?: return false
        tap()
        // A live preview of where the link goes.
        val preview = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.userAgentString = v.settings.userAgentString
            webViewClient = WebViewClient()
            loadUrl(url)
        }
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(text(url, 12f, dim = true).apply { isSingleLine = true; ellipsize = TextUtils.TruncateAt.MIDDLE; setPadding(dp(20), dp(4), dp(20), dp(8)) })
            addView(preview, LinearLayout.LayoutParams(-1, (resources.displayMetrics.heightPixels * 0.45).toInt()))
        }
        val d = dialog().setView(box).setItems(arrayOf("Open", "Open in new tab", "Open in background", "Copy link", "Share", "Download")) { _, w ->
            when (w) {
                0 -> go(url)
                1 -> newTab(url)
                2 -> { newTab(url, select = false); Toast.makeText(this, "Opened in a new tab", Toast.LENGTH_SHORT).show() }
                3 -> (getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Link", url))
                4 -> startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url), "Share"))
                5 -> download(url, v.settings.userAgentString, null, null)
            }
        }.create()
        d.setOnDismissListener { preview.destroy() }
        d.show()
        return true
    }

    // ---------------- Downloads ----------------
    private fun download(url: String, ua: String?, disposition: String?, mime: String?) {
        if (url.startsWith("blob:")) {
            blobAskedAt = SystemClock.elapsedRealtime()
            currentView()?.evaluateJavascript("fetch(" + JSONObject.quote(url) + ").then(r=>r.blob()).then(b=>{const f=new FileReader();f.onload=()=>AtlasDownload.save(f.result," + JSONObject.quote(URLUtil.guessFileName(url, disposition, mime)) + ");f.readAsDataURL(b)})", null)
            return
        }
        if (url.startsWith("data:")) { blobAskedAt = SystemClock.elapsedRealtime(); BlobSaver().save(url, URLUtil.guessFileName(url, disposition, mime)); return }
        val name = URLUtil.guessFileName(url, disposition, mime)
        val req = DownloadManager.Request(Uri.parse(url)).apply {
            setTitle(name)
            mime?.let { setMimeType(it) }
            CookieManager.getInstance().getCookie(url)?.let { addRequestHeader("Cookie", it) }
            ua?.let { addRequestHeader("User-Agent", it) }
            setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
        }
        try { req.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name) }
        catch (e: Exception) { req.setDestinationInExternalFilesDir(this, Environment.DIRECTORY_DOWNLOADS, name) }
        val id = runCatching { (getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager).enqueue(req) }.getOrNull()
        if (id == null) { Toast.makeText(this, "Couldn't download this file", Toast.LENGTH_SHORT).show(); return }
        val ids = JSONArray(prefs.getString("downloads", "[]")).put(id)
        prefs.edit().putString("downloads", ids.toString()).apply()
        tap()
        Toast.makeText(this, "Downloading $name", Toast.LENGTH_SHORT).show()
    }

    @Volatile private var blobAskedAt = 0L

    /** Saves files a page builds itself (blob: and data: links) to Downloads. */
    private inner class BlobSaver {
        @JavascriptInterface fun save(dataUrl: String, name: String) {
            // Only right after you started a download: a page can't save files on its own.
            if (SystemClock.elapsedRealtime() - blobAskedAt > 60_000) return
            blobAskedAt = 0
            val bytes = runCatching { android.util.Base64.decode(dataUrl.substringAfter(','), android.util.Base64.DEFAULT) }.getOrNull() ?: return
            val mime = dataUrl.substringAfter("data:").substringBefore(';').ifEmpty { "application/octet-stream" }
            val ok = runCatching {
                if (Build.VERSION.SDK_INT >= 29) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, name)
                        put(MediaStore.Downloads.MIME_TYPE, mime)
                    }
                    val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)!!
                    contentResolver.openOutputStream(uri)!!.use { it.write(bytes) }
                } else {
                    val dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)!!.apply { mkdirs() }
                    File(dir, name).writeBytes(bytes)
                }
            }.isSuccess
            main.post { Toast.makeText(this@MainActivity, if (ok) "Saved $name to Downloads" else "Couldn't save $name", Toast.LENGTH_SHORT).show() }
        }
    }

    private fun showDownloads() {
        val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        val ids = JSONArray(prefs.getString("downloads", "[]")).let { a -> LongArray(a.length()) { a.getLong(it) } }
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(8), dp(16), dp(8)) }
        val d = dialog().setTitle("Downloads").setView(ScrollView(this).apply { addView(col) })
            .setPositiveButton("Open Files") { _, _ -> tryStart(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS)) }
            .setNegativeButton("Done", null).create()
        fun draw() {
            col.removeAllViews()
            if (ids.isEmpty()) { col.addView(text("Files you download show up here and in your Downloads folder.", 14f, dim = true)); return }
            dm.query(DownloadManager.Query().setFilterById(*ids))?.use { c ->
                val rows = mutableListOf<View>()
                while (c.moveToNext()) {
                    val id = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_ID))
                    val title = c.getString(c.getColumnIndexOrThrow(DownloadManager.COLUMN_TITLE)) ?: "Download"
                    val status = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                    val done = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                    val total = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                    val sub = when (status) {
                        DownloadManager.STATUS_SUCCESSFUL -> android.text.format.Formatter.formatShortFileSize(this, total) + " · tap to open"
                        DownloadManager.STATUS_FAILED -> "Didn't finish"
                        else -> if (total > 0) "${done * 100 / total}% · " + android.text.format.Formatter.formatShortFileSize(this, done) + " of " + android.text.format.Formatter.formatShortFileSize(this, total) else "Starting…"
                    }
                    rows.add(0, LinearLayout(this).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(0, dp(8), 0, dp(8))
                        addView(text(title, 15f).apply { isSingleLine = true; ellipsize = TextUtils.TruncateAt.MIDDLE })
                        if (status != DownloadManager.STATUS_SUCCESSFUL && status != DownloadManager.STATUS_FAILED && total > 0)
                            addView(ProgressBar(this@MainActivity, null, android.R.attr.progressBarStyleHorizontal).apply { max = 100; progress = (done * 100 / total).toInt() })
                        addView(text(sub, 12.5f, dim = true))
                        setOnClickListener {
                            if (status == DownloadManager.STATUS_SUCCESSFUL) dm.getUriForDownloadedFile(id)?.let { u ->
                                tryStart(Intent(Intent.ACTION_VIEW).setDataAndType(u, dm.getMimeTypeForDownloadedFile(id)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                            }
                        }
                        setOnLongClickListener {
                            dm.remove(id)
                            prefs.edit().putString("downloads", JSONArray(ids.filter { it != id }).toString()).apply()
                            d.dismiss(); showDownloads(); true
                        }
                    })
                }
                rows.forEach { col.addView(it) }
            }
        }
        draw()
        val tick = object : Runnable { override fun run() { if (d.isShowing) { draw(); main.postDelayed(this, 1000) } } }
        d.setOnShowListener { main.postDelayed(tick, 1000) }
        d.show()
    }

    // ---------------- Reader ----------------
    private fun openReader() {
        val v = currentView() ?: return
        v.evaluateJavascript(Scripts.extractArticle) { json ->
            val o = runCatching { JSONObject(json) }.getOrNull()
            val html = o?.optString("html").orEmpty()
            if (html.isEmpty()) { Toast.makeText(this, "No article found on this page", Toast.LENGTH_SHORT).show(); return@evaluateJavascript }
            showReader(o!!.optString("title"), o.optString("byline"), html, v.url ?: "")
        }
    }

    private fun showReader(title: String, byline: String, html: String, base: String) {
        val d = Dialog(this, android.R.style.Theme_DeviceDefault_Light_NoActionBar)
        val page = WebView(this).apply {
            settings.javaScriptEnabled = false
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    d.dismiss(); go(request.url.toString()); return true
                }
            }
        }
        fun render() {
            val t = Scripts.ReaderTheme.entries.getOrElse(prefs.getInt("readerTheme", 0)) { Scripts.ReaderTheme.PAPER }
            val f = Scripts.ReaderFont.entries.getOrElse(prefs.getInt("readerFont", 0)) { Scripts.ReaderFont.SERIF }
            page.setBackgroundColor(Color.parseColor(t.bg))
            page.loadDataWithBaseURL(base, Scripts.readerPage(title, byline, html, prefs.getFloat("readerScale", 1f), t, f), "text/html", "utf-8", null)
        }
        fun btn(label: String, onClick: () -> Unit) = TextView(this).apply {
            text = label; textSize = 16f; gravity = Gravity.CENTER; setTextColor(Look.accent)
            setPadding(dp(12), dp(10), dp(12), dp(10)); setOnClickListener { onClick() }
        }
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#F6F6F8"))
            addView(btn("A−") { prefs.edit().putFloat("readerScale", maxOf(0.8f, prefs.getFloat("readerScale", 1f) - 0.1f)).apply(); render() })
            addView(btn("A+") { prefs.edit().putFloat("readerScale", minOf(1.6f, prefs.getFloat("readerScale", 1f) + 0.1f)).apply(); render() })
            addView(btn("Colors") {
                dialog().setItems(Scripts.ReaderTheme.entries.map { it.label }.toTypedArray()) { _, w -> prefs.edit().putInt("readerTheme", w).apply(); render() }.show()
            })
            addView(btn("Font") {
                dialog().setItems(Scripts.ReaderFont.entries.map { it.label }.toTypedArray()) { _, w -> prefs.edit().putInt("readerFont", w).apply(); render() }.show()
            })
            addView(View(this@MainActivity), LinearLayout.LayoutParams(0, 1, 1f))
            addView(btn("Done") { d.dismiss() })
        }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
            addView(top)
            addView(page, LinearLayout.LayoutParams(-1, 0, 1f))
        }
        d.setContentView(col)
        d.setOnDismissListener { page.destroy() }
        render()
        d.show()
    }

    // ---------------- Find on page ----------------
    private fun findOnPage() {
        val v = currentView() ?: return
        val f = field("Find on page")
        val count = text("", 13f, dim = true).apply { setPadding(dp(4), 0, 0, 0) }
        v.setFindListener { active, total, done -> if (done) count.text = if (total == 0) "No matches" else "${active + 1} of $total" }
        f.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(e: Editable?) { v.findAllAsync(e?.toString() ?: "") }
        })
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(8), dp(20), 0); addView(f); addView(count) }
        val d = dialog().setView(box).setPositiveButton("Next", null).setNeutralButton("Previous", null)
            .setNegativeButton("Done") { _, _ -> v.clearMatches() }.create()
        d.window?.setGravity(Gravity.TOP)
        d.setOnShowListener {
            d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener { v.findNext(true) }
            d.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener { v.findNext(false) }
        }
        d.setOnCancelListener { v.clearMatches() }
        d.show()
    }

    // ---------------- History ----------------
    private fun showHistory() {
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(4), dp(16), dp(8)) }
        val q = field("Search history, or a day like \"tuesday\"")
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        col.addView(q); col.addView(list)
        lateinit var d: AlertDialog
        fun draw(query: String) {
            list.removeAllViews()
            var day = ""
            val items = History.search(this, query, 300)
            if (items.isEmpty()) list.addView(text(if (query.isEmpty()) "No history yet." else "Nothing found.", 14f, dim = true).apply { setPadding(0, dp(12), 0, 0) })
            for (h in items) {
                val label = History.dayTitle(h.time)
                if (label != day) { day = label; list.addView(text(label, 12.5f, dim = true, bold = true).apply { isAllCaps = true; setPadding(0, dp(14), 0, dp(4)) }) }
                list.addView(LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(0, dp(7), 0, dp(7))
                    addView(text(h.title.ifEmpty { h.url }, 14.5f).apply { isSingleLine = true; ellipsize = TextUtils.TruncateAt.END })
                    addView(text((Uri.parse(h.url).host ?: "") + " · " + DateFormat.getTimeInstance(DateFormat.SHORT).format(Date(h.time)), 12f, dim = true))
                    setOnClickListener { d.dismiss(); go(h.url) }
                    setOnLongClickListener { History.remove(this@MainActivity, h.url); draw(q.text.toString()); true }
                })
            }
        }
        q.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(e: Editable?) { draw(e?.toString()?.trim() ?: "") }
        })
        draw("")
        d = dialog().setTitle("History").setView(ScrollView(this).apply { addView(col) })
            .setNeutralButton("Clear") { _, _ -> History.clear(this) }
            .setNegativeButton("Done", null).create()
        d.show()
    }

    private fun showMenu() {
        val dark = prefs.getBoolean("darkWebsites", false)
        val items = arrayOf("New tab", "Reopen closed tab", "Reload", "Forward", "Reader", "Find on page", "Share", "Add to favorites",
            if (dark) "Dark websites: on" else "Dark websites: off", "History", "Downloads", "Tab groups", "Home page", "Settings", "Save to reading list", "Reading list")
        dialog().setItems(items) { _, which ->
            val v = currentView()
            val t = curTab()
            when (which) {
                0 -> newTab("")
                1 -> closed.removeLastOrNull()?.let { newTab(it) }
                2 -> v?.reload()
                3 -> if (v?.canGoForward() == true) v.goForward()
                4 -> openReader()
                5 -> findOnPage()
                6 -> t?.url?.takeIf { it.startsWith("http") }?.let {
                    startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, it), "Share"))
                }
                7 -> t?.url?.takeIf { it.startsWith("http") }?.let { u -> favs = favs.also { it.add(tabLabel(t) to u) }; tap(); renderHome() }
                8 -> setDarkWebsites(!dark)
                9 -> showHistory()
                10 -> showDownloads()
                11 -> showGroups()
                12 -> showHomeIn(current)
                13 -> showSettings()
                14 -> t?.url?.takeIf { it.startsWith("http") }?.let { u -> addReading(u, tabLabel(t)); tap(); Toast.makeText(this, "Saved to your reading list", Toast.LENGTH_SHORT).show() }
                15 -> showReading()
            }
        }.show()
    }

    /** Dark mode for websites runs before each page loads, so tabs are rebuilt with it on or off. */
    private fun setDarkWebsites(on: Boolean) {
        prefs.edit().putBoolean("darkWebsites", on).apply()
        tabs.forEachIndexed { i, t -> if (i != current) release(t) }
        curTab()?.let { t -> if (t.view != null) { release(t); select(current) } }
    }

    private fun showSettings() {
        val labels = arrayOf("Block ads & trackers", "Tab bar above the address bar", "Desktop sites", "Dark websites", "Hide bars while scrolling", "Haptics")
        val keys = arrayOf("blockAds", "tabBar", "desktop", "darkWebsites", "autoHideBars", "haptics")
        val defaults = booleanArrayOf(true, true, false, false, true, true)
        val checked = BooleanArray(keys.size) { prefs.getBoolean(keys[it], defaults[it]) }
        dialog().setTitle("Settings")
            .setMultiChoiceItems(labels, checked) { _, which, on ->
                prefs.edit().putBoolean(keys[which], on).apply()
                when (keys[which]) {
                    "tabBar" -> refreshTabBar()
                    "desktop" -> tabs.forEach { t -> t.view?.let { it.settings.userAgentString = if (on) DESKTOP_UA else (mobileUA ?: it.settings.userAgentString); it.reload() } }
                    "blockAds" -> currentView()?.reload()
                    "darkWebsites" -> setDarkWebsites(on)
                    "autoHideBars" -> showBars(true)
                }
            }
            .setPositiveButton("Ad block lists…") { _, _ -> showBlockLists() }
            .setNeutralButton("Clear data…") { _, _ -> clearData() }
            .setNegativeButton("Done", null)
            .show()
    }

    private fun showBlockLists() {
        val status = if (Filters.count == 0) "Not downloaded yet. Wick uses its small built-in list until then."
            else "${"%,d".format(Filters.count)} rules · updated " + DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(Filters.updatedAt))
        dialog().setTitle("EasyList + EasyPrivacy")
            .setMessage("The same lists uBlock Origin uses: tens of thousands of ad, tracker and annoyance rules. They update by themselves once a week.\n\n$status")
            .setPositiveButton("Update now") { _, _ ->
                Toast.makeText(this, "Updating block lists…", Toast.LENGTH_SHORT).show()
                work.execute {
                    val err = Filters.update(this)
                    main.post { Toast.makeText(this, err ?: "Block lists updated: ${"%,d".format(Filters.count)} rules", Toast.LENGTH_LONG).show() }
                }
            }
            .setNeutralButton("Search engine…") { _, _ -> pickEngine() }
            .setNegativeButton("Done", null).show()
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
