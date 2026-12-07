using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Reflection;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shell;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Atlas
{
    sealed class Tab
    {
        public string Url = "", Title = "", Group = "", DarkId;
        public bool Priv, Loading, Suspended, LowMemory, Closing;
        public WebView2 View;
        public ImageSource Icon;
        public MainWindow.TabUi Ui;
        public DateTime HiddenAt = DateTime.UtcNow;
    }

    sealed partial class MainWindow : Window
    {
        static readonly string[][] Engines =
        {
            new[] { "ddg", "DuckDuckGo", "https://duckduckgo.com/?q=" }, new[] { "google", "Google", "https://www.google.com/search?q=" },
            new[] { "bing", "Bing", "https://www.bing.com/search?q=" }, new[] { "brave", "Brave", "https://search.brave.com/search?q=" },
            new[] { "startpage", "Startpage", "https://www.startpage.com/do/search?query=" }, new[] { "ecosia", "Ecosia", "https://www.ecosia.org/search?q=" }
        };
        static readonly Dictionary<string, string> Shortcuts = new Dictionary<string, string>
        {
            ["w"] = "https://en.wikipedia.org/w/index.php?search=", ["yt"] = "https://www.youtube.com/results?search_query=",
            ["gh"] = "https://github.com/search?q=", ["r"] = "https://www.reddit.com/search/?q=", ["a"] = "https://www.amazon.com/s?k=",
            ["m"] = "https://www.google.com/maps/search/", ["g"] = "https://www.google.com/search?q="
        };
        static readonly string[] Blocked =
        {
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
};
        // Google refuses sign-in from embedded browsers but allows Firefox, so only its sign-in pages see Firefox.
        const string FirefoxUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:133.0) Gecko/20100101 Firefox/133.0";
        static readonly HttpClient Http = new HttpClient { Timeout = TimeSpan.FromSeconds(8) };
        static readonly HashSet<string> BlockedSet = new HashSet<string>(Blocked);

        static string HostOf(string url)
        {
            var i = url.IndexOf("://", StringComparison.Ordinal);
            if (i < 0) return "";
            var start = i + 3;
            var end = url.IndexOfAny(new[] { '/', ':', '?', '#' }, start);
            return (end < 0 ? url.Substring(start) : url.Substring(start, end - start)).ToLowerInvariant();
        }

        /// The block-list entry a host falls under (ads.example.com → example.com), or null.
        static string BlockedSuffix(string host)
        {
            while (host.Length > 0)
            {
                if (BlockedSet.Contains(host)) return host;
                var dot = host.IndexOf('.');
                if (dot < 0) return null;
                host = host.Substring(dot + 1);
            }
            return null;
        }

        static Settings S => Store.S;
        readonly List<Tab> tabs = new List<Tab>();
        readonly Stack<string> closedTabs = new Stack<string>();
        Tab cur;
        static Task<CoreWebView2Environment> env;

        // Window parts
        readonly Grid root = new Grid(), wallpaper = new Grid(), views = new Grid(), layout = new Grid();
        readonly StackPanel tabStrip = new StackPanel { Orientation = Orientation.Horizontal };
        readonly ScrollViewer tabScroll = new ScrollViewer { HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled, HorizontalAlignment = HorizontalAlignment.Left };
        Border toolbar, findBar, addrBox;
        TextBox addr, findBox;
        TextBlock lockIcon, starIcon, reloadIcon, maxIcon;
        Button backBtn, fwdBtn, reloadBtn, starBtn, updateBtn, readLaterBtn, tabSearchBtn;
        // Home page
        ScrollViewer home;
        TextBlock clockTime, clockDate;
        TextBox homeSearch;
        WrapPanel favPanel;
        Border addPanel, settingsPanel;
        Button editBtn, privBtn, engineBtn;
        bool editing;
        // Setup
        readonly Grid setupLayer = new Grid { Visibility = Visibility.Collapsed };
        readonly StackPanel setupCard = new StackPanel();
        string step = "0";
        bool setupAutoSave = true;
        // Suggestions
        readonly Popup sugPop = new Popup { AllowsTransparency = true, Placement = PlacementMode.Bottom, StaysOpen = true, PopupAnimation = PopupAnimation.None };
        readonly StackPanel sugList = new StackPanel();
        List<string[]> sugItems = new List<string[]>(); // [text, url or null]
        int sugSel = -1, sugSeq;
        TextBox sugFor;
        bool settingText;
        // Newer parts: groups, reader, downloads, history, toolbar that tucks away
        Button groupBtn, downloadsBtn;
        TextBlock groupLabel;
        Grid readerLayer;
        WebView2 readerView;
        string[] readerArticle; // title, byline, html, page url
        Border historyPanel;
        readonly Popup toast = new Popup { AllowsTransparency = true, Placement = PlacementMode.Custom, StaysOpen = true, IsHitTestVisible = false };
        readonly DispatcherTimer toastTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2.6) };
        bool barsShown = true;
        int wheelH;

        public MainWindow(string startUrl, string action = null)
        {
            Title = "Wick";
            Width = Math.Min(1280, SystemParameters.WorkArea.Width - 40);
            Height = Math.Min(820, SystemParameters.WorkArea.Height - 40);
            MinWidth = 560; MinHeight = 420;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI");
            UseLayoutRounding = true;
            try { Icon = BitmapFrame.Create(Assembly.GetExecutingAssembly().GetManifestResourceStream("icon.png")); } catch { }
            Resources.MergedDictionaries.Add(Theme.Styles());
            WindowChrome.SetWindowChrome(this, new WindowChrome
            {
                CaptionHeight = 40, ResizeBorderThickness = new Thickness(6), GlassFrameThickness = new Thickness(0, 0, 0, 1),
                CornerRadius = new CornerRadius(0), UseAeroCaptionButtons = false
            });

            Build();
            ApplyLook();
            Content = root;

            StateChanged += (s, e) => { root.Margin = WindowState == WindowState.Maximized ? new Thickness(7) : new Thickness(0); maxIcon.Text = WindowState == WindowState.Maximized ? "" : ""; };
            PreviewKeyDown += OnKey;
            Closing += (s, e) => { SaveSession(); Store.SaveNow(); };
            Activated += (s, e) => { if (lastPull < DateTime.UtcNow.AddSeconds(-30)) { lastPull = DateTime.UtcNow; _ = Pull(); } };
            LocationChanged += (s, e) => { sugPop.IsOpen = false; toast.IsOpen = false; };
            SourceInitialized += (s, e) => HwndSource.FromHwnd(new WindowInteropHelper(this).Handle)?.AddHook(WndProc);
            toastTimer.Tick += (s, e) => { toastTimer.Stop(); toast.IsOpen = false; };

            // EasyList + EasyPrivacy: load the last download, refresh it once a week.
            Task.Run(() => Filters.Load()).ContinueWith(_ => Dispatcher.BeginInvoke(new Action(() => { if (Filters.Stale) _ = UpdateFilters(false); })));

            // Clock on the home page (ticks only while the home page shows).
            var clock = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(15) };
            clock.Tick += (s, e) => { if (home.Visibility == Visibility.Visible) Tick(); };
            clock.Start(); Tick();

            // Background tabs give back memory: less after 30 s, frozen after 5 min, closed (reloads on return) after 30 min.
            var saver = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(30) };
            saver.Tick += (s, e) => _ = SaveMemory();
            saver.Start();

            // Bring back last session's tabs (they load only when opened).
            if (S.Restore) foreach (var t in S.Session) if (t.Length > 0 && IsWeb(t[0])) NewTab(t[0], focus: false, title: t.Length > 1 ? t[1] : "", group: t.Length > 2 && S.Groups.Contains(t[2]) ? t[2] : "");
            if (startUrl != null) NewTab(startUrl);
            else if (action == "private") NewTab(priv: true);
            else if (action == "new") NewTab();
            else if (Visible().Count > 0) Select(Visible().Last());
            else NewTab();

            if (!S.SetupDone) OpenSetup();
            else if (!string.IsNullOrEmpty(S.SaveCode)) { lastPull = DateTime.UtcNow; _ = Pull(); }
            _ = CheckUpdate();
        }

        // ================= Layout =================
        void Build()
        {
            root.Children.Add(wallpaper);
            root.Children.Add(layout);
            layout.RowDefinitions.Add(new RowDefinition { Height = new GridLength(40) });
            layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            layout.RowDefinitions.Add(new RowDefinition());

            // Row 0: tabs + window buttons. Empty space drags the window.
            var top = new DockPanel { LastChildFill = false };
            var caption = new StackPanel { Orientation = Orientation.Horizontal };
            caption.Children.Add(CaptionButton("", () => WindowState = WindowState.Minimized, false, "Minimize"));
            var max = CaptionButton("", () => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized, false, "Maximize");
            maxIcon = (TextBlock)max.Content;
            caption.Children.Add(max);
            caption.Children.Add(CaptionButton("", Close, true, "Close"));
            DockPanel.SetDock(caption, Dock.Right);
            top.Children.Add(caption);
            tabScroll.Content = tabStrip;
            tabScroll.Margin = new Thickness(8, 4, 0, 0);
            tabScroll.PreviewMouseWheel += (s, e) => { tabScroll.ScrollToHorizontalOffset(tabScroll.HorizontalOffset - e.Delta / 2.0); e.Handled = true; };
            WindowChrome.SetIsHitTestVisibleInChrome(tabScroll, true);
            DockPanel.SetDock(tabScroll, Dock.Left);
            top.Children.Add(tabScroll);
            top.Background = Brushes.Transparent;
            top.MouseEnter += (s, e) => SetBars(true);
            layout.Children.Add(top);

            // Row 1: the toolbar.
            backBtn = IconButton("", () => cur?.View?.CoreWebView2?.GoBack(), "Back (Alt+Left)");
            fwdBtn = IconButton("", () => cur?.View?.CoreWebView2?.GoForward(), "Forward (Alt+Right)");
            reloadBtn = IconButton("", ReloadOrStop, "Reload (Ctrl+R)");
            reloadIcon = (TextBlock)reloadBtn.Content;
            starBtn = IconButton("", ToggleFavorite, "Add to favorites");
            starIcon = (TextBlock)starBtn.Content;
            readLaterBtn = IconButton("\uE7BC", SaveForLater, "Save to reading list");
            updateBtn = new Button { Content = "Update", Style = Res<Style>("Btn"), Visibility = Visibility.Collapsed, FontWeight = FontWeights.SemiBold, ToolTip = "A new version of Wick is out" };
            updateBtn.SetResourceReference(ForegroundProperty, "Accent");
            updateBtn.Click += (s, e) => NewTab("https://atlas.browser-atlas.workers.dev/#get");
            var menuBtn = IconButton("", ShowMenu, "More");
            downloadsBtn = IconButton("\uE896", ShowDownloads, "Downloads (Ctrl+J)");
            downloadsBtn.Visibility = Visibility.Collapsed;
            var readerBtn = IconButton("\uE736", () => _ = ToggleReader(), "Reader view (F9)");

            addr = new TextBox { Style = Res<Style>("Field"), Margin = new Thickness(4, 0, 10, 0) };
            addr.GotKeyboardFocus += (s, e) => { settingText = true; addr.Text = cur?.Url ?? ""; settingText = false; addr.Dispatcher.BeginInvoke(new Action(addr.SelectAll)); };
            addr.PreviewMouseLeftButtonDown += (s, e) => { if (!addr.IsKeyboardFocusWithin) { e.Handled = true; addr.Focus(); } };
            addr.LostKeyboardFocus += (s, e) => { HideSug(); RenderToolbar(); };
            addr.TextChanged += (s, e) => { if (!settingText && addr.IsKeyboardFocusWithin) Suggest(addr, addrBox); };
            addr.PreviewKeyDown += (s, e) => FieldKey(e, addr, () => { Go(addr.Text); Keyboard.ClearFocus(); FocusPage(); });
            lockIcon = Glyph("", 12); lockIcon.Margin = new Thickness(12, 0, 2, 0); lockIcon.SetResourceReference(TextBlock.ForegroundProperty, "Dim");
            var addrGrid = new Grid();
            addrGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            addrGrid.ColumnDefinitions.Add(new ColumnDefinition());
            addrGrid.Children.Add(lockIcon);
            Grid.SetColumn(addr, 1); addrGrid.Children.Add(addr);
            addrBox = new Border { CornerRadius = new CornerRadius(10), Height = 32, Child = addrGrid, Margin = new Thickness(6, 0, 6, 0) };
            addrBox.SetResourceReference(Border.BackgroundProperty, "Frost2");

            var bar = new Grid { Margin = new Thickness(6, 0, 6, 0) };
            foreach (var w in new[] { 0, 0, 0, 1, 0, 0, 0, 0, 0, 0 }) bar.ColumnDefinitions.Add(new ColumnDefinition { Width = w == 1 ? new GridLength(1, GridUnitType.Star) : GridLength.Auto });
            var parts = new UIElement[] { backBtn, fwdBtn, reloadBtn, addrBox, readerBtn, readLaterBtn, starBtn, downloadsBtn, updateBtn, menuBtn };
            for (int i = 0; i < parts.Length; i++) { Grid.SetColumn(parts[i], i); bar.Children.Add(parts[i]); }
            toolbar = GlassBox(bar, 14);
            toolbar.Height = 46; toolbar.Margin = new Thickness(8, 2, 8, 8);
            toolbar.ToolTip = null;
            Grid.SetRow(toolbar, 1);
            layout.Children.Add(toolbar);

            // Row 2: find on page.
            findBox = new TextBox { Style = Res<Style>("Field"), Margin = new Thickness(12, 0, 8, 0) };
            findBox.TextChanged += (s, e) => Find(false, true);
            findBox.PreviewKeyDown += (s, e) =>
            {
                if (e.Key == Key.Enter) { Find(Keyboard.Modifiers.HasFlag(ModifierKeys.Shift), false); e.Handled = true; }
                if (e.Key == Key.Escape) { CloseFind(); e.Handled = true; }
            };
            var fg = new Grid();
            fg.ColumnDefinitions.Add(new ColumnDefinition());
            for (int i = 0; i < 3; i++) fg.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            fg.Children.Add(Placeholder(findBox, "Find on page"));
            var prev = IconButton("", () => Find(true, false), "Previous"); Grid.SetColumn(prev, 1); fg.Children.Add(prev);
            var next = IconButton("", () => Find(false, false), "Next"); Grid.SetColumn(next, 2); fg.Children.Add(next);
            var fx = IconButton("", CloseFind, "Close"); Grid.SetColumn(fx, 3); fg.Children.Add(fx);
            findBar = GlassBox(fg, 12);
            findBar.Height = 40; findBar.Margin = new Thickness(8, 0, 8, 8); findBar.Visibility = Visibility.Collapsed;
            Grid.SetRow(findBar, 2);
            layout.Children.Add(findBar);

            // Row 3: pages and the home page.
            views.Margin = new Thickness(8, 0, 8, 8);
            Grid.SetRow(views, 3);
            layout.Children.Add(views);
            BuildHome();
            Grid.SetRow(home, 3);
            layout.Children.Add(home);
            BuildReader();
            Grid.SetRow(readerLayer, 3);
            layout.Children.Add(readerLayer);

            Grid.SetRow(setupLayer, 1); Grid.SetRowSpan(setupLayer, 3);
            setupLayer.SetResourceReference(Panel.BackgroundProperty, "Frost");
            var card = GlassBox(setupCard, 28, strong: true);
            card.Padding = new Thickness(28); card.MaxWidth = 460; card.Margin = new Thickness(16, 8, 16, 24);
            card.VerticalAlignment = VerticalAlignment.Center;
            setupLayer.Children.Add(new ScrollViewer { Content = card, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
            layout.Children.Add(setupLayer);

            var sugBox = new Border { CornerRadius = new CornerRadius(14), Padding = new Thickness(6), Background = Theme.B("#F7F9FAFC"), BorderBrush = Theme.B("#14000000"), BorderThickness = new Thickness(1), Child = sugList, Margin = new Thickness(0, 6, 0, 0) };
            TextElement_SetDark(sugBox);
            sugPop.Child = sugBox;
            toast.PlacementTarget = toolbar;
            toast.CustomPopupPlacementCallback = (popup, target, offset) => new[] { new CustomPopupPlacement(new Point((target.Width - popup.Width) / 2, target.Height + 10), PopupPrimaryAxis.None) };
        }

        static void TextElement_SetDark(FrameworkElement e) => TextElement.SetForeground(e, Theme.B("#1D1F23"));

        void BuildHome()
        {
            var col = new StackPanel { MaxWidth = 760, Margin = new Thickness(24, 40, 24, 40), HorizontalAlignment = HorizontalAlignment.Stretch };
            clockTime = new TextBlock { FontSize = 84, FontWeight = FontWeights.Light, FontFamily = new FontFamily("Segoe UI Variable Display Light, Segoe UI Light, Segoe UI"), HorizontalAlignment = HorizontalAlignment.Center };
            clockTime.SetResourceReference(TextBlock.ForegroundProperty, "Fg");
            clockDate = new TextBlock { FontSize = 16, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, -4, 0, 28) };
            clockDate.SetResourceReference(TextBlock.ForegroundProperty, "Dim");
            col.Children.Add(clockTime);
            col.Children.Add(clockDate);

            homeSearch = new TextBox { Style = Res<Style>("Field"), FontSize = 16, Margin = new Thickness(6, 0, 18, 0) };
            var sg = new Grid();
            sg.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            sg.ColumnDefinitions.Add(new ColumnDefinition());
            var sIcon = Glyph("", 16); sIcon.Margin = new Thickness(18, 0, 6, 0); sIcon.SetResourceReference(TextBlock.ForegroundProperty, "Dim");
            sg.Children.Add(sIcon);
            var ph = Placeholder(homeSearch, "Search or type a site"); Grid.SetColumn(ph, 1); sg.Children.Add(ph);
            var searchBox = GlassBox(sg, 18, strong: true);
            searchBox.Height = 56; searchBox.MaxWidth = 620;
            homeSearch.TextChanged += (s, e) => { if (!settingText && homeSearch.IsKeyboardFocusWithin) Suggest(homeSearch, searchBox); };
            homeSearch.LostKeyboardFocus += (s, e) => HideSug();
            homeSearch.PreviewKeyDown += (s, e) => FieldKey(e, homeSearch, () => { var t = homeSearch.Text; homeSearch.Clear(); Go(t); });
            col.Children.Add(searchBox);

            favPanel = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 28, 0, 8), MaxWidth = 700 };
            col.Children.Add(favPanel);
            mostPanel = new StackPanel { Visibility = Visibility.Collapsed, Margin = new Thickness(0, 4, 0, 8) };
            var mostHead = Label("Most visited", 12.5, dim: true, bold: true); mostHead.HorizontalAlignment = HorizontalAlignment.Center;
            mostTiles = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Center, MaxWidth = 700 };
            mostPanel.Children.Add(mostHead); mostPanel.Children.Add(mostTiles);
            col.Children.Add(mostPanel);

            // Add a favorite.
            var an = new TextBox { Style = Res<Style>("Field") };
            var au = new TextBox { Style = Res<Style>("Field") };
            var ag = new StackPanel();
            ag.Children.Add(FieldBox(Placeholder(an, "Name")));
            ag.Children.Add(FieldBox(Placeholder(au, "Address, like example.com")));
            var addRow = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 4, 0, 0) };
            addRow.Children.Add(TextButton("Cancel", () => addPanel.Visibility = Visibility.Collapsed));
            var addGo = TextButton("Add", () =>
            {
                var u = Resolve(au.Text);
                if (u == null || !IsWeb(u)) { au.Focus(); return; }
                S.Favs.Add(new[] { string.IsNullOrWhiteSpace(an.Text) ? Host(u) : an.Text.Trim(), u });
                an.Clear(); au.Clear(); addPanel.Visibility = Visibility.Collapsed;
                Changed(); RenderFavs();
            }, primary: true);
            addRow.Children.Add(addGo);
            ag.Children.Add(addRow);
            addPanel = GlassBox(ag, 18, strong: true);
            addPanel.Padding = new Thickness(14); addPanel.MaxWidth = 420; addPanel.Margin = new Thickness(0, 8, 0, 8);
            addPanel.Visibility = Visibility.Collapsed;
            col.Children.Add(addPanel);

            var actions = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 8, 0, 0) };
            editBtn = TextButton("Edit", () => { editing = !editing; RenderFavs(); });
            privBtn = TextButton("Private tab", () => NewTab(priv: !(cur?.Priv ?? false)));
            engineBtn = TextButton("", ShowEngineMenu);
            var setBtn = TextButton("Settings", () =>
            {
                settingsPanel.Visibility = settingsPanel.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible;
                if (settingsPanel.Visibility == Visibility.Visible) { RenderSettings(); settingsPanel.BringIntoView(); }
            });
            var histBtn = TextButton("History", () => { if (historyPanel.Visibility == Visibility.Visible) historyPanel.Visibility = Visibility.Collapsed; else ShowHistory(); });
            var readBtn = TextButton("Reading list", () => { if (readingPanel.Visibility == Visibility.Visible) readingPanel.Visibility = Visibility.Collapsed; else ShowReading(); });
            foreach (var b in new[] { editBtn, privBtn, engineBtn, histBtn, readBtn, setBtn }) { b.Margin = new Thickness(4); actions.Children.Add(b); }
            col.Children.Add(actions);

            settingsPanel = GlassBox(new StackPanel(), 20, strong: true);
            settingsPanel.Padding = new Thickness(20, 8, 20, 8); settingsPanel.Margin = new Thickness(0, 16, 0, 0); settingsPanel.MaxWidth = 640;
            settingsPanel.Visibility = Visibility.Collapsed;
            col.Children.Add(settingsPanel);

            historyPanel = GlassBox(new StackPanel(), 20, strong: true);
            historyPanel.Padding = new Thickness(20, 12, 20, 12); historyPanel.Margin = new Thickness(0, 16, 0, 0); historyPanel.MaxWidth = 640;
            historyPanel.Visibility = Visibility.Collapsed;
            col.Children.Add(historyPanel);

            readingPanel = GlassBox(new StackPanel(), 20, strong: true);
            readingPanel.Padding = new Thickness(20, 12, 20, 12); readingPanel.Margin = new Thickness(0, 16, 0, 0); readingPanel.MaxWidth = 640;
            readingPanel.Visibility = Visibility.Collapsed;
            col.Children.Add(readingPanel);

            home = new ScrollViewer { Content = col, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Focusable = false };
        }

        // ================= Little UI helpers =================
        T Res<T>(string key) where T : class => (T)FindResource(key);

        static TextBlock Glyph(string g, double size = 14) =>
            new TextBlock { Text = g, FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"), FontSize = size, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center };

        Button IconButton(string glyph, Action click, string tip)
        {
            var b = new Button { Content = Glyph(glyph, 15), Style = Res<Style>("Btn"), Width = 36, Height = 34, Padding = new Thickness(0), ToolTip = tip };
            b.Click += (s, e) => click();
            return b;
        }

        Button TextButton(string text, Action click, bool primary = false, bool glass = true)
        {
            var b = new Button { Content = text, Style = Res<Style>(primary ? "Primary" : glass ? "Glass" : "Btn"), Padding = new Thickness(18, 0, 18, 0), MinHeight = 40 };
            b.Click += (s, e) => click();
            return b;
        }

        Button CaptionButton(string glyph, Action click, bool isClose, string tip)
        {
            var b = new Button { Content = Glyph(glyph, 10), Style = Res<Style>("Btn"), Width = 46, Height = 40, Tag = "0", ToolTip = tip, VerticalAlignment = VerticalAlignment.Top };
            WindowChrome.SetIsHitTestVisibleInChrome(b, true);
            b.Click += (s, e) => click();
            if (isClose)
            {
                b.MouseEnter += (s, e) => { b.Background = Theme.B("#C42B1C"); b.Foreground = Brushes.White; };
                b.MouseLeave += (s, e) => { b.ClearValue(BackgroundProperty); b.ClearValue(ForegroundProperty); };
            }
            return b;
        }

        static Border GlassBox(UIElement child, double radius, bool strong = false)
        {
            var b = new Border { CornerRadius = new CornerRadius(radius), BorderThickness = new Thickness(1), Child = child };
            b.SetResourceReference(Border.BackgroundProperty, strong ? "Frost2" : "Frost");
            b.SetResourceReference(Border.BorderBrushProperty, "Rim");
            return b;
        }

        static Border FieldBox(UIElement child)
        {
            var b = new Border { CornerRadius = new CornerRadius(12), Height = 44, Margin = new Thickness(0, 0, 0, 8), Padding = new Thickness(14, 0, 14, 0), Child = child, BorderThickness = new Thickness(1) };
            b.SetResourceReference(Border.BackgroundProperty, "Frost2");
            b.SetResourceReference(Border.BorderBrushProperty, "Rim");
            return b;
        }

        /// A text box with grey hint text while it's empty.
        static Grid Placeholder(Control box, string hint)
        {
            var g = new Grid();
            var t = new TextBlock { Text = hint, IsHitTestVisible = false, VerticalAlignment = VerticalAlignment.Center, FontSize = box.FontSize, Margin = new Thickness(2, 0, 0, 0) };
            t.SetResourceReference(TextBlock.ForegroundProperty, "Dim");
            g.Children.Add(t);
            g.Children.Add(box);
            void Upd() => t.Visibility = (box is TextBox tb ? tb.Text.Length : ((PasswordBox)box).Password.Length) == 0 ? Visibility.Visible : Visibility.Collapsed;
            if (box is TextBox x) x.TextChanged += (s, e) => Upd(); else ((PasswordBox)box).PasswordChanged += (s, e) => Upd();
            return g;
        }

        TextBlock Label(string text, double size = 14, bool dim = false, bool bold = false)
        {
            var t = new TextBlock { Text = text, FontSize = size, TextWrapping = TextWrapping.Wrap, FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal };
            t.SetResourceReference(TextBlock.ForegroundProperty, dim ? "Dim" : "Fg");
            return t;
        }

        void Tick()
        {
            var n = DateTime.Now;
            clockTime.Text = n.ToString("h:mm");
            clockDate.Text = n.ToString("dddd, MMMM d");
        }

        void ApplyLook()
        {
            Theme.Apply(Resources, S.Wp, S.Accent);
            Theme.Paint(wallpaper, S.Wp);
            Background = wallpaper.Background;
            foreach (var t in tabs) if (t.Ui != null) { t.Ui.Look = null; t.Ui.IconSig = null; }
            RenderAll();
            if (favPanel != null) RenderFavs();
        }

        // ================= Tabs =================
        static bool IsWeb(string u) => u != null && (u.StartsWith("https://", StringComparison.OrdinalIgnoreCase) || u.StartsWith("http://", StringComparison.OrdinalIgnoreCase));

        static string Host(string u)
        {
            try { var h = new Uri(u).Host; return h.StartsWith("www.") ? h.Substring(4) : h; } catch { return ""; }
        }

        string EngineUrl => (Engines.FirstOrDefault(e => e[0] == S.Engine) ?? Engines[0])[2];

        string Resolve(string text)
        {
            var t = (text ?? "").Trim();
            if (t.Length == 0) return null;
            var sp = t.IndexOf(' ');
            if (sp > 0 && Shortcuts.TryGetValue(t.Substring(0, sp).ToLowerInvariant(), out var sc)) return sc + Uri.EscapeDataString(t.Substring(sp + 1).Trim());
            if (System.Text.RegularExpressions.Regex.IsMatch(t, @"^[a-z][a-z0-9+.-]*://", System.Text.RegularExpressions.RegexOptions.IgnoreCase)) return t;
            if (!t.Contains(" ") && (System.Text.RegularExpressions.Regex.IsMatch(t, @"^[^\s/]+\.[a-z]{2,}(:\d+)?([/?#].*)?$", System.Text.RegularExpressions.RegexOptions.IgnoreCase)
                || System.Text.RegularExpressions.Regex.IsMatch(t, @"^localhost(:\d+)?", System.Text.RegularExpressions.RegexOptions.IgnoreCase))) return "https://" + t;
            return EngineUrl + Uri.EscapeDataString(t);
        }

        void Go(string text)
        {
            HideSug();
            var u = Resolve(text);
            if (u == null) return;
            if (cur == null) NewTab(u); else Load(cur, u);
        }

        Tab NewTab(string url = "", bool priv = false, bool focus = true, string title = "", string group = null)
        {
            var t = new Tab { Url = url ?? "", Title = title ?? "", Priv = priv, Group = group ?? S.Group };
            var at = cur != null && focus ? tabs.IndexOf(cur) + 1 : tabs.Count;
            tabs.Insert(at, t);
            if (focus) Select(t);
            RenderTabs(); SaveSession();
            if (focus && string.IsNullOrEmpty(url)) Dispatcher.BeginInvoke(new Action(() => homeSearch.Focus()), DispatcherPriority.Input);
            return t;
        }

        void Load(Tab t, string url)
        {
            t.Url = url; t.Title = ""; t.Icon = null;
            if (t.View?.CoreWebView2 != null) t.View.CoreWebView2.Navigate(url);
            Select(t);
            SaveSession();
        }

        void Select(Tab t)
        {
            if (cur != t) { CloseFind(); CloseReader(); }
            if (t != null && t.Group != S.Group) { S.Group = t.Group; Store.Save(); }
            SetBars(true);
            var old = cur;
            cur = t;
            if (old != null && old != t) old.HiddenAt = DateTime.UtcNow;
            if (t != null && t.Url.Length > 0 && t.View == null) _ = CreateView(t);
            foreach (var x in tabs) if (x.View != null) x.View.Visibility = x == t && x.Url.Length > 0 && setupLayer.Visibility != Visibility.Visible ? Visibility.Visible : Visibility.Collapsed;
            if (t?.View?.CoreWebView2 != null)
            {
                try { t.View.CoreWebView2.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Normal; } catch { }
                t.LowMemory = false; t.Suspended = false;
            }
            var wasHome = home.Visibility == Visibility.Visible;
            home.Visibility = t == null || t.Url.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
            if (home.Visibility == Visibility.Visible)
            {
                Tick();
                if (!wasHome || old != t) home.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(140)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
            }
            RenderAll();
            if (t?.View != null && t.Url.Length > 0 && !addr.IsKeyboardFocusWithin) Dispatcher.BeginInvoke(new Action(FocusPage), DispatcherPriority.Input);
        }

        void FocusPage() { if (cur?.View != null && cur.View.Visibility == Visibility.Visible) cur.View.Focus(); }

        List<Tab> Visible() => tabs.Where(x => x.Group == S.Group).ToList();

        /// Closes a tab with a quick shrink-and-fade.
        void CloseTabAnimated(Tab t)
        {
            var box = t.Ui?.Box;
            if (t.Closing) return;
            if (box == null || !box.IsLoaded) { CloseTab(t); return; }
            // Switch to the neighbor right away, so the click feels instant; the old tab then slides shut.
            if (cur == t)
            {
                var vis = Visible();
                var vi = vis.IndexOf(t);
                vis.Remove(t);
                if (vis.Count == 0) { CloseTab(t); return; }
                Select(vis[Math.Max(0, Math.Min(vi, vis.Count - 1))]);
            }
            t.Closing = true;
            box.IsHitTestVisible = false;
            box.ClipToBounds = true;
            var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            var collapse = new DoubleAnimation(box.ActualWidth, 0, TimeSpan.FromMilliseconds(170)) { EasingFunction = ease };
            collapse.Completed += (s, e) => CloseTab(t);
            box.BeginAnimation(OpacityProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(100)));
            box.BeginAnimation(MarginProperty, new ThicknessAnimation(new Thickness(0), TimeSpan.FromMilliseconds(170)) { EasingFunction = ease });
            box.BeginAnimation(WidthProperty, collapse);
        }

        void CloseTab(Tab t)
        {
            var vis = Visible();
            var vi = vis.IndexOf(t);
            var i = tabs.IndexOf(t);
            if (i < 0) return;
            tabs.RemoveAt(i);
            if (t.Url.Length > 0 && !t.Priv) closedTabs.Push(t.Url);
            DisposeView(t);
            vis.Remove(t);
            if (vis.Count == 0) { if (cur == t) cur = null; NewTab(); return; }
            if (cur == t) Select(vis[Math.Max(0, Math.Min(vi, vis.Count - 1))]);
            RenderTabs(); SaveSession();
        }

        void SwitchTab(int by)
        {
            var vis = Visible();
            if (vis.Count < 2) return;
            var i = vis.IndexOf(cur);
            Select(vis[(i + by + vis.Count) % vis.Count]);
        }

        void DisposeView(Tab t)
        {
            if (t.View == null) return;
            views.Children.Remove(t.View);
            try { t.View.Dispose(); } catch { }
            t.View = null; t.Loading = false; t.Suspended = false; t.LowMemory = false;
        }

        void SaveSession()
        {
            S.Session = tabs.Where(t => !t.Priv && IsWeb(t.Url)).Select(t => new[] { t.Url, t.Title, t.Group }).ToList();
            Store.Save();
            Changed(false);
        }

        void AddHistory(string url, string title, bool visit = false)
        {
            if (!IsWeb(url)) return;
            var old = S.Hist.FindIndex(h => h[0] == url);
            var prevTitle = old >= 0 ? S.Hist[old][1] : "";
            var visits = old >= 0 ? Visits(S.Hist[old]) : 0;
            if (old >= 0) S.Hist.RemoveAt(old);
            S.Hist.Insert(0, new[] { url, string.IsNullOrEmpty(title) ? prevTitle : title, DateTime.UtcNow.Ticks.ToString(), (visits + (visit || old < 0 ? 1 : 0)).ToString() });
            if (S.Hist.Count > 1000) S.Hist.RemoveRange(1000, S.Hist.Count - 1000);
            Store.Save();
        }

        static int Visits(string[] h) => h.Length > 3 && int.TryParse(h[3], out var n) ? n : 1;
        static DateTime? Visited(string[] h) => h.Length > 2 && long.TryParse(h[2], out var t) && t > 0 ? new DateTime(t, DateTimeKind.Utc).ToLocalTime() : (DateTime?)null;

        async Task SaveMemory()
        {
            var now = DateTime.UtcNow;
            foreach (var t in tabs.ToList())
            {
                var core = t.View?.CoreWebView2;
                if (t == cur || core == null) continue;
                var away = now - t.HiddenAt;
                bool audio = false;
                try { audio = core.IsDocumentPlayingAudio; } catch { }
                if (audio) continue;
                try
                {
                    if (away > TimeSpan.FromMinutes(30)) { DisposeView(t); continue; }
                    if (away > TimeSpan.FromMinutes(5) && !t.Suspended) t.Suspended = await core.TrySuspendAsync();
                    else if (away > TimeSpan.FromSeconds(30) && !t.LowMemory) { core.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Low; t.LowMemory = true; }
                }
                catch { }
            }
        }

        // ================= Pages (Edge WebView2) =================
        static Task<CoreWebView2Environment> Env()
        {
            if (env != null) return env;
            var options = new CoreWebView2EnvironmentOptions { AdditionalBrowserArguments = "--disable-background-networking --disable-component-update" };
            env = CoreWebView2Environment.CreateAsync(null, Path.Combine(Store.Dir, "Web"), options);
            return env;
        }

        async Task CreateView(Tab t)
        {
            var v = new WebView2 { Visibility = Visibility.Collapsed, DefaultBackgroundColor = System.Drawing.Color.White };
            t.View = v;
            views.Children.Add(v);
            CoreWebView2 core;
            try
            {
                var e = await Env();
                if (t.Priv)
                {
                    var opt = e.CreateCoreWebView2ControllerOptions();
                    opt.IsInPrivateModeEnabled = true;
                    opt.ProfileName = "private";
                    await v.EnsureCoreWebView2Async(e, opt);
                }
                else await v.EnsureCoreWebView2Async(e);
                core = v.CoreWebView2;
            }
            catch (WebView2RuntimeNotFoundException)
            {
                if (MessageBox.Show(this, "Wick needs Microsoft Edge WebView2, which comes with Windows 10 and 11 but is missing here. Open the download page?", "Wick", MessageBoxButton.YesNo) == MessageBoxResult.Yes)
                    Process.Start("https://developer.microsoft.com/microsoft-edge/webview2/");
                return;
            }
            catch { return; }
            if (t.View != v) return; // closed while starting

            var set = core.Settings;
            set.IsStatusBarEnabled = true;
            set.AreDevToolsEnabled = true;
            set.IsPasswordAutosaveEnabled = true;
            set.IsGeneralAutofillEnabled = true;
            set.IsSwipeNavigationEnabled = true;
            var normalUA = set.UserAgent;
            v.ZoomFactor = S.Zoom;

            var bigList = Filters.Count > 0;
            if (bigList) core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All);
            else
            {
                foreach (var d in Blocked)
                {
                    core.AddWebResourceRequestedFilter("*://" + d + "/*", CoreWebView2WebResourceContext.All);
                    core.AddWebResourceRequestedFilter("*://*." + d + "/*", CoreWebView2WebResourceContext.All);
                }
                core.AddWebResourceRequestedFilter("https://accounts.google.com/*", CoreWebView2WebResourceContext.All);
            }
            core.WebResourceRequested += (s, e) =>
            {
                var uri = e.Request.Uri;
                if (uri.StartsWith("https://accounts.google.com/", StringComparison.OrdinalIgnoreCase))
                {
                    e.Request.Headers.SetHeader("User-Agent", FirefoxUA);
                    foreach (var h in new[] { "sec-ch-ua", "sec-ch-ua-mobile", "sec-ch-ua-platform" }) e.Request.Headers.RemoveHeader(h);
                    return;
                }
                if (!S.BlockAds || e.ResourceContext == CoreWebView2WebResourceContext.Document) return;
                var host = HostOf(uri);
                var page = HostOf(core.Source);
                // A network's own website is left alone (only other sites can't load it).
                var net = BlockedSuffix(host);
                var block = net != null && page != net && !page.EndsWith("." + net);
                if (!block && bigList) block = Filters.ShouldBlock(host, page);
                if (block) e.Response = core.Environment.CreateWebResourceResponse(null, 403, "Blocked", "");
            };
            core.NavigationStarting += (s, e) =>
            {
                var u = e.Uri ?? "";
                if (!(IsWeb(u) || u.StartsWith("about:") || u.StartsWith("data:") || u.StartsWith("blob:") || u.StartsWith("file:") || u.StartsWith("edge:")))
                {
                    e.Cancel = true;
                    try { Process.Start(u); } catch { }
                    return;
                }
                var want = u.StartsWith("https://accounts.google.com/", StringComparison.OrdinalIgnoreCase) ? FirefoxUA : normalUA;
                if (set.UserAgent != want) set.UserAgent = want;
                t.Loading = true; Render();
                if (t == cur) SetBars(true);
            };
            core.NavigationCompleted += (s, e) => { t.Loading = false; Render(); };
            core.DOMContentLoaded += (s, e) =>
            {
                // Hides the empty boxes ads leave behind (EasyList's page rules).
                if (!S.BlockAds || Filters.Count == 0) return;
                var css = Filters.CssFor(HostOf(core.Source));
                if (css.Length > 0) _ = core.ExecuteScriptAsync(Scripts.HideCss(css));
            };
            core.WebMessageReceived += (s, e) =>
            {
                string m;
                try { m = e.TryGetWebMessageAsString(); } catch { return; }
                if (t != cur || !S.AutoHideBar) return;
                if (m == "atlas:bars:hide") SetBars(false); else if (m == "atlas:bars:show") SetBars(true);
            };
            core.DownloadStarting += (s, e) =>
            {
                e.Handled = true; // our own downloads list instead of Edge's
                TrackDownload(e.DownloadOperation, e.ResultFilePath);
            };
            core.ContextMenuRequested += (s, e) =>
            {
                var target = e.ContextMenuTarget;
                if (!target.HasLinkUri || !IsWeb(target.LinkUri)) return;
                var link = target.LinkUri;
                var en = core.Environment;
                var preview = en.CreateContextMenuItem("Preview link", null, CoreWebView2ContextMenuItemKind.Command);
                preview.CustomItemSelected += (a, b) => Dispatcher.BeginInvoke(new Action(() => ShowPreview(link, t.Priv)));
                var bg = en.CreateContextMenuItem("Open in background tab", null, CoreWebView2ContextMenuItemKind.Command);
                bg.CustomItemSelected += (a, b) => Dispatcher.BeginInvoke(new Action(() => { NewTab(link, priv: t.Priv, focus: false); Toast("Opened in a background tab"); }));
                e.MenuItems.Insert(0, preview);
                e.MenuItems.Insert(1, bg);
                e.MenuItems.Insert(2, en.CreateContextMenuItem("", null, CoreWebView2ContextMenuItemKind.Separator));
            };
            core.SourceChanged += (s, e) =>
            {
                t.Url = core.Source;
                if (!t.Priv) AddHistory(t.Url, t.Title, visit: true);
                Render(); SaveSession();
            };
            core.DocumentTitleChanged += (s, e) =>
            {
                t.Title = core.DocumentTitle;
                if (!t.Priv) AddHistory(t.Url, t.Title);
                Render(); SaveSession();
            };
            core.HistoryChanged += (s, e) => Render();
            core.FaviconChanged += async (s, e) =>
            {
                try
                {
                    using (var stream = await core.GetFaviconAsync(CoreWebView2FaviconImageFormat.Png))
                    {
                        if (stream == null || stream.Length == 0) { t.Icon = null; Render(); return; }
                        var ms = new MemoryStream(); stream.CopyTo(ms); ms.Position = 0;
                        var img = new BitmapImage();
                        img.BeginInit(); img.CacheOption = BitmapCacheOption.OnLoad; img.DecodePixelWidth = 32; img.StreamSource = ms; img.EndInit(); img.Freeze();
                        t.Icon = img; Render();
                    }
                }
                catch { }
            };
            core.NewWindowRequested += async (s, e) =>
            {
                // Pop-ups and "open in new tab" become Atlas tabs, still connected to the page that opened them.
                var def = e.GetDeferral();
                try
                {
                    var nt = new Tab { Url = e.Uri ?? "", Priv = t.Priv, Group = t.Group };
                    tabs.Insert(tabs.IndexOf(t) + 1, nt);
                    var background = e.WindowFeatures == null || !e.IsUserInitiated ? false : Keyboard.Modifiers.HasFlag(ModifierKeys.Control);
                    if (!background) Select(nt); else RenderTabs();
                    await CreateViewFor(nt);
                    if (nt.View?.CoreWebView2 != null) e.NewWindow = nt.View.CoreWebView2;
                    e.Handled = true;
                }
                catch { }
                finally { def.Complete(); }
            };
            core.WindowCloseRequested += (s, e) => CloseTab(t);
            core.ContainsFullScreenElementChanged += (s, e) => SetFullScreen(core.ContainsFullScreenElement);
            try
            {
                await core.AddScriptToExecuteOnDocumentCreatedAsync(Scripts.ScrollWatch);
                if (S.DarkSites) t.DarkId = await core.AddScriptToExecuteOnDocumentCreatedAsync(Scripts.DarkMode);
            }
            catch { }
            if (t.View != v) return;

            if (cur == t) v.Visibility = Visibility.Visible;
            if (t.Url.Length > 0 && !newWindowPending) core.Navigate(t.Url);
        }

        bool newWindowPending;
        async Task CreateViewFor(Tab t)
        {
            newWindowPending = true;
            try { if (t.View == null) await CreateView(t); else while (t.View.CoreWebView2 == null) await Task.Delay(20); }
            finally { newWindowPending = false; }
        }

        WindowState preFull;
        bool full;
        void SetFullScreen(bool on)
        {
            if (on == full) return;
            full = on;
            if (on) { preFull = WindowState; WindowState = WindowState.Normal; WindowState = WindowState.Maximized; }
            else WindowState = preFull;
            layout.RowDefinitions[0].Height = new GridLength(on ? 0 : 40);
            toolbar.Visibility = on ? Visibility.Collapsed : Visibility.Visible;
            views.Margin = on ? new Thickness(0) : new Thickness(8, 0, 8, 8);
            root.Margin = on ? new Thickness(0) : root.Margin;
        }

        void ReloadOrStop()
        {
            var c = cur?.View?.CoreWebView2;
            if (c == null) return;
            if (cur.Loading) c.Stop(); else c.Reload();
        }

        void ToggleFavorite()
        {
            if (cur == null || !IsWeb(cur.Url)) return;
            var i = S.Favs.FindIndex(f => f[1] == cur.Url);
            if (i >= 0) S.Favs.RemoveAt(i); else S.Favs.Add(new[] { string.IsNullOrEmpty(cur.Title) ? Host(cur.Url) : cur.Title, cur.Url });
            Changed(); RenderAll(); RenderFavs();
        }

        void Zoom(double d)
        {
            if (cur?.View == null) return;
            cur.View.ZoomFactor = d == 0 ? 1 : Math.Min(3, Math.Max(0.3, cur.View.ZoomFactor + d));
        }

        // ================= Find on page =================
        void OpenFind()
        {
            if (cur?.View?.CoreWebView2 == null) return;
            findBar.Visibility = Visibility.Visible;
            findBox.Focus(); findBox.SelectAll();
        }

        void CloseFind()
        {
            if (findBar == null || findBar.Visibility != Visibility.Visible) return;
            findBar.Visibility = Visibility.Collapsed;
            _ = cur?.View?.CoreWebView2?.ExecuteScriptAsync("getSelection().removeAllRanges()");
            FocusPage();
        }

        void Find(bool back, bool fresh)
        {
            var c = cur?.View?.CoreWebView2;
            if (c == null) return;
            var q = Vault.Json.Serialize(findBox.Text);
            _ = c.ExecuteScriptAsync((fresh ? "getSelection().removeAllRanges();" : "") + "window.find(" + q + ",false," + (back ? "true" : "false") + ",true)");
        }

        // ================= Drawing =================
        bool renderQueued;
        void Render()
        {
            if (renderQueued) return;
            renderQueued = true;
            Dispatcher.BeginInvoke(new Action(() => { renderQueued = false; RenderTabs(); RenderToolbar(); }), DispatcherPriority.Render);
        }

        void RenderAll() { if (home == null) return; RenderTabs(); RenderToolbar(); RenderHomeBits(); }

        /// Parts of one tab's button, kept between redraws so a title change updates one text, not the whole strip.
        internal sealed class TabUi { public Border Box; public ContentControl Icon; public TextBlock Title; public string IconSig, Look; }
        Button plusBtn;

        void RenderTabs()
        {
            var width = S.TabWidth == "s" ? 150 : S.TabWidth == "l" ? 280 : 220;
            var want = new List<UIElement>(tabs.Count + 2);
            if (groupBtn == null)
            {
                groupLabel = Label("", 12.5, bold: true);
                var gp = new StackPanel { Orientation = Orientation.Horizontal };
                var gi = Glyph("\uE8FD", 13); gi.SetResourceReference(TextBlock.ForegroundProperty, "Fg");
                gp.Children.Add(gi); gp.Children.Add(groupLabel);
                groupBtn = new Button { Content = gp, Style = Res<Style>("Btn"), Height = 32, Padding = new Thickness(10, 0, 10, 0), Margin = new Thickness(0, 0, 4, 0), ToolTip = "Tab groups" };
                groupBtn.Click += (s, e) => ShowGroupMenu(groupBtn);
            }
            var gname = S.Group.Length > 0 ? S.Group : "";
            groupLabel.Text = gname; groupLabel.Margin = new Thickness(gname.Length > 0 ? 6 : 0, 0, 0, 0);
            if (S.Groups.Count > 0 || S.Group.Length > 0) want.Add(groupBtn);
            foreach (var t in tabs)
            {
                if (t.Group != S.Group) continue;
                var ui = t.Ui ?? (t.Ui = MakeTabUi(t));
                var title = t.Title.Length > 0 ? t.Title : t.Url.Length > 0 ? Host(t.Url) : "New Tab";
                if (ui.Title.Text != title) { ui.Title.Text = title; ui.Box.ToolTip = title; }
                ui.Box.Width = width;
                var iconSig = (t.Icon != null ? t.Icon.GetHashCode().ToString() : Host(t.Url)) + (t.Loading ? "~" : "");
                if (ui.IconSig != iconSig)
                {
                    ui.IconSig = iconSig;
                    if (t.Icon != null) ui.Icon.Content = new Image { Source = t.Icon, Width = 16, Height = 16 };
                    else
                    {
                        var h = Host(t.Url);
                        var l = Label(t.Url.Length > 0 ? (h.Length > 0 ? h.Substring(0, 1).ToUpperInvariant() : "\u2022") : "+", 12, bold: true);
                        l.TextAlignment = TextAlignment.Center;
                        ui.Icon.Content = l;
                    }
                    ui.Icon.Opacity = t.Loading ? .45 : 1;
                }
                var look = (t == cur ? "on" : "off") + (t.Priv ? "p" : "");
                if (ui.Look != look)
                {
                    ui.Look = look;
                    if (t == cur)
                    {
                        ui.Box.SetResourceReference(Border.BackgroundProperty, "Frost2");
                        ui.Box.SetResourceReference(Border.BorderBrushProperty, "Rim");
                        if (t.Priv) ui.Box.Background = Theme.B("#66C9BEF0");
                    }
                    else
                    {
                        ui.Box.Background = t.Priv ? Theme.B("#33B8A9E0") : Brushes.Transparent;
                        ui.Box.BorderBrush = Brushes.Transparent;
                    }
                }
                want.Add(ui.Box);
            }
            if (plusBtn == null)
            {
                plusBtn = IconButton("\uE710", () => NewTab(priv: cur?.Priv ?? false), "New tab (Ctrl+T)");
                plusBtn.MouseRightButtonUp += (s, e) => { ShowGroupMenu(plusBtn); e.Handled = true; };
                plusBtn.Height = 32; plusBtn.Width = 32;
            }
            want.Add(plusBtn);
            if (tabSearchBtn == null) { tabSearchBtn = IconButton("\uE721", () => ShowTabSearch(tabSearchBtn), "Search tabs (Ctrl+Shift+A)"); tabSearchBtn.Height = 32; tabSearchBtn.Width = 32; }
            if (tabs.Count > 3) want.Add(tabSearchBtn);
            // Only touch the strip when tabs were added, closed or moved.
            var same = tabStrip.Children.Count == want.Count;
            for (int i = 0; same && i < want.Count; i++) same = tabStrip.Children[i] == want[i];
            if (!same) { tabStrip.Children.Clear(); foreach (var e in want) tabStrip.Children.Add(e); }
        }

        TabUi MakeTabUi(Tab t)
        {
            var ui = new TabUi();
            var g = new Grid { Height = 32 };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            g.ColumnDefinitions.Add(new ColumnDefinition());
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            ui.Icon = new ContentControl { Width = 16, Height = 16, Margin = new Thickness(12, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center, Focusable = false };
            g.Children.Add(ui.Icon);
            ui.Title = Label("", 12.5);
            ui.Title.TextWrapping = TextWrapping.NoWrap; ui.Title.TextTrimming = TextTrimming.CharacterEllipsis; ui.Title.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(ui.Title, 1); g.Children.Add(ui.Title);
            var x = new Button { Content = Glyph("\uE711", 9), Style = Res<Style>("Btn"), Width = 24, Height = 24, MinWidth = 0, MinHeight = 0, Padding = new Thickness(0), Margin = new Thickness(4, 0, 6, 0), Tag = "7", ToolTip = "Close tab" };
            x.Click += (s, e) => CloseTabAnimated(t);
            Grid.SetColumn(x, 2); g.Children.Add(x);
            var b = new Border { Height = 32, CornerRadius = new CornerRadius(10), Margin = new Thickness(0, 0, 4, 0), Child = g, BorderThickness = new Thickness(1), Cursor = Cursors.Hand };
            b.MouseEnter += (s, e) => { if (t != cur) b.SetResourceReference(Border.BackgroundProperty, "Hover"); };
            b.MouseLeave += (s, e) => { if (t != cur) b.Background = t.Priv ? Theme.B("#33B8A9E0") : Brushes.Transparent; };
            b.MouseDown += (s, e) =>
            {
                if (e.ChangedButton == MouseButton.Middle) { CloseTabAnimated(t); e.Handled = true; }
                else if (e.ChangedButton == MouseButton.Left && !(e.OriginalSource is DependencyObject d && IsInside(d, x))) Select(t);
            };
            b.MouseRightButtonUp += (s, e) => { TabMenu(t, b); e.Handled = true; };
            // Opening animation: the tab slides open (its width grows) and fades in.
            b.Opacity = 0; b.ClipToBounds = true;
            var shown = false;
            b.Loaded += (s, e) =>
            {
                if (t.Closing || shown) return;
                shown = true;
                var d = TimeSpan.FromMilliseconds(190);
                var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
                b.BeginAnimation(WidthProperty, new DoubleAnimation(0, b.Width, d) { EasingFunction = ease, FillBehavior = FillBehavior.Stop });
                b.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, d) { BeginTime = TimeSpan.FromMilliseconds(40) });
            };
            ui.Box = b;
            return ui;
        }

        static bool IsInside(DependencyObject d, DependencyObject parent)
        {
            for (; d != null; d = d is Visual || d is System.Windows.Media.Media3D.Visual3D ? VisualTreeHelper.GetParent(d) : LogicalTreeHelper.GetParent(d))
                if (d == parent) return true;
            return false;
        }

        string Pretty(string u)
        {
            try
            {
                var x = new Uri(u);
                if (x.Scheme != "http" && x.Scheme != "https") return u;
                var q = ParseQuery(x.Query);
                string term = null;
                foreach (var k in new[] { "q", "query", "search_query" }) if (q.TryGetValue(k, out var v)) { term = v; break; }
                if (term != null && System.Text.RegularExpressions.Regex.IsMatch(x.Host, @"(duckduckgo|google|bing|brave|startpage|ecosia|youtube)\.") && System.Text.RegularExpressions.Regex.IsMatch(x.AbsolutePath, @"search|results|^/$")) return term;
                return Host(u);
            }
            catch { return u; }
        }

        static Dictionary<string, string> ParseQuery(string query)
        {
            var d = new Dictionary<string, string>();
            foreach (var part in query.TrimStart('?').Split('&'))
            {
                var i = part.IndexOf('=');
                if (i <= 0) continue;
                try { d[Uri.UnescapeDataString(part.Substring(0, i))] = Uri.UnescapeDataString(part.Substring(i + 1).Replace('+', ' ')); } catch { }
            }
            return d;
        }

        void RenderToolbar()
        {
            var c = cur?.View?.CoreWebView2;
            backBtn.IsEnabled = c != null && c.CanGoBack;
            fwdBtn.IsEnabled = c != null && c.CanGoForward;
            reloadBtn.IsEnabled = c != null;
            reloadIcon.Text = cur != null && cur.Loading ? "" : "";
            if (!addr.IsKeyboardFocusWithin) { settingText = true; addr.Text = cur != null && cur.Url.Length > 0 ? Pretty(cur.Url) : ""; settingText = false; }
            lockIcon.Visibility = cur != null && cur.Url.StartsWith("https:") ? Visibility.Visible : Visibility.Collapsed;
            var fav = cur != null && IsWeb(cur.Url) && S.Favs.Any(f => f[1] == cur.Url);
            starIcon.Text = fav ? "" : "";
            if (fav) starIcon.SetResourceReference(TextBlock.ForegroundProperty, "Accent"); else starIcon.ClearValue(TextBlock.ForegroundProperty);
            starBtn.IsEnabled = cur != null && IsWeb(cur.Url);
            readLaterBtn.IsEnabled = cur != null && !cur.Priv && IsWeb(cur.Url);
            Title = cur != null && cur.Title.Length > 0 ? cur.Title + " — Wick" : "Wick";
            if (cur != null && cur.Priv) toolbar.Background = Theme.B("#4DC9BEF0"); else toolbar.SetResourceReference(Border.BackgroundProperty, "Frost");
        }

        void RenderHomeBits()
        {
            engineBtn.Content = "Search: " + (Engines.FirstOrDefault(e => e[0] == S.Engine) ?? Engines[0])[1];
            privBtn.Content = cur != null && cur.Priv ? "Private tab: on" : "Private tab";
            editBtn.Content = editing ? "Done" : "Edit";
        }

        void RenderFavs()
        {
            favPanel.Children.Clear();
            for (int i = 0; i < S.Favs.Count; i++)
            {
                var f = S.Favs[i];
                var idx = i;
                favPanel.Children.Add(Tile(f[0], f[1], editing ? "Remove" : f[0], () =>
                {
                    if (editing) { S.Favs.RemoveAt(idx); if (S.Favs.Count == 0) editing = false; Changed(); RenderFavs(); }
                    else Go(f[1]);
                }));
            }
            favPanel.Children.Add(Tile("+", null, "Add", () => { addPanel.Visibility = addPanel.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible; }));
            RenderMostVisited();
            RenderHomeBits();
        }

        Button Tile(string name, string url, string label, Action click)
        {
            var face = new Border { Width = 58, Height = 58, CornerRadius = new CornerRadius(16), BorderThickness = new Thickness(1), HorizontalAlignment = HorizontalAlignment.Center };
            face.SetResourceReference(Border.BackgroundProperty, "Frost2");
            face.SetResourceReference(Border.BorderBrushProperty, "Rim");
            var letter = Label(url == null ? "+" : (name.Length > 0 ? name.Substring(0, 1).ToUpperInvariant() : "•"), 20, bold: true);
            letter.HorizontalAlignment = HorizontalAlignment.Center; letter.VerticalAlignment = VerticalAlignment.Center;
            var g = new Grid();
            g.Children.Add(letter);
            if (url != null)
            {
                var im = new Image { Width = 28, Height = 28, Visibility = Visibility.Hidden };
                g.Children.Add(im);
                _ = LoadSiteIcon(Host(url), im, letter);
            }
            face.Child = g;
            var cap = Label(label, 12);
            cap.TextAlignment = TextAlignment.Center; cap.TextTrimming = TextTrimming.CharacterEllipsis; cap.TextWrapping = TextWrapping.NoWrap; cap.Margin = new Thickness(0, 8, 0, 0);
            var st = new StackPanel { Width = 82 };
            st.Children.Add(face); st.Children.Add(cap);
            var b = new Button { Content = st, Style = Res<Style>("Btn"), Padding = new Thickness(4, 10, 4, 8), Margin = new Thickness(4), Tag = "16", ToolTip = url };
            b.Click += (s, e) => click();
            return b;
        }

        /// Site icons for favorites: downloaded once into %LOCALAPPDATA%\Atlas\icons, then read from disk.
        static readonly Dictionary<string, ImageSource> iconCache = new Dictionary<string, ImageSource>();
        async Task LoadSiteIcon(string host, Image im, UIElement letter)
        {
            if (host.Length == 0) return;
            if (!iconCache.TryGetValue(host, out var src))
            {
                var file = Path.Combine(Store.Dir, "icons", host + ".png");
                try
                {
                    if (!File.Exists(file))
                    {
                        // DuckDuckGo's icon service, like iOS: Google's would learn every site you open.
                        var bytes = await Http.GetByteArrayAsync("https://icons.duckduckgo.com/ip3/" + Uri.EscapeDataString(host) + ".ico");
                        Directory.CreateDirectory(Path.GetDirectoryName(file));
                        File.WriteAllBytes(file, bytes);
                    }
                    var bmp = new BitmapImage();
                    bmp.BeginInit(); bmp.CacheOption = BitmapCacheOption.OnLoad; bmp.DecodePixelWidth = 56; bmp.UriSource = new Uri(file); bmp.EndInit(); bmp.Freeze();
                    src = iconCache[host] = bmp;
                }
                catch { return; }
            }
            im.Source = src; im.Visibility = Visibility.Visible; letter.Visibility = Visibility.Collapsed;
        }

        // ================= Menus =================
        void ShowEngineMenu()
        {
            var m = new ContextMenu();
            foreach (var e in Engines)
            {
                var key = e[0];
                var item = new MenuItem { Header = e[1], IsCheckable = true, IsChecked = S.Engine == key };
                item.Click += (s, a) => { S.Engine = key; Changed(); RenderHomeBits(); };
                m.Items.Add(item);
            }
            m.PlacementTarget = engineBtn; m.IsOpen = true;
        }

        void ShowMenu()
        {
            var m = new ContextMenu();
            void Add(string h, string key, Action a) { var i = new MenuItem { Header = h, InputGestureText = key }; i.Click += (s, e) => a(); m.Items.Add(i); }
            Add("New tab", "Ctrl+T", () => NewTab());
            Add("New private tab", "Ctrl+Shift+N", () => NewTab(priv: true));
            Add("Reopen closed tab", "Ctrl+Shift+T", Reopen);
            Add("Search tabs", "Ctrl+Shift+A", () => ShowTabSearch(toolbar));
            m.Items.Add(new Separator());
            Add("Find on page", "Ctrl+F", OpenFind);
            Add("Zoom in", "Ctrl+=", () => Zoom(.1));
            Add("Zoom out", "Ctrl+-", () => Zoom(-.1));
            Add("Actual size", "Ctrl+0", () => Zoom(0));
            Add("Print", "Ctrl+P", () => _ = cur?.View?.CoreWebView2?.ExecuteScriptAsync("print()"));
            Add("Reader view", "F9", () => _ = ToggleReader());
            var dark = new MenuItem { Header = "Dark websites", IsCheckable = true, IsChecked = S.DarkSites };
            dark.Click += (s, e) => SetDarkSites(!S.DarkSites);
            m.Items.Add(dark);
            m.Items.Add(new Separator());
            Add("Tab groups…", "", () => ShowGroupMenu(groupBtn != null && groupBtn.IsVisible ? (UIElement)groupBtn : plusBtn));
            if (cur != null && !cur.Priv && IsWeb(cur.Url)) Add("Save to reading list", "", SaveForLater);
            Add("Reading list", "", ShowReading);
            Add("History", "Ctrl+H", ShowHistory);
            Add("Downloads", "Ctrl+J", ShowDownloads);
            Add("Developer tools", "F12", () => cur?.View?.CoreWebView2?.OpenDevToolsWindow());
            Add("Settings", "", () => { HomeTab(); settingsPanel.Visibility = Visibility.Visible; RenderSettings(); settingsPanel.BringIntoView(); });
            m.IsOpen = true;
        }

        void Reopen() { if (closedTabs.Count > 0) NewTab(closedTabs.Pop()); }

        // ================= Settings =================
        string svMode;
        void RenderSettings()
        {
            var p = (StackPanel)settingsPanel.Child;
            p.Children.Clear();
            void Row(string title, string sub, UIElement right)
            {
                var g = new Grid { Margin = new Thickness(0, 10, 0, 10) };
                g.ColumnDefinitions.Add(new ColumnDefinition());
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var l = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 16, 0) };
                l.Children.Add(Label(title, 14, bold: true));
                if (!string.IsNullOrEmpty(sub)) l.Children.Add(Label(sub, 12.5, dim: true));
                g.Children.Add(l);
                if (right != null) { Grid.SetColumn(right, 1); ((FrameworkElement)right).VerticalAlignment = VerticalAlignment.Center; g.Children.Add(right); }
                if (p.Children.Count > 0) p.Children.Add(new Border { Height = 1, Opacity = .8 }.With(b => b.SetResourceReference(Border.BackgroundProperty, "Line")));
                p.Children.Add(g);
            }
            CheckBox Switch(bool on, Action<bool> set)
            {
                var c = new CheckBox { Style = Res<Style>("Switch"), IsChecked = on };
                c.Click += (s, e) => set(c.IsChecked == true);
                return c;
            }
            WrapPanel Seg(IEnumerable<(string v, string label)> opts, string current, Action<string> set)
            {
                var w = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right };
                foreach (var (v, label) in opts)
                {
                    var b = new Button { Content = label, Style = Res<Style>(v == current ? "Primary" : "Btn"), MinHeight = 30, Margin = new Thickness(2), Padding = new Thickness(10, 0, 10, 0), FontSize = 12.5 };
                    var val = v;
                    b.Click += (s, e) => { set(val); RenderSettings(); };
                    w.Children.Add(b);
                }
                return w;
            }

            Row("Block ads & trackers", "Stops them before they load.", Switch(S.BlockAds, v => { S.BlockAds = v; Store.Save(); }));
            var lists = new StackPanel { Orientation = Orientation.Horizontal };
            Button upd = null;
            upd = TextButton(filtersBusy ? "Updating…" : "Update", async () => { upd.IsEnabled = false; upd.Content = "Updating…"; await UpdateFilters(true); RenderSettings(); });
            upd.MinHeight = 34; upd.IsEnabled = !filtersBusy;
            lists.Children.Add(upd);
            Row("EasyList + EasyPrivacy", Filters.Count > 0 ? Filters.Count.ToString("N0") + " rules · updated " + Filters.UpdatedAt.ToLocalTime().ToString("MMM d") : "Not downloaded yet: using the built-in list.", lists);
            Row("Dark websites", "Turns bright sites dark. Sites that are already dark are left alone.", Switch(S.DarkSites, v => SetDarkSites(v)));
            Row("Hide toolbar while scrolling", "More room for reading. Scroll up or point at the top to bring it back.", Switch(S.AutoHideBar, v => { S.AutoHideBar = v; Store.Save(); if (!v) SetBars(true); }));
            Row("Reopen tabs on start", "Bring back last session's tabs.", Switch(S.Restore, v => { S.Restore = v; Store.Save(); }));

            var acc = new WrapPanel();
            foreach (var kv in Theme.Accents)
            {
                var key = kv.Key;
                var dot = new Button { Style = Res<Style>("Btn"), Width = 26, Height = 26, MinWidth = 0, MinHeight = 0, Margin = new Thickness(3), Tag = "13", Background = Theme.B(kv.Value), BorderThickness = new Thickness(S.Accent == key ? 2 : 0), ToolTip = key };
                dot.SetResourceReference(BorderBrushProperty, "Fg");
                dot.Click += (s, e) => { S.Accent = key; Changed(); ApplyLook(); RenderSettings(); };
                acc.Children.Add(dot);
            }
            Row("Accent", null, acc);
            Row("Import bookmarks", "Adds the bookmarks from another browser to your favorites. For Firefox or Safari, export them as a file first.", ImportButtons());

            var wps = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right, MaxWidth = 330 };
            foreach (var w in Theme.Wallpapers)
            {
                var key = w;
                var dot = new Button { Style = Res<Style>("Btn"), Width = 34, Height = 34, MinWidth = 0, MinHeight = 0, Margin = new Thickness(3), Tag = "10", Background = Theme.Swatch(w), BorderThickness = new Thickness(S.Wp == key ? 2 : 1), ToolTip = key == "live" ? "live (animated)" : key == "flame" ? "Wick, live (flickers)" : key };
                dot.SetResourceReference(BorderBrushProperty, S.Wp == key ? "Fg" : "Rim");
                dot.Click += (s, e) => { S.Wp = key; Changed(); ApplyLook(); RenderSettings(); };
                wps.Children.Add(dot);
            }
            var photo = new Button { Content = "Your photo", Style = Res<Style>(S.Wp == "photo" ? "Primary" : "Glass"), MinHeight = 34, Margin = new Thickness(3), Padding = new Thickness(12, 0, 12, 0), FontSize = 12.5 };
            photo.Click += (s, e) => PickPhoto();
            wps.Children.Add(photo);
            Row("Wallpaper", "Behind the new-tab page and the toolbar.", wps);

            Row("Page zoom", "For newly opened tabs.", Seg(new[] { ("0.8", "80%"), ("0.9", "90%"), ("1", "100%"), ("1.1", "110%"), ("1.25", "125%") },
                S.Zoom.ToString(System.Globalization.CultureInfo.InvariantCulture), v => { S.Zoom = double.Parse(v, System.Globalization.CultureInfo.InvariantCulture); Store.Save(); }));
            Row("Tab width", null, Seg(new[] { ("s", "Small"), ("m", "Medium"), ("l", "Large") }, S.TabWidth, v => { S.TabWidth = v; Store.Save(); RenderTabs(); }));

            // Auto-save
            if (!string.IsNullOrEmpty(S.SaveCode))
            {
                var r = new StackPanel { Orientation = Orientation.Horizontal };
                var now = TextButton("Save now", async () => { await Pull(); RenderSettings(); }); now.MinHeight = 34;
                var off = TextButton("Turn off", () =>
                {
                    if (MessageBox.Show(this, "Turn off auto-save on this computer? Your stuff stays here and in your save.", "Wick", MessageBoxButton.OKCancel) != MessageBoxResult.OK) return;
                    S.SaveCode = ""; S.SaveName = ""; Store.Save(); RenderSettings();
                }); off.MinHeight = 34; off.Margin = new Thickness(6, 0, 0, 0);
                r.Children.Add(now); r.Children.Add(off);
                var who = S.SaveName.Length > 0 ? "Saved as " + S.SaveName : "Using a save code";
                Row("Auto-save", who + " · " + (S.SyncAt > 0 ? "saved " + DateTimeOffset.FromUnixTimeMilliseconds(S.SyncAt).LocalDateTime.ToString("MMM d, h:mm tt") : "not saved yet"), r);
            }
            else if (svMode != null)
            {
                var name = new TextBox { Style = Res<Style>("Field") };
                var pass = new PasswordBox { Style = Res<Style>("Pass") };
                var msg = Label(svMode == "make" ? "Pick a save name and a password (6+ characters)." : "Type the save name and password from your other device.", 12.5, dim: true);
                var box = new StackPanel { Width = 260 };
                box.Children.Add(FieldBox(Placeholder(name, "Save name")));
                box.Children.Add(FieldBox(Placeholder(pass, "Password")));
                var btns = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
                btns.Children.Add(TextButton("Cancel", () => { svMode = null; RenderSettings(); }, glass: false));
                Button go = null;
                go = TextButton(svMode == "make" ? "Save" : "Load", async () =>
                {
                    go.IsEnabled = false; go.Content = "One moment…";
                    try
                    {
                        if (svMode == "make") await MakeSave(name.Text, pass.Password); else await LoadSave(name.Text, pass.Password);
                        svMode = null; RenderSettings();
                    }
                    catch (Exception ex) { msg.Text = ex.Message; msg.Foreground = Theme.B("#D92D20"); go.IsEnabled = true; go.Content = svMode == "make" ? "Save" : "Load"; }
                }, primary: true);
                btns.Children.Add(go);
                box.Children.Add(btns);
                var left = new StackPanel();
                Row(svMode == "make" ? "Make a save" : "Continue from a save", null, box);
                p.Children.Add(msg);
                Dispatcher.BeginInvoke(new Action(() => name.Focus()), DispatcherPriority.Input);
            }
            else
            {
                var r = new StackPanel { Orientation = Orientation.Horizontal };
                var mk = TextButton("Make a save", () => { svMode = "make"; RenderSettings(); }); mk.MinHeight = 34;
                var hv = TextButton("Continue from a save", () => { svMode = "have"; RenderSettings(); }); hv.MinHeight = 34; hv.Margin = new Thickness(6, 0, 0, 0);
                r.Children.Add(mk); r.Children.Add(hv);
                Row("Auto-save", "Encrypted save of your favorites, tabs and settings that works on all your devices.", r);
            }

            var su = TextButton("Run setup", OpenSetup); su.MinHeight = 34;
            Row("Setup", "Run the welcome steps again.", su);
            Button clr = null;
            clr = TextButton("Clear", async () =>
            {
                if (MessageBox.Show(this, "Clear cookies and website data? You will be signed out of websites.", "Wick", MessageBoxButton.OKCancel) != MessageBoxResult.OK) return;
                try
                {
                    var e = await Env();
                    var any = tabs.FirstOrDefault(t => t.View?.CoreWebView2 != null && !t.Priv);
                    if (any != null) await any.View.CoreWebView2.Profile.ClearBrowsingDataAsync();
                    else { foreach (var t in tabs) DisposeView(t); env = null; try { Directory.Delete(Path.Combine(Store.Dir, "Web"), true); } catch { } }
                    clr.Content = "Cleared";
                }
                catch { clr.Content = "Try again"; }
            }); clr.MinHeight = 34;
            Row("Clear cookies & site data", "Signs you out of websites.", clr);
            var rst = TextButton("Reset", () =>
            {
                if (MessageBox.Show(this, "Reset Wick favorites and settings?", "Wick", MessageBoxButton.OKCancel) != MessageBoxResult.OK) return;
                Store.Reset(); ApplyLook(); RenderSettings(); OpenSetup();
            }); rst.MinHeight = 34;
            Row("Reset Wick", "Favorites and settings go back to default.", rst);
            var ver = Label("Wick for Windows " + BuildId + " · Ninebolt Studios", 12, dim: true);
            ver.Margin = new Thickness(0, 6, 0, 8);
            p.Children.Add(ver);
        }

        static string BuildId
        {
            get
            {
                var v = Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "";
                return v.Length >= 7 ? v.Substring(0, 7) : "dev";
            }
        }

        void PickPhoto()
        {
            var dlg = new Microsoft.Win32.OpenFileDialog { Filter = "Pictures|*.jpg;*.jpeg;*.png;*.bmp;*.gif;*.webp|All files|*.*" };
            if (dlg.ShowDialog(this) != true) return;
            try
            {
                // Shrunk to at most 2200 px and saved as a JPEG, so it stays small on disk and in your save.
                var src = new BitmapImage();
                src.BeginInit(); src.CacheOption = BitmapCacheOption.OnLoad; src.UriSource = new Uri(dlg.FileName); src.EndInit();
                var scale = Math.Min(1, 2200.0 / Math.Max(src.PixelWidth, src.PixelHeight));
                BitmapSource img = scale < 1 ? new TransformedBitmap(src, new ScaleTransform(scale, scale)) : (BitmapSource)src;
                var enc = new JpegBitmapEncoder { QualityLevel = 80 };
                enc.Frames.Add(BitmapFrame.Create(img));
                using (var f = File.Create(Store.PhotoPath)) enc.Save(f);
                S.Wp = "photo"; Changed(); ApplyLook(); RenderSettings();
                if (setupLayer.Visibility == Visibility.Visible) SetupPage();
            }
            catch { MessageBox.Show(this, "That picture couldn't be opened.", "Wick"); }
        }

        // ================= Suggestions =================
        void Suggest(TextBox box, FrameworkElement anchor)
        {
            var q = box.Text.Trim();
            sugFor = box; sugSel = -1;
            if (q.Length == 0) { HideSug(); return; }
            var ql = q.ToLowerInvariant();
            var local = new List<string[]>(); // [text, url, kind]
            var seen = new HashSet<string>();
            string Key(string u) => System.Text.RegularExpressions.Regex.Replace(u, @"^https?://(www\.)?", "").TrimEnd('/');
            bool Hit(string title, string url) => url.ToLowerInvariant().Contains(ql) || (title ?? "").ToLowerInvariant().Contains(ql);
            // Tabs you already have open: jump to them instead of opening the page twice.
            foreach (var t in tabs)
                if (t != cur && IsWeb(t.Url) && Hit(t.Title, t.Url) && local.Count < 2 && seen.Add(Key(t.Url)))
                    local.Add(new[] { t.Title.Length > 0 ? t.Title : Host(t.Url), t.Url, "tab" });
            foreach (var f in S.Favs)
                if (Hit(f[0], f[1]) && local.Count < 4 && seen.Add(Key(f[1]))) local.Add(new[] { f[0], f[1], "fav" });
            // History: sites you visit most, and ones whose name starts with what you typed, come first.
            var ranked = S.Hist.Where(h => Hit(h[1], h[0]))
                .Select(h => (h, score: Visits(h) + (Host(h[0]).StartsWith(ql) ? 25 : 0) + ((Visited(h) ?? DateTime.MinValue) > DateTime.Now.AddDays(-3) ? 3 : 0)))
                .OrderByDescending(x => x.score).Select(x => x.h);
            foreach (var h in ranked)
            {
                if (local.Count >= 5) break;
                if (seen.Add(Key(h[0]))) local.Add(new[] { h[1].Length > 0 ? h[1] : Host(h[0]), h[0], "hist" });
            }
            sugItems = local;
            DrawSug(anchor);
            var seq = ++sugSeq;
            _ = Task.Run(async () =>
            {
                await Task.Delay(120);
                if (seq != sugSeq) return;
                var remote = new List<string>();
                try
                {
                    var json = await Http.GetStringAsync("https://duckduckgo.com/ac/?type=list&q=" + Uri.EscapeDataString(q.Length > 200 ? q.Substring(0, 200) : q));
                    if (Vault.Json.DeserializeObject(json) is object[] arr && arr.Length > 1 && arr[1] is object[] list) remote = list.OfType<string>().ToList();
                }
                catch { }
                await Dispatcher.BeginInvoke(new Action(() =>
                {
                    if (seq != sugSeq || sugFor != box || !box.IsKeyboardFocusWithin) return;
                    sugItems = local.Concat(remote.Where(r => r.ToLowerInvariant() != ql).Take(Math.Max(2, 7 - local.Count)).Select(r => new[] { r, null, "web" })).ToList();
                    DrawSug(anchor);
                }));
            });
        }

        void DrawSug(FrameworkElement anchor)
        {
            sugList.Children.Clear();
            if (sugItems.Count == 0) { sugPop.IsOpen = false; return; }
            for (int i = 0; i < sugItems.Count; i++)
            {
                var it = sugItems[i];
                var row = new Grid { Height = 36 };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(34) });
                row.ColumnDefinitions.Add(new ColumnDefinition());
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var kind = it.Length > 2 ? it[2] : "";
                var g = Glyph(kind == "tab" ? "\uE8A7" : kind == "fav" ? "\uE734" : kind == "hist" ? "\uE81C" : it[1] != null ? "" : "", 13);
                g.Foreground = Theme.B("#5D636B");
                row.Children.Add(g);
                var t = new TextBlock { Text = it[0], VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis, FontSize = 13.5 };
                Grid.SetColumn(t, 1); row.Children.Add(t);
                if (it[1] != null)
                {
                    var h = new TextBlock { Text = kind == "tab" ? "Switch to tab" : Host(it[1]), VerticalAlignment = VerticalAlignment.Center, Foreground = Theme.B("#5D636B"), FontSize = 12, Margin = new Thickness(10, 0, 10, 0) };
                    Grid.SetColumn(h, 2); row.Children.Add(h);
                }
                var b = new Border { CornerRadius = new CornerRadius(9), Child = row, Background = i == sugSel ? Theme.B("#1A2F6BFF") : Brushes.Transparent, Cursor = Cursors.Hand };
                var item = it;
                b.MouseEnter += (s, e) => { if (b.Background != null && !(b.Background is SolidColorBrush sb && sb.Color.A > 0)) b.Background = Theme.B("#0F000000"); };
                b.MouseLeave += (s, e) => b.Background = Brushes.Transparent;
                b.PreviewMouseLeftButtonDown += (s, e) => { e.Handled = true; PickSug(item); };
                sugList.Children.Add(b);
            }
            sugPop.PlacementTarget = anchor;
            sugPop.MinWidth = Math.Max(anchor.ActualWidth, 320);
            ((Border)sugPop.Child).Width = sugPop.MinWidth;
            sugPop.IsOpen = true;
        }

        void PickSug(string[] it)
        {
            var box = sugFor;
            HideSug();
            var open = it.Length > 2 && it[2] == "tab" ? tabs.FirstOrDefault(t => t.Url == it[1]) : null;
            if (open != null) { if (box == homeSearch) homeSearch.Clear(); Keyboard.ClearFocus(); Select(open); return; }
            Go(it[1] ?? it[0]);
            if (box == homeSearch) homeSearch.Clear();
            Keyboard.ClearFocus();
        }

        void HideSug() { sugPop.IsOpen = false; sugItems = new List<string[]>(); sugSel = -1; sugSeq++; }

        void FieldKey(KeyEventArgs e, TextBox box, Action enter)
        {
            if (sugPop.IsOpen && sugItems.Count > 0 && (e.Key == Key.Down || e.Key == Key.Up))
            {
                var n = sugItems.Count;
                sugSel = e.Key == Key.Down ? (sugSel + 1 >= n ? -1 : sugSel + 1) : (sugSel - 1 < -1 ? n - 1 : sugSel - 1);
                DrawSug((FrameworkElement)sugPop.PlacementTarget);
                e.Handled = true;
                return;
            }
            if (e.Key == Key.Enter)
            {
                e.Handled = true;
                if (sugPop.IsOpen && sugSel >= 0 && sugSel < sugItems.Count) PickSug(sugItems[sugSel]);
                else { HideSug(); enter(); }
            }
            if (e.Key == Key.Escape) { e.Handled = true; HideSug(); if (box == addr) { Keyboard.ClearFocus(); FocusPage(); RenderToolbar(); } }
        }

        // ================= Keyboard =================
        void OnKey(object sender, KeyEventArgs e)
        {
            var ctrl = Keyboard.Modifiers.HasFlag(ModifierKeys.Control);
            var shift = Keyboard.Modifiers.HasFlag(ModifierKeys.Shift);
            var alt = Keyboard.Modifiers.HasFlag(ModifierKeys.Alt);
            var key = e.Key == Key.System ? e.SystemKey : e.Key;
            bool H(Action a) { a(); e.Handled = true; return true; }
            if (ctrl && key == Key.T) { if (shift) H(Reopen); else H(() => NewTab(priv: cur?.Priv ?? false)); }
            else if (ctrl && shift && key == Key.N) H(() => NewTab(priv: true));
            else if (ctrl && key == Key.W || ctrl && key == Key.F4) H(() => { if (cur != null) CloseTabAnimated(cur); });
            else if (ctrl && key == Key.L || alt && key == Key.D || key == Key.F6) H(() => { SetBars(true); addr.Focus(); });
            else if (ctrl && key == Key.H) H(ShowHistory);
            else if (ctrl && shift && key == Key.A) H(() => ShowTabSearch(toolbar));
            else if (ctrl && key == Key.J) H(ShowDownloads);
            else if (key == Key.F9) H(() => _ = ToggleReader());
            else if (key == Key.Escape && readerLayer.Visibility == Visibility.Visible) H(CloseReader);
            else if (ctrl && key == Key.F) H(OpenFind);
            else if (ctrl && key == Key.R || key == Key.F5) H(() => cur?.View?.CoreWebView2?.Reload());
            else if (alt && key == Key.Left) H(() => cur?.View?.CoreWebView2?.GoBack());
            else if (alt && key == Key.Right) H(() => cur?.View?.CoreWebView2?.GoForward());
            else if (ctrl && (key == Key.OemPlus || key == Key.Add)) H(() => Zoom(.1));
            else if (ctrl && (key == Key.OemMinus || key == Key.Subtract)) H(() => Zoom(-.1));
            else if (ctrl && (key == Key.D0 || key == Key.NumPad0)) H(() => Zoom(0));
            else if (ctrl && key == Key.Tab) H(() => SwitchTab(shift ? -1 : 1));
            else if (ctrl && key >= Key.D1 && key <= Key.D9) H(() => { var vis = Visible(); if (vis.Count == 0) return; var n = key - Key.D1; Select(key == Key.D9 || n >= vis.Count ? vis[vis.Count - 1] : vis[n]); });
            else if (ctrl && key == Key.D && cur != null) H(ToggleFavorite);
            else if (key == Key.F12) H(() => cur?.View?.CoreWebView2?.OpenDevToolsWindow());
            else if (key == Key.F11) H(() => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized);
        }

        // ================= First-run setup =================
        void OpenSetup()
        {
            step = "0"; setupAutoSave = true;
            setupLayer.Visibility = Visibility.Visible;
            foreach (var t in tabs) if (t.View != null) t.View.Visibility = Visibility.Collapsed;
            SetupPage();
        }

        void FinishSetup()
        {
            S.SetupDone = true; Store.Save();
            setupLayer.Visibility = Visibility.Collapsed;
            Select(cur);
        }

        void SetupPage()
        {
            var c = setupCard;
            c.Children.Clear();
            void H1(string t) { var l = Label(t, 28, bold: true); l.FontWeight = FontWeights.Bold; l.Margin = new Thickness(0, 6, 0, 6); c.Children.Add(l); }
            void P(string t) { var l = Label(t, 14.5, dim: true); l.Margin = new Thickness(0, 0, 0, 18); c.Children.Add(l); }
            void Dots(int n)
            {
                var d = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 14) };
                for (int i = 1; i <= 3; i++)
                {
                    var b = new Border { Width = i == n ? 20 : 7, Height = 7, CornerRadius = new CornerRadius(4), Margin = new Thickness(0, 0, 5, 0) };
                    b.SetResourceReference(Border.BackgroundProperty, i == n ? "Fg" : "Line");
                    d.Children.Add(b);
                }
                c.Children.Add(d);
            }
            Grid Footer(string back, Button next)
            {
                var g = new Grid { Margin = new Thickness(0, 18, 0, 0) };
                g.ColumnDefinitions.Add(new ColumnDefinition());
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(10) });
                g.ColumnDefinitions.Add(new ColumnDefinition());
                var b = TextButton("Back", () => { step = back; SetupPage(); });
                b.MinHeight = 48;
                g.Children.Add(b);
                next.MinHeight = 48;
                Grid.SetColumn(next, 2); g.Children.Add(next);
                c.Children.Add(g);
                return g;
            }
            TextBlock Msg() { var m = Label("", 13); m.Foreground = Theme.B("#D92D20"); m.Margin = new Thickness(0, 4, 0, 0); c.Children.Add(m); return m; }

            if (step == "0")
            {
                var logo = new Image { Width = 64, Height = 64, HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(0, 0, 0, 12), Source = Icon };
                c.Children.Add(logo);
                H1("Welcome to Wick");
                P("A small, quiet browser. Start fresh, or pick up where you left off on your phone, iPad or another computer.");
                var a = TextButton("Start fresh", () => { step = "1"; SetupPage(); }, primary: true); a.MinHeight = 48;
                var b = TextButton("Continue from a save", () => { step = "load"; SetupPage(); }); b.MinHeight = 48; b.Margin = new Thickness(0, 10, 0, 0);
                c.Children.Add(a); c.Children.Add(b);
            }
            else if (step == "load")
            {
                H1("Continue from a save");
                P("Type the save name and password you picked on your other device.");
                var name = new TextBox { Style = Res<Style>("Field") };
                var pass = new PasswordBox { Style = Res<Style>("Pass") };
                c.Children.Add(FieldBox(Placeholder(name, "Save name")));
                c.Children.Add(FieldBox(Placeholder(pass, "Password")));
                var msg = Msg();
                Button go = null;
                go = TextButton("Continue", async () =>
                {
                    go.IsEnabled = false; go.Content = "Loading…"; msg.Text = "";
                    try { await LoadSave(name.Text, pass.Password); FinishSetup(); }
                    catch (Exception ex) { msg.Text = ex.Message; go.IsEnabled = true; go.Content = "Continue"; }
                }, primary: true);
                Footer("0", go);
                pass.KeyDown += (s, e) => { if (e.Key == Key.Enter) go.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent)); };
                Dispatcher.BeginInvoke(new Action(() => name.Focus()), DispatcherPriority.Input);
            }
            else if (step == "1")
            {
                Dots(1); H1("Search with"); P("You can change this any time.");
                foreach (var e in Engines)
                {
                    var key = e[0];
                    var g = new Grid();
                    g.ColumnDefinitions.Add(new ColumnDefinition());
                    g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    var l = Label(e[1], 15); l.VerticalAlignment = VerticalAlignment.Center; g.Children.Add(l);
                    if (S.Engine == key) { var ck = Glyph("", 14); ck.SetResourceReference(TextBlock.ForegroundProperty, "Accent"); Grid.SetColumn(ck, 1); g.Children.Add(ck); }
                    var b = new Button { Content = g, Style = Res<Style>("Btn"), HorizontalContentAlignment = HorizontalAlignment.Stretch, MinHeight = 46, Padding = new Thickness(14, 0, 14, 0), Margin = new Thickness(0, 0, 0, 4), Tag = "12" };
                    if (S.Engine == key) b.SetResourceReference(BackgroundProperty, "Frost2");
                    b.Click += (s, a) => { S.Engine = key; Changed(); RenderHomeBits(); SetupPage(); };
                    c.Children.Add(b);
                }
                Footer("0", TextButton("Next", () => { step = "2"; SetupPage(); }, primary: true));
            }
            else if (step == "2")
            {
                Dots(2); H1("Pick a wallpaper"); P("It sits behind your new-tab page.");
                var w = new UniformGrid { Columns = 4 };
                foreach (var wp in Theme.Wallpapers)
                {
                    var key = wp;
                    var b = new Button { Style = Res<Style>("Btn"), Height = 64, Margin = new Thickness(4), Tag = "14", Background = Theme.Swatch(wp), BorderThickness = new Thickness(S.Wp == key ? 2.5 : 1), ToolTip = wp };
                    b.SetResourceReference(BorderBrushProperty, S.Wp == key ? "Fg" : "Rim");
                    b.Click += (s, a) => { S.Wp = key; Changed(); ApplyLook(); SetupPage(); };
                    w.Children.Add(b);
                }
                var ph = new Button { Content = "Your photo", Style = Res<Style>(S.Wp == "photo" ? "Primary" : "Glass"), Height = 64, Margin = new Thickness(4), FontSize = 12.5 };
                ph.Click += (s, a) => PickPhoto();
                w.Children.Add(ph);
                c.Children.Add(w);
                Footer("1", TextButton("Next", () => { step = "3"; SetupPage(); }, primary: true));
            }
            else if (step == "3")
            {
                Dots(3); H1("Auto-save");
                P("Wick saves your favorites, tabs and settings by itself, encrypted so only your password opens them. Use the same name and password on your iPhone, iPad, Mac, Windows PC and Android.");
                var tg = new Grid { Margin = new Thickness(0, 0, 0, 10) };
                tg.ColumnDefinitions.Add(new ColumnDefinition());
                tg.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var tl = Label("Auto-save (recommended)", 15); tl.VerticalAlignment = VerticalAlignment.Center; tg.Children.Add(tl);
                var sw = new CheckBox { Style = Res<Style>("Switch"), IsChecked = setupAutoSave };
                sw.Click += (s, a) => { setupAutoSave = sw.IsChecked == true; SetupPage(); };
                Grid.SetColumn(sw, 1); tg.Children.Add(sw);
                c.Children.Add(FieldBox(tg));
                TextBox name = null; PasswordBox pass = null;
                if (setupAutoSave)
                {
                    name = new TextBox { Style = Res<Style>("Field") };
                    pass = new PasswordBox { Style = Res<Style>("Pass") };
                    c.Children.Add(FieldBox(Placeholder(name, "Save name (like your first name)")));
                    c.Children.Add(FieldBox(Placeholder(pass, "Password (6+ characters)")));
                    c.Children.Add(Label("Don't forget your password: nobody (not even us) can open your save without it.", 12.5, dim: true));
                    Dispatcher.BeginInvoke(new Action(() => name.Focus()), DispatcherPriority.Input);
                }
                var msg = Msg();
                Button go = null;
                go = TextButton("Start browsing", async () =>
                {
                    if (setupAutoSave)
                    {
                        go.IsEnabled = false; go.Content = "Saving…"; msg.Text = "";
                        try { await MakeSave(name.Text, pass.Password); }
                        catch (Exception ex) { msg.Text = ex.Message; go.IsEnabled = true; go.Content = "Start browsing"; return; }
                    }
                    FinishSetup();
                }, primary: true);
                Footer("2", go);
            }
        }

        // ================= Auto-save =================
        DateTime lastPull = DateTime.MinValue;
        DispatcherTimer pushTimer;
        bool applying;
        static long NowMs() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

        /// Something in the save changed: remember when, and send it a few seconds later.
        void Changed(bool save = true)
        {
            if (applying) return;
            S.ChangedAt = NowMs();
            if (save) Store.Save();
            if (string.IsNullOrEmpty(S.SaveCode)) return;
            if (pushTimer == null)
            {
                pushTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(6) };
                pushTimer.Tick += (s, e) => { pushTimer.Stop(); _ = Push(); };
            }
            pushTimer.Stop(); pushTimer.Start();
        }

        Dictionary<string, object> Snapshot()
        {
            var b = Store.Remote ?? new Dictionary<string, object>();
            var now = NowMs();
            var stamp = Convert.ToString(now, 16);
            var mine = tabs.Where(t => !t.Priv && IsWeb(t.Url)).Select((t, i) => (object)new Dictionary<string, object>
            {
                ["id"] = "w" + stamp + i, ["kind"] = "site", ["label"] = t.Title.Length > 0 ? t.Title : Host(t.Url), ["url"] = t.Url, ["t"] = now
            }.With(x => { if (t.Group.Length > 0) x["group"] = t.Group; })).ToList();
            var mineUrls = new HashSet<string>(tabs.Where(t => !t.Priv).Select(t => t.Url));
            var allTabs = mine.Concat(Store.Objects(b.TryGetValue("tabs", out var bt) ? bt : null).Where(t => !mineUrls.Contains(Store.Str(t, "url"))).Cast<object>()).Take(40).ToList();
            var recent = S.Hist.Take(40).Select(h => new Dictionary<string, object> { ["kind"] = "site", ["label"] = h[1].Length > 0 ? h[1] : Host(h[0]), ["url"] = h[0] })
                .Concat(Store.Objects(b.TryGetValue("recent", out var br) ? br : null))
                .Where(r => Store.Str(r, "url").Length > 0)
                .GroupBy(r => Store.Str(r, "url")).Select(g => (object)g.First()).Take(80).ToList();
            var d = new Dictionary<string, object>(b)
            {
                ["app"] = "atlas", ["v"] = 1, ["at"] = now,
                ["favs"] = S.Favs.Select(f => (object)new Dictionary<string, object> { ["name"] = f[0], ["url"] = f[1] }).ToList(),
                ["tabs"] = allTabs, ["recent"] = recent, ["engine"] = S.Engine, ["wp"] = S.Wp, ["accent"] = S.Accent,
                ["groups"] = S.Groups.Cast<object>().ToList(),
                ["reading"] = S.Reading.Select(r => (object)new Dictionary<string, object>
                {
                    ["url"] = r[0], ["title"] = r[1],
                    ["t"] = r.Length > 2 && long.TryParse(r[2], out var tk) && tk > 621355968000000000 ? (tk - 621355968000000000) / 10000 : now,
                }.With(x => { if (IsRead(r)) x["read"] = true; })).ToList()
            };
            if (S.Wp == "photo" && File.Exists(Store.PhotoPath))
            {
                var img = "data:image/jpeg;base64," + Convert.ToBase64String(File.ReadAllBytes(Store.PhotoPath));
                if (img.Length < 900000) d["wpimg"] = img;
            }
            else d["wpimg"] = "";
            return d;
        }

        void ApplyRemote(Dictionary<string, object> d, long updated, bool withTabs = false)
        {
            if (d == null || Store.Str(d, "app") != "atlas") return;
            applying = true;
            try
            {
                Store.Remote = d;
                if (d.ContainsKey("favs"))
                    S.Favs = Store.Objects(d["favs"]).Where(f => IsWeb(Store.Str(f, "url"))).Select(f => new[] { Store.Str(f, "name").Length > 0 ? Store.Str(f, "name") : Host(Store.Str(f, "url")), Store.Str(f, "url") }).ToList();
                var eng = Store.Str(d, "engine");
                if (Engines.Any(e => e[0] == eng)) S.Engine = eng;
                var wp = Store.Str(d, "wp");
                var wpimg = Store.Str(d, "wpimg");
                if (wp == "photo" && wpimg.StartsWith("data:image"))
                {
                    try { File.WriteAllBytes(Store.PhotoPath, Convert.FromBase64String(wpimg.Substring(wpimg.IndexOf(',') + 1))); S.Wp = "photo"; } catch { }
                }
                else if (Theme.Wallpapers.Contains(wp)) S.Wp = wp;
                var acc = Store.Str(d, "accent");
                if (Theme.Accents.ContainsKey(acc)) S.Accent = acc;
                if (d.ContainsKey("reading"))
                    S.Reading = Store.Objects(d["reading"]).Where(r => IsWeb(Store.Str(r, "url"))).Take(200).Select(r =>
                    {
                        long ms = 0; try { ms = Convert.ToInt64(r.TryGetValue("t", out var tv) ? tv : 0); } catch { }
                        return new[] { Store.Str(r, "url"), Store.Str(r, "title"), ms > 0 ? (ms * 10000 + 621355968000000000).ToString() : "", r.TryGetValue("read", out var rd) && rd is bool b && b ? "1" : "" };
                    }).ToList();
                // Tab groups: the save's list wins; tabs in a removed group go back to the main tabs.
                if (d.TryGetValue("groups", out var gs) && gs is System.Collections.IEnumerable ge && !(gs is string))
                {
                    var list = ge.OfType<string>().Where(x => x.Trim().Length > 0).Distinct().ToList();
                    if (!list.SequenceEqual(S.Groups))
                    {
                        foreach (var t in tabs) if (t.Group.Length > 0 && !list.Contains(t.Group)) t.Group = "";
                        S.Groups = list;
                        if (!list.Contains(S.Group)) S.Group = "";
                    }
                }
                foreach (var r in Store.Objects(d.TryGetValue("recent", out var rec) ? rec : null))
                {
                    var u = Store.Str(r, "url");
                    if (IsWeb(u) && !S.Hist.Any(h => h[0] == u)) S.Hist.Add(new[] { u, Store.Str(r, "label") });
                }
                if (S.Hist.Count > 1000) S.Hist.RemoveRange(1000, S.Hist.Count - 1000);
                if (withTabs)
                    foreach (var t in Store.Objects(d.TryGetValue("tabs", out var tb) ? tb : null))
                    {
                        var u = Store.Str(t, "url");
                        var g = Store.Str(t, "group");
                        if (IsWeb(u) && !tabs.Any(x => x.Url == u)) NewTab(u, focus: false, title: Store.Str(t, "label"), group: S.Groups.Contains(g) ? g : "");
                    }
                S.ChangedAt = updated; S.SyncAt = updated;
                Store.Save();
            }
            finally { applying = false; }
            ApplyLook();
        }

        async Task<Vault.Key> KeyFor(string code) => await Task.Run(() => Vault.For(code));

        async Task Pull()
        {
            if (string.IsNullOrEmpty(S.SaveCode)) return;
            try
            {
                var k = await KeyFor(S.SaveCode);
                var r = await Vault.Get(k.Id);
                if (r.Status == 404) { await Push(); return; }
                if (r.Status != 200 || r.Body == null) return;
                var updated = Store.Num(r.Body, "updated");
                if (updated > S.ChangedAt && updated != S.SyncAt)
                {
                    var data = Store.Str(r.Body, "data");
                    ApplyRemote(await Task.Run(() => Vault.Unseal(data, k)), updated);
                }
                else if (S.ChangedAt > updated) await Push();
                else { S.SyncAt = updated; Store.Save(); }
            }
            catch { }
        }

        async Task Push()
        {
            if (string.IsNullOrEmpty(S.SaveCode)) return;
            try
            {
                var k = await KeyFor(S.SaveCode);
                var updated = S.ChangedAt != 0 ? S.ChangedAt : NowMs();
                var snap = Snapshot();
                var sealedData = await Task.Run(() => Vault.Seal(snap, k));
                var r = await Vault.Put(k.Id, sealedData, updated);
                if (r.Status == 409 && r.Body != null)
                {
                    var data = Store.Str(r.Body, "data");
                    ApplyRemote(await Task.Run(() => Vault.Unseal(data, k)), Store.Num(r.Body, "updated"));
                }
                else if (r.Status == 200) { S.SyncAt = updated; Store.Remote = snap; Store.Save(); }
            }
            catch { }
        }

        async Task<Vault.Reply> GetVault(Vault.Key k)
        {
            var r = await Vault.Get(k.Id);
            if (r.Status == 0) throw new Exception("Couldn't reach your save. Check your internet and try again.");
            return r;
        }

        async Task LoadSave(string name, string pass)
        {
            name = (name ?? "").Trim();
            var isCode = string.IsNullOrEmpty(pass) && Vault.LooksLikeCode(name);
            if (!isCode && (name.Length == 0 || string.IsNullOrEmpty(pass))) throw new Exception("Type your save name and password.");
            var k = await KeyFor(isCode ? name.ToUpperInvariant() : Vault.Secret(name, pass));
            var r = await GetVault(k);
            if (r.Status == 404) throw new Exception("No save with that name and password. Check them and try again.");
            if (r.Status != 200 || r.Body == null) throw new Exception("Couldn't reach your save. Try again in a moment.");
            Dictionary<string, object> d;
            var data = Store.Str(r.Body, "data");
            try { d = await Task.Run(() => Vault.Unseal(data, k)); } catch { throw new Exception("That didn't unlock the save. Check your password."); }
            S.SaveCode = k.Code; S.SaveName = isCode ? "" : name;
            ApplyRemote(d, Store.Num(r.Body, "updated"), withTabs: true);
        }

        async Task MakeSave(string name, string pass)
        {
            name = (name ?? "").Trim();
            if (name.Length < 3) throw new Exception("Use at least 3 letters for the save name.");
            if ((pass ?? "").Length < 6) throw new Exception("Use at least 6 characters for the password.");
            var k = await KeyFor(Vault.Secret(name, pass));
            var r = await GetVault(k);
            if (r.Status == 200)
            {
                if (MessageBox.Show(this, "You already have a save called \"" + name + "\". Load it on this computer?", "Wick", MessageBoxButton.YesNo) == MessageBoxResult.Yes) { await LoadSave(name, pass); return; }
                throw new Exception("Pick a different save name or password.");
            }
            S.SaveCode = k.Code; S.SaveName = name; S.ChangedAt = NowMs(); Store.Save();
            await Push();
        }

        // ================= Toolbar that tucks away, toasts, horizontal swipe =================
        void HomeTab() { if (cur == null || cur.Url.Length > 0) NewTab(); }

        void SetBars(bool show)
        {
            if (toolbar == null || full) return;
            if (!show && (addr.IsKeyboardFocusWithin || findBar.Visibility == Visibility.Visible || cur == null || cur.Url.Length == 0 || readerLayer.Visibility == Visibility.Visible)) return;
            if (show == barsShown) return;
            barsShown = show;
            // The page is a separate window (WebView2), so resizing it every frame is slow and jerky.
            // Fade the toolbar, and change its size only once: before showing, after hiding.
            var d = TimeSpan.FromMilliseconds(140);
            toolbar.BeginAnimation(HeightProperty, null);
            toolbar.BeginAnimation(MarginProperty, null);
            if (show)
            {
                toolbar.Height = 46; toolbar.Margin = new Thickness(8, 2, 8, 8);
                toolbar.BeginAnimation(OpacityProperty, new DoubleAnimation(1, d) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
            }
            else
            {
                var fade = new DoubleAnimation(0, d);
                fade.Completed += (s, e) => { if (!barsShown) { toolbar.Height = 0; toolbar.Margin = new Thickness(8, 0, 8, 2); } };
                toolbar.BeginAnimation(OpacityProperty, fade);
            }
            toolbar.IsHitTestVisible = show;
        }

        void Toast(string text)
        {
            var b = new Border { Background = Theme.B("#E61D1F23"), CornerRadius = new CornerRadius(18), Padding = new Thickness(16, 8, 16, 8), Child = new TextBlock { Text = text, Foreground = Brushes.White, FontSize = 13 } };
            b.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            toast.IsOpen = false;
            toast.Child = b; toast.Width = b.DesiredSize.Width; toast.Height = b.DesiredSize.Height;
            toast.IsOpen = true;
            toastTimer.Stop(); toastTimer.Start();
        }

        /// Touchpad two-finger swipe (horizontal wheel) over the toolbar or tabs switches tabs.
        IntPtr WndProc(IntPtr hwnd, int msg, IntPtr w, IntPtr l, ref bool handled)
        {
            const int WM_MOUSEHWHEEL = 0x020E;
            if (msg == WM_MOUSEHWHEEL && (toolbar.IsMouseOver || tabScroll.IsMouseOver))
            {
                wheelH += (short)((long)w >> 16);
                if (Math.Abs(wheelH) >= 120) { SwitchTab(wheelH > 0 ? 1 : -1); wheelH = 0; }
                handled = true;
            }
            return IntPtr.Zero;
        }

        /// Commands from the taskbar jump list (or from opening Atlas again while it's running).
        public void HandleCommand(string m)
        {
            if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
            Activate();
            if (m == "new") NewTab();
            else if (m == "private") NewTab(priv: true);
            else if (IsWeb(m)) NewTab(m);
        }

        // ================= Ad block lists =================
        bool filtersBusy;
        async Task UpdateFilters(bool manual)
        {
            if (filtersBusy) return;
            filtersBusy = true;
            string err;
            try { err = await Filters.Update(); } catch (Exception ex) { err = ex.Message; }
            filtersBusy = false;
            if (manual) Toast(err ?? "Block lists updated: " + Filters.Count.ToString("N0") + " rules");
        }

        // ================= Dark websites =================
        async void SetDarkSites(bool on)
        {
            S.DarkSites = on; Store.Save();
            Toast(on ? "Dark websites on" : "Dark websites off");
            foreach (var t in tabs.ToList())
            {
                var c = t.View?.CoreWebView2;
                if (c == null) continue;
                try
                {
                    if (on && t.DarkId == null)
                    {
                        t.DarkId = await c.AddScriptToExecuteOnDocumentCreatedAsync(Scripts.DarkMode);
                        _ = c.ExecuteScriptAsync(Scripts.DarkMode);
                    }
                    else if (!on && t.DarkId != null)
                    {
                        c.RemoveScriptToExecuteOnDocumentCreated(t.DarkId);
                        t.DarkId = null;
                        _ = c.ExecuteScriptAsync("(function(){var s=document.getElementById('__atlas_dark');if(s)s.remove();window.__atlasDark=false;})()");
                    }
                }
                catch { }
            }
        }

        // ================= Reader view =================
        void BuildReader()
        {
            readerLayer = new Grid { Visibility = Visibility.Collapsed, Margin = new Thickness(8, 0, 8, 8) };
            readerLayer.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            readerLayer.RowDefinitions.Add(new RowDefinition());
        }

        async Task ToggleReader()
        {
            if (readerLayer.Visibility == Visibility.Visible) { CloseReader(); return; }
            var c = cur?.View?.CoreWebView2;
            if (c == null || !IsWeb(cur.Url)) { Toast("Open an article to use reader view"); return; }
            string json;
            try { json = await c.ExecuteScriptAsync(Scripts.ExtractArticle); } catch { return; }
            var d = Vault.Json.DeserializeObject(json ?? "null") as Dictionary<string, object>;
            var html = Store.Str(d, "html");
            if (html.Length == 0) { Toast("Reader view isn't available on this page"); return; }
            if (html.Length > 1500000) html = html.Substring(0, 1500000);
            readerArticle = new[] { Store.Str(d, "title"), Store.Str(d, "byline"), html, cur.Url };
            if (readerView == null)
            {
                var rv = new WebView2 { DefaultBackgroundColor = System.Drawing.Color.White };
                Grid.SetRow(rv, 1);
                readerLayer.Children.Add(rv);
                readerView = rv;
                try { await rv.EnsureCoreWebView2Async(await Env()); }
                catch { readerLayer.Children.Remove(rv); readerView = null; return; }
                var rc = rv.CoreWebView2;
                rc.Settings.IsStatusBarEnabled = true;
                rc.NavigationStarting += (s, e) =>
                {
                    var u = e.Uri ?? "";
                    if (!IsWeb(u)) return;
                    e.Cancel = true;
                    var t = cur;
                    CloseReader();
                    if (t != null) Load(t, u);
                };
                rc.NewWindowRequested += (s, e) => { e.Handled = true; if (IsWeb(e.Uri)) NewTab(e.Uri, focus: false); };
            }
            if (cur?.View != null) cur.View.Visibility = Visibility.Collapsed;
            readerLayer.Visibility = Visibility.Visible;
            RenderReader();
        }

        void RenderReader()
        {
            if (readerArticle == null) return;
            // The little bar: themes, fonts, text size and Exit.
            var oldBar = readerLayer.Children.OfType<Border>().FirstOrDefault();
            if (oldBar != null) readerLayer.Children.Remove(oldBar);
            var bar = new DockPanel { LastChildFill = false };
            var exit = TextButton("Exit reader", CloseReader, glass: false); exit.MinHeight = 32;
            DockPanel.SetDock(exit, Dock.Right); bar.Children.Add(exit);
            var left = new StackPanel { Orientation = Orientation.Horizontal };
            var ttl = Label("Reader", 13.5, bold: true); ttl.VerticalAlignment = VerticalAlignment.Center; ttl.Margin = new Thickness(8, 0, 12, 0);
            left.Children.Add(ttl);
            for (int i = 0; i < Scripts.ReaderThemes.Length; i++)
            {
                var k = i;
                var th = Scripts.ReaderThemes[i];
                var dot = new Button { Style = Res<Style>("Btn"), Width = 24, Height = 24, MinWidth = 0, MinHeight = 0, Margin = new Thickness(3, 0, 3, 0), Tag = "12", Background = Theme.B(th[1]), BorderThickness = new Thickness(S.ReaderTheme == i ? 2 : 1), BorderBrush = Theme.B(S.ReaderTheme == i ? "#2F6BFF" : "#33000000"), ToolTip = th[0] };
                dot.Click += (s, e) => { S.ReaderTheme = k; Store.Save(); RenderReader(); };
                left.Children.Add(dot);
            }
            left.Children.Add(new Border { Width = 12 });
            for (int i = 0; i < Scripts.ReaderFonts.Length; i++)
            {
                var k = i;
                var f = new Button { Content = Scripts.ReaderFonts[i][0], Style = Res<Style>(S.ReaderFont == i ? "Primary" : "Btn"), MinHeight = 28, Padding = new Thickness(10, 0, 10, 0), Margin = new Thickness(2, 0, 2, 0), FontSize = 12.5 };
                f.Click += (s, e) => { S.ReaderFont = k; Store.Save(); RenderReader(); };
                left.Children.Add(f);
            }
            left.Children.Add(new Border { Width = 12 });
            var smaller = IconButton("", () => { S.ReaderSize = Math.Max(.7, S.ReaderSize - .1); Store.Save(); RenderReader(); }, "Smaller text");
            var bigger = IconButton("", () => { S.ReaderSize = Math.Min(1.8, S.ReaderSize + .1); Store.Save(); RenderReader(); }, "Bigger text");
            left.Children.Add(smaller); left.Children.Add(bigger);
            bar.Children.Add(left);
            var box = GlassBox(bar, 14);
            box.Padding = new Thickness(6); box.Margin = new Thickness(0, 0, 0, 8);
            readerLayer.Children.Add(box);

            var theme = Scripts.ReaderThemes[Math.Max(0, Math.Min(S.ReaderTheme, Scripts.ReaderThemes.Length - 1))];
            var page = Scripts.ReaderPage(readerArticle[0], readerArticle[1], readerArticle[2], S.ReaderSize, S.ReaderTheme, S.ReaderFont);
            // Pictures and links inside the article are relative to the original page.
            page = page.Replace("<head>", "<head><base href=\"" + readerArticle[3].Replace("&", "&amp;").Replace("\"", "&quot;") + "\">");
            if (readerView?.CoreWebView2 != null)
            {
                var col = Theme.C(theme[1]);
                readerView.DefaultBackgroundColor = System.Drawing.Color.FromArgb(255, col.R, col.G, col.B);
                try { readerView.CoreWebView2.NavigateToString(page); } catch { }
            }
        }

        void CloseReader()
        {
            if (readerLayer == null || readerLayer.Visibility != Visibility.Visible) return;
            readerLayer.Visibility = Visibility.Collapsed;
            if (cur?.View != null && cur.Url.Length > 0 && setupLayer.Visibility != Visibility.Visible) cur.View.Visibility = Visibility.Visible;
        }

        // ================= Downloads =================
        sealed class Dl { public CoreWebView2DownloadOperation Op; public string Name, FilePath; public bool Done, Failed; public long Bytes, Total; }
        readonly List<Dl> downloads = new List<Dl>();
        Popup dlPop;
        StackPanel dlList;
        DateTime dlDrawn;

        void TrackDownload(CoreWebView2DownloadOperation op, string path)
        {
            var d = new Dl { Op = op, FilePath = path, Name = Path.GetFileName(path), Total = (long)(op.TotalBytesToReceive ?? 0) };
            downloads.Insert(0, d);
            downloadsBtn.Visibility = Visibility.Visible;
            Toast("Downloading " + d.Name);
            op.BytesReceivedChanged += (s, e) =>
            {
                d.Bytes = op.BytesReceived; d.Total = (long)(op.TotalBytesToReceive ?? 0);
                if ((DateTime.UtcNow - dlDrawn).TotalMilliseconds > 250) DrawDownloads();
            };
            op.StateChanged += (s, e) =>
            {
                if (op.State == CoreWebView2DownloadState.Completed)
                {
                    d.Done = true; d.FilePath = op.ResultFilePath; d.Name = Path.GetFileName(d.FilePath);
                    try { d.Bytes = d.Total = new FileInfo(d.FilePath).Length; } catch { }
                    Toast("Downloaded " + d.Name);
                }
                else if (op.State == CoreWebView2DownloadState.Interrupted) d.Failed = true;
                DrawDownloads();
            };
            DrawDownloads();
        }

        static string FmtSize(long b) => b >= 1L << 30 ? (b / (double)(1L << 30)).ToString("0.0") + " GB" : b >= 1L << 20 ? (b / (double)(1L << 20)).ToString("0.0") + " MB" : b >= 1024 ? (b / 1024) + " KB" : b + " B";

        void DrawDownloads()
        {
            dlDrawn = DateTime.UtcNow;
            var active = downloads.Where(x => !x.Done && !x.Failed).ToList();
            long bytes = active.Sum(x => x.Bytes), total = active.Sum(x => x.Total);
            downloadsBtn.ToolTip = active.Count > 0 ? "Downloading " + active.Count + (active.Count == 1 ? " file" : " files") + (total > 0 ? " · " + (bytes * 100 / total) + "%" : "") : "Downloads (Ctrl+J)";
            if (downloadsBtn.Content is TextBlock g) { if (active.Count > 0) g.SetResourceReference(TextBlock.ForegroundProperty, "Accent"); else g.ClearValue(TextBlock.ForegroundProperty); }
            if (dlPop != null && dlPop.IsOpen) FillDownloads();
        }

        static string DownloadsFolder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");

        void ShowDownloads()
        {
            SetBars(true);
            downloadsBtn.Visibility = Visibility.Visible;
            if (dlPop == null)
            {
                dlList = new StackPanel();
                var box = new Border { CornerRadius = new CornerRadius(14), Padding = new Thickness(10), Background = Theme.B("#F7F9FAFC"), BorderBrush = Theme.B("#14000000"), BorderThickness = new Thickness(1), Width = 400, Margin = new Thickness(0, 6, 0, 0), Child = dlList };
                TextElement_SetDark(box);
                dlPop = new Popup { AllowsTransparency = true, StaysOpen = false, Placement = PlacementMode.Bottom, Child = box };
            }
            dlPop.PlacementTarget = downloadsBtn;
            dlPop.HorizontalOffset = -360;
            FillDownloads();
            dlPop.IsOpen = true;
        }

        Button SmallBtn(string text, Action a)
        {
            var b = new Button { Content = text, Style = Res<Style>("Btn"), Foreground = Theme.B("#2F6BFF"), MinHeight = 26, Padding = new Thickness(8, 0, 8, 0), FontSize = 12.5 };
            b.Click += (s, e) => a();
            return b;
        }

        void FillDownloads()
        {
            dlList.Children.Clear();
            var head = new DockPanel { Margin = new Thickness(6, 2, 0, 6) };
            var clear = SmallBtn("Clear list", () => { downloads.RemoveAll(x => x.Done || x.Failed); FillDownloads(); DrawDownloads(); });
            DockPanel.SetDock(clear, Dock.Right); head.Children.Add(clear);
            head.Children.Add(new TextBlock { Text = "Downloads", FontSize = 15, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center });
            dlList.Children.Add(head);
            if (downloads.Count == 0) dlList.Children.Add(new TextBlock { Text = "Files you download show up here.", Foreground = Theme.B("#5D636B"), Margin = new Thickness(6, 4, 6, 10) });
            foreach (var d in downloads.Take(12))
            {
                var row = new StackPanel { Margin = new Thickness(6, 6, 6, 8) };
                row.Children.Add(new TextBlock { Text = d.Name, FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis });
                var status = d.Done ? "Done · " + FmtSize(d.Bytes) : d.Failed ? "Stopped" : FmtSize(d.Bytes) + (d.Total > 0 ? " of " + FmtSize(d.Total) : "");
                row.Children.Add(new TextBlock { Text = status, FontSize = 12, Foreground = Theme.B("#5D636B"), Margin = new Thickness(0, 2, 0, 2) });
                if (!d.Done && !d.Failed)
                    row.Children.Add(new ProgressBar { Height = 4, Maximum = 1, Value = d.Total > 0 ? d.Bytes / (double)d.Total : 0, IsIndeterminate = d.Total <= 0, Foreground = Theme.B("#2F6BFF"), Background = Theme.B("#1A000000"), BorderThickness = new Thickness(0), Margin = new Thickness(0, 2, 0, 4) });
                var acts = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(-8, 0, 0, 0) };
                var dd = d;
                if (d.Done)
                {
                    acts.Children.Add(SmallBtn("Open", () => { try { Process.Start(new ProcessStartInfo(dd.FilePath) { UseShellExecute = true }); } catch { Toast("That file couldn't be opened"); } }));
                    acts.Children.Add(SmallBtn("Show in folder", () => { try { Process.Start("explorer.exe", "/select,\"" + dd.FilePath + "\""); } catch { } }));
                }
                else if (!d.Failed) acts.Children.Add(SmallBtn("Cancel", () => { try { dd.Op.Cancel(); } catch { } }));
                acts.Children.Add(SmallBtn("Remove", () => { if (!dd.Done && !dd.Failed) try { dd.Op.Cancel(); } catch { } downloads.Remove(dd); FillDownloads(); DrawDownloads(); }));
                row.Children.Add(acts);
                dlList.Children.Add(new Border { Height = 1, Background = Theme.B("#14000000") });
                dlList.Children.Add(row);
            }
            dlList.Children.Add(new Border { Height = 1, Background = Theme.B("#14000000") });
            var folder = SmallBtn("Open Downloads folder", () => { try { Process.Start("explorer.exe", "\"" + DownloadsFolder + "\""); } catch { } });
            folder.HorizontalAlignment = HorizontalAlignment.Left; folder.Margin = new Thickness(0, 6, 0, 0);
            dlList.Children.Add(folder);
        }

        // ================= History =================
        string histQuery = "";
        StackPanel histList;

        void ShowHistory()
        {
            HomeTab();
            settingsPanel.Visibility = Visibility.Collapsed;
            if (readingPanel != null) readingPanel.Visibility = Visibility.Collapsed;
            historyPanel.Visibility = Visibility.Visible;
            var p = (StackPanel)historyPanel.Child;
            p.Children.Clear();
            var head = new DockPanel { Margin = new Thickness(0, 0, 0, 10) };
            var close = TextButton("Close", () => historyPanel.Visibility = Visibility.Collapsed, glass: false); close.MinHeight = 32;
            var clear = TextButton("Clear history", () =>
            {
                if (MessageBox.Show(this, "Clear your browsing history on this computer?", "Wick", MessageBoxButton.OKCancel) != MessageBoxResult.OK) return;
                S.Hist.Clear(); Store.Save(); FillHistory();
            }, glass: false); clear.MinHeight = 32;
            DockPanel.SetDock(close, Dock.Right); DockPanel.SetDock(clear, Dock.Right);
            head.Children.Add(close); head.Children.Add(clear);
            var t = Label("History", 20, bold: true); t.VerticalAlignment = VerticalAlignment.Center;
            head.Children.Add(t);
            p.Children.Add(head);
            var q = new TextBox { Style = Res<Style>("Field"), Text = histQuery };
            p.Children.Add(FieldBox(Placeholder(q, "Search: try \"recipe tuesday\" or \"yesterday\"")));
            histList = new StackPanel();
            p.Children.Add(histList);
            q.TextChanged += (s, e) => { histQuery = q.Text; FillHistory(); };
            FillHistory();
            historyPanel.BringIntoView();
            Dispatcher.BeginInvoke(new Action(() => q.Focus()), DispatcherPriority.Input);
        }

        static readonly string[] Filler = { "that", "the", "a", "site", "page", "from", "on", "last", "this", "i", "visited", "saw", "was", "in" };

        /// Splits a history search into a day filter ("tuesday", "yesterday", "this week") and the words to match.
        static (Func<DateTime, bool> day, List<string> words) ParseHistoryQuery(string q)
        {
            var words = q.ToLowerInvariant().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries).ToList();
            Func<DateTime, bool> day = null;
            var today = DateTime.Today;
            foreach (var w in words.ToList())
            {
                Func<DateTime, bool> f = null;
                if (w == "today") f = d => d == today;
                else if (w == "yesterday") f = d => d == today.AddDays(-1);
                else if (w == "week") f = d => d > today.AddDays(-7);
                else
                    for (int i = 0; i < 7; i++)
                    {
                        var dow = (DayOfWeek)i;
                        var name = dow.ToString().ToLowerInvariant();
                        if (w.Length >= 3 && name.StartsWith(w))
                        {
                            var target = today;
                            while (target.DayOfWeek != dow) target = target.AddDays(-1);
                            f = d => d == target;
                            break;
                        }
                    }
                if (f != null) { day = f; words.Remove(w); }
            }
            if (day != null) words.RemoveAll(w => Filler.Contains(w));
            return (day, words);
        }

        static string DayTitle(DateTime d)
        {
            var days = (DateTime.Today - d.Date).Days;
            return days == 0 ? "Today" : days == 1 ? "Yesterday" : days < 7 ? d.ToString("dddd") : d.ToString("dddd, MMMM d");
        }

        void FillHistory()
        {
            histList.Children.Clear();
            var (day, words) = ParseHistoryQuery(histQuery);
            string lastDay = null;
            var shown = 0;
            foreach (var h in S.Hist.ToList())
            {
                var when = Visited(h);
                if (day != null && (when == null || !day(when.Value.Date))) continue;
                var text = (h[0] + " " + h[1]).ToLowerInvariant();
                if (words.Any(w => !text.Contains(w))) continue;
                var title = when == null ? "Earlier" : DayTitle(when.Value);
                if (title != lastDay)
                {
                    lastDay = title;
                    var hd = Label(title, 12.5, dim: true, bold: true); hd.Margin = new Thickness(4, 12, 0, 4);
                    histList.Children.Add(hd);
                }
                var g = new Grid { Margin = new Thickness(0, 1, 0, 1) };
                g.ColumnDefinitions.Add(new ColumnDefinition());
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var sp = new StackPanel { Margin = new Thickness(8, 6, 8, 6) };
                var tt = Label(h[1].Length > 0 ? h[1] : Host(h[0]), 13.5); tt.TextWrapping = TextWrapping.NoWrap; tt.TextTrimming = TextTrimming.CharacterEllipsis;
                var sub = Label(Host(h[0]) + (when != null ? " · " + when.Value.ToString("h:mm tt") : ""), 12, dim: true); sub.TextWrapping = TextWrapping.NoWrap;
                sp.Children.Add(tt); sp.Children.Add(sub);
                g.Children.Add(sp);
                var entry = h;
                var x = new Button { Content = Glyph("", 9), Style = Res<Style>("Btn"), Width = 28, Height = 28, MinWidth = 0, MinHeight = 0, Padding = new Thickness(0), Tag = "8", ToolTip = "Remove from history" };
                x.Click += (s, e) => { S.Hist.Remove(entry); Store.Save(); FillHistory(); };
                Grid.SetColumn(x, 1); g.Children.Add(x);
                var row = new Border { Child = g, CornerRadius = new CornerRadius(10), Cursor = Cursors.Hand, Background = Brushes.Transparent, ToolTip = h[0] };
                row.MouseEnter += (s, e) => row.SetResourceReference(Border.BackgroundProperty, "Hover");
                row.MouseLeave += (s, e) => row.Background = Brushes.Transparent;
                row.MouseLeftButtonUp += (s, e) => { if (!(e.OriginalSource is DependencyObject d && IsInside(d, x))) { historyPanel.Visibility = Visibility.Collapsed; Go(entry[0]); } };
                histList.Children.Add(row);
                if (++shown >= 300) break;
            }
            if (shown == 0) { var n = Label(S.Hist.Count == 0 ? "Sites you visit show up here." : "Nothing found.", 13, dim: true); n.Margin = new Thickness(4, 8, 0, 8); histList.Children.Add(n); }
        }

        // ================= Tab groups =================
        static string GroupName(string g) => g.Length == 0 ? "Tabs" : g;

        void ShowGroupMenu(UIElement anchor)
        {
            var m = new ContextMenu { PlacementTarget = anchor };
            foreach (var g in new[] { "" }.Concat(S.Groups).ToList())
            {
                var key = g;
                var n = tabs.Count(t => t.Group == g);
                var i = new MenuItem { Header = GroupName(g), IsCheckable = true, IsChecked = S.Group == g, InputGestureText = n + (n == 1 ? " tab" : " tabs") };
                i.Click += (s, e) => SwitchGroup(key);
                m.Items.Add(i);
            }
            m.Items.Add(new Separator());
            var add = new MenuItem { Header = "New group…" };
            add.Click += (s, e) =>
            {
                var name = Ask("New tab group", "");
                if (name == null) return;
                if (!S.Groups.Contains(name)) S.Groups.Add(name);
                SwitchGroup(name);
            };
            m.Items.Add(add);
            if (S.Group.Length > 0)
            {
                var old = S.Group;
                var ren = new MenuItem { Header = "Rename “" + old + "”…" };
                ren.Click += (s, e) =>
                {
                    var name = Ask("Rename tab group", old);
                    if (name == null || name == old || S.Groups.Contains(name)) return;
                    foreach (var t in tabs) if (t.Group == old) t.Group = name;
                    S.Groups[S.Groups.IndexOf(old)] = name;
                    S.Group = name;
                    RenderTabs(); SaveSession(); Changed();
                };
                m.Items.Add(ren);
                var del = new MenuItem { Header = "Delete “" + old + "”" };
                del.Click += (s, e) =>
                {
                    var n = tabs.Count(t => t.Group == old);
                    var close = false;
                    if (n > 0)
                    {
                        var r = MessageBox.Show(this, "Close the " + n + (n == 1 ? " tab" : " tabs") + " in “" + old + "” too?\n\nChoose No to move them to your main tabs.", "Wick", MessageBoxButton.YesNoCancel);
                        if (r == MessageBoxResult.Cancel) return;
                        close = r == MessageBoxResult.Yes;
                    }
                    foreach (var t in tabs.Where(x => x.Group == old).ToList())
                    {
                        if (close) { tabs.Remove(t); DisposeView(t); if (cur == t) cur = null; }
                        else t.Group = "";
                    }
                    S.Groups.Remove(old);
                    SwitchGroup("");
                    Changed();
                };
                m.Items.Add(del);
            }
            m.IsOpen = true;
        }

        void SwitchGroup(string g)
        {
            if (g.Length > 0 && !S.Groups.Contains(g)) g = "";
            S.Group = g; Store.Save();
            var last = tabs.LastOrDefault(t => t.Group == g);
            if (last != null) Select(last); else NewTab();
            RenderTabs(); SaveSession();
            Toast(GroupName(g));
        }

        void TabMenu(Tab t, UIElement anchor)
        {
            var m = new ContextMenu { PlacementTarget = anchor };
            void Add(ItemsControl parent, string h, Action a) { var i = new MenuItem { Header = h }; i.Click += (s, e) => a(); parent.Items.Add(i); }
            Add(m, "Duplicate", () => { if (IsWeb(t.Url)) NewTab(t.Url, priv: t.Priv); });
            if (!t.Priv)
            {
                var move = new MenuItem { Header = "Move to group" };
                foreach (var g in new[] { "" }.Concat(S.Groups).Where(g => g != t.Group).ToList()) { var key = g; Add(move, GroupName(g), () => MoveToGroup(t, key)); }
                if (move.Items.Count > 0) move.Items.Add(new Separator());
                Add(move, "New group…", () => { var name = Ask("New tab group", ""); if (name == null) return; if (!S.Groups.Contains(name)) S.Groups.Add(name); MoveToGroup(t, name); });
                m.Items.Add(move);
            }
            m.Items.Add(new Separator());
            Add(m, "Close other tabs", () => { foreach (var x in Visible().Where(x => x != t)) CloseTab(x); });
            Add(m, "Close tab", () => CloseTabAnimated(t));
            m.IsOpen = true;
        }

        void MoveToGroup(Tab t, string g)
        {
            t.Group = g;
            if (t == cur) { var vis = Visible(); if (vis.Count > 0) Select(vis.Last()); else { cur = null; NewTab(); } }
            RenderTabs(); SaveSession(); Changed();
            Toast("Moved to " + GroupName(g));
        }

        /// A tiny "type a name" box.
        string Ask(string title, string initial)
        {
            var w = new Window { Title = title, Owner = this, SizeToContent = SizeToContent.WidthAndHeight, ResizeMode = ResizeMode.NoResize, WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false, FontFamily = FontFamily, Background = Theme.B("#F7F9FA") };
            var box = new TextBox { Text = initial, Width = 300, FontSize = 14, Padding = new Thickness(6, 5, 6, 5), Margin = new Thickness(0, 10, 0, 14), MaxLength = 40 };
            string result = null;
            var ok = new Button { Content = "OK", IsDefault = true, Width = 84, Height = 30, Margin = new Thickness(0, 0, 8, 0) };
            var cancel = new Button { Content = "Cancel", IsCancel = true, Width = 84, Height = 30 };
            ok.Click += (s, e) => { result = box.Text.Trim(); w.DialogResult = true; };
            var btns = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            btns.Children.Add(ok); btns.Children.Add(cancel);
            var sp = new StackPanel { Margin = new Thickness(18) };
            sp.Children.Add(new TextBlock { Text = "Name", FontWeight = FontWeights.SemiBold });
            sp.Children.Add(box); sp.Children.Add(btns);
            w.Content = sp;
            w.Loaded += (s, e) => { box.Focus(); box.SelectAll(); };
            w.ShowDialog();
            return string.IsNullOrEmpty(result) ? null : result;
        }

        // ================= Link preview =================
        void ShowPreview(string url, bool priv)
        {
            var w = new Window
            {
                Owner = this, Title = Host(url), WindowStyle = WindowStyle.ToolWindow, ShowInTaskbar = false, WindowStartupLocation = WindowStartupLocation.CenterOwner,
                Width = Math.Max(480, ActualWidth * .62), Height = Math.Max(420, ActualHeight * .74), Background = Theme.B("#F7F9FA"), FontFamily = FontFamily
            };
            var g = new Grid();
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            g.RowDefinitions.Add(new RowDefinition());
            var head = new DockPanel { Margin = new Thickness(10, 6, 6, 6), LastChildFill = true };
            var open = SmallBtn("Open in new tab", () => { NewTab(url, priv: priv); w.Close(); });
            var bg = SmallBtn("Open in background", () => { NewTab(url, priv: priv, focus: false); w.Close(); });
            DockPanel.SetDock(open, Dock.Right); DockPanel.SetDock(bg, Dock.Right);
            head.Children.Add(open); head.Children.Add(bg);
            head.Children.Add(new TextBlock { Text = url, Foreground = Theme.B("#5D636B"), VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis });
            g.Children.Add(head);
            var wv = new WebView2 { DefaultBackgroundColor = System.Drawing.Color.White };
            Grid.SetRow(wv, 1);
            g.Children.Add(wv);
            w.Content = g;
            w.PreviewKeyDown += (s, e) => { if (e.Key == Key.Escape) w.Close(); };
            var closing = false;
            w.Closing += (s, e) => closing = true;
            w.Deactivated += (s, e) => { if (!closing) w.Close(); };
            w.Closed += (s, e) => { try { wv.Dispose(); } catch { } };
            w.Show();
            _ = Start();
            async Task Start()
            {
                try
                {
                    var e = await Env();
                    if (priv)
                    {
                        var opt = e.CreateCoreWebView2ControllerOptions();
                        opt.IsInPrivateModeEnabled = true; opt.ProfileName = "private";
                        await wv.EnsureCoreWebView2Async(e, opt);
                    }
                    else await wv.EnsureCoreWebView2Async(e);
                    wv.CoreWebView2.NewWindowRequested += (s, a) => { a.Handled = true; if (IsWeb(a.Uri)) { NewTab(a.Uri, priv: priv); w.Close(); } };
                    wv.CoreWebView2.Navigate(url);
                }
                catch { }
            }
        }

        // ================= Updates =================
        async Task CheckUpdate()
        {
            await Task.Delay(5000);
            var mine = Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "";
            if (mine.Length < 7) return;
            try
            {
                var req = new HttpRequestMessage(HttpMethod.Get, "https://api.github.com/repos/Ninebolt-Studios/Wick-Browser/releases/tags/atlas-desktop");
                req.Headers.UserAgent.ParseAdd("Atlas");
                using (var res = await Http.SendAsync(req))
                {
                    var j = Vault.Json.DeserializeObject(await res.Content.ReadAsStringAsync()) as Dictionary<string, object>;
                    var latest = Store.Str(j, "target_commitish");
                    if (latest.Length >= 7 && !latest.StartsWith(mine.Substring(0, 7))) updateBtn.Visibility = Visibility.Visible;
                }
            }
            catch { }
        }
    }

    static class Ext
    {
        public static T With<T>(this T o, Action<T> a) { a(o); return o; }
    }
}

