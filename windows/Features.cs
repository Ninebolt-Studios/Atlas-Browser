using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace Atlas
{
    // Reading list, tab search, most visited sites and bookmark import.
    sealed partial class MainWindow
    {
        Border readingPanel;
        StackPanel mostPanel;
        WrapPanel mostTiles;
        readonly Popup tabSearchPop = new Popup { AllowsTransparency = true, Placement = PlacementMode.Bottom, StaysOpen = false, PopupAnimation = PopupAnimation.Fade };

        // ================= Reading list =================
        // Entries are [url, title, added (UTC ticks), "1" once read].
        void SaveForLater()
        {
            if (cur == null || cur.Priv || !IsWeb(cur.Url)) return;
            AddToReading(cur.Url, cur.Title);
            Toast("Saved to your reading list");
        }

        void AddToReading(string url, string title)
        {
            S.Reading.RemoveAll(r => r[0] == url);
            S.Reading.Insert(0, new[] { url, string.IsNullOrEmpty(title) ? Host(url) : title, DateTime.UtcNow.Ticks.ToString(), "" });
            if (S.Reading.Count > 200) S.Reading.RemoveRange(200, S.Reading.Count - 200);
            Changed();
            if (readingPanel != null && readingPanel.Visibility == Visibility.Visible) FillReading();
        }

        static bool IsRead(string[] r) => r.Length > 3 && r[3] == "1";

        void ShowReading()
        {
            HomeTab();
            settingsPanel.Visibility = Visibility.Collapsed;
            historyPanel.Visibility = Visibility.Collapsed;
            readingPanel.Visibility = Visibility.Visible;
            FillReading();
            readingPanel.BringIntoView();
        }

        void FillReading()
        {
            var p = (StackPanel)readingPanel.Child;
            p.Children.Clear();
            var head = new DockPanel { Margin = new Thickness(0, 0, 0, 10) };
            var close = TextButton("Close", () => readingPanel.Visibility = Visibility.Collapsed, glass: false); close.MinHeight = 32;
            DockPanel.SetDock(close, Dock.Right);
            head.Children.Add(close);
            var t = Label("Reading list", 20, bold: true); t.VerticalAlignment = VerticalAlignment.Center;
            head.Children.Add(t);
            p.Children.Add(head);
            if (S.Reading.Count == 0)
            {
                var n = Label("Nothing saved yet. On any page, click the reading list button next to the star to save it for later.", 13, dim: true);
                n.Margin = new Thickness(4, 4, 0, 8); n.TextWrapping = TextWrapping.Wrap;
                p.Children.Add(n);
                return;
            }
            foreach (var r in S.Reading.ToList())
            {
                var entry = r;
                var g = new Grid { Margin = new Thickness(0, 1, 0, 1) };
                g.ColumnDefinitions.Add(new ColumnDefinition());
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var sp = new StackPanel { Margin = new Thickness(8, 6, 8, 6), Opacity = IsRead(r) ? .6 : 1 };
                var tt = Label(r[1].Length > 0 ? r[1] : Host(r[0]), 13.5, bold: !IsRead(r)); tt.TextWrapping = TextWrapping.NoWrap; tt.TextTrimming = TextTrimming.CharacterEllipsis;
                var sub = Label(Host(r[0]) + (IsRead(r) ? " · read" : ""), 12, dim: true); sub.TextWrapping = TextWrapping.NoWrap;
                sp.Children.Add(tt); sp.Children.Add(sub);
                g.Children.Add(sp);
                var x = new Button { Content = Glyph("", 9), Style = Res<Style>("Btn"), Width = 28, Height = 28, MinWidth = 0, MinHeight = 0, Padding = new Thickness(0), Tag = "8", ToolTip = "Remove" };
                x.Click += (s, e) => { S.Reading.Remove(entry); Changed(); FillReading(); };
                Grid.SetColumn(x, 1); g.Children.Add(x);
                var row = new Border { Child = g, CornerRadius = new CornerRadius(10), Cursor = Cursors.Hand, Background = Brushes.Transparent, ToolTip = r[0] };
                row.MouseEnter += (s, e) => row.SetResourceReference(Border.BackgroundProperty, "Hover");
                row.MouseLeave += (s, e) => row.Background = Brushes.Transparent;
                row.MouseLeftButtonUp += (s, e) =>
                {
                    if (e.OriginalSource is DependencyObject d && IsInside(d, x)) return;
                    var i = S.Reading.IndexOf(entry);
                    if (i >= 0) { S.Reading[i] = new[] { entry[0], entry[1], entry.Length > 2 ? entry[2] : "", "1" }; Changed(); }
                    readingPanel.Visibility = Visibility.Collapsed;
                    Go(entry[0]);
                };
                p.Children.Add(row);
            }
        }

        // ================= Most visited =================
        void RenderMostVisited()
        {
            if (mostTiles == null) return;
            mostTiles.Children.Clear();
            var seen = new HashSet<string>(S.Favs.Select(f => Host(f[1])));
            var top = S.Hist.Where(h => IsWeb(h[0]) && Visits(h) >= 2).OrderByDescending(Visits).Where(h => seen.Add(Host(h[0]))).Take(6).ToList();
            foreach (var h in top)
            {
                var url = h[0];
                mostTiles.Children.Add(Tile(Host(url), url, Host(url), () => Go(url)));
            }
            mostPanel.Visibility = top.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        }

        // ================= Tab search =================
        void ShowTabSearch(UIElement anchor)
        {
            var list = new StackPanel();
            var box = new TextBox { FontSize = 14, Padding = new Thickness(10, 7, 10, 7), BorderThickness = new Thickness(1), BorderBrush = Theme.B("#22000000"), Background = Theme.B("#FFFFFFFF"), Foreground = Theme.B("#1D1F23") };
            var hint = new TextBlock { Text = "Search open tabs", Foreground = Theme.B("#8A9099"), FontSize = 14, Margin = new Thickness(12, 8, 0, 0), IsHitTestVisible = false };
            var field = new Grid(); field.Children.Add(box); field.Children.Add(hint);
            var scroll = new ScrollViewer { Content = list, MaxHeight = 420, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Margin = new Thickness(0, 6, 0, 0) };
            var col = new StackPanel(); col.Children.Add(field); col.Children.Add(scroll);
            var card = new Border { Width = 380, CornerRadius = new CornerRadius(14), Padding = new Thickness(8), Background = Theme.B("#F7F9FAFC"), BorderBrush = Theme.B("#14000000"), BorderThickness = new Thickness(1), Child = col, Margin = new Thickness(0, 6, 0, 0) };
            TextElement_SetDark(card);
            List<Tab> shown = new List<Tab>();
            var sel = 0;
            void Fill()
            {
                hint.Visibility = box.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
                var q = box.Text.Trim().ToLowerInvariant();
                shown = tabs.Where(t => !t.Closing && (q.Length == 0 || (t.Title + " " + t.Url).ToLowerInvariant().Contains(q))).ToList();
                if (sel >= shown.Count) sel = Math.Max(0, shown.Count - 1);
                list.Children.Clear();
                for (int i = 0; i < shown.Count; i++)
                {
                    var t = shown[i];
                    var g = new Grid { Margin = new Thickness(8, 6, 8, 6) };
                    g.ColumnDefinitions.Add(new ColumnDefinition());
                    g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    var title = new TextBlock { Text = t.Title.Length > 0 ? t.Title : t.Url.Length > 0 ? Host(t.Url) : "New Tab", FontSize = 13.5, TextTrimming = TextTrimming.CharacterEllipsis };
                    g.Children.Add(title);
                    var where = new TextBlock { Text = (t.Priv ? "Private" : GroupName(t.Group)) + (t == cur ? " · open" : ""), FontSize = 12, Foreground = Theme.B("#5D636B"), Margin = new Thickness(10, 0, 0, 0) };
                    Grid.SetColumn(where, 1); g.Children.Add(where);
                    var row = new Border { Child = g, CornerRadius = new CornerRadius(9), Cursor = Cursors.Hand, Background = i == sel ? Theme.B("#1AF08C00") : Brushes.Transparent, ToolTip = t.Url };
                    var tab = t;
                    row.MouseLeftButtonUp += (s, e) => Pick(tab);
                    list.Children.Add(row);
                }
                if (shown.Count == 0) list.Children.Add(new TextBlock { Text = "No tabs match.", Foreground = Theme.B("#5D636B"), Margin = new Thickness(10, 8, 0, 8) });
            }
            void Pick(Tab t)
            {
                tabSearchPop.IsOpen = false;
                if (t.Group != S.Group && !t.Priv) { S.Group = t.Group; Store.Save(); }
                Select(t);
                RenderAll();
            }
            box.TextChanged += (s, e) => { sel = 0; Fill(); };
            box.PreviewKeyDown += (s, e) =>
            {
                if (e.Key == Key.Down) { sel = Math.Min(shown.Count - 1, sel + 1); Fill(); e.Handled = true; }
                else if (e.Key == Key.Up) { sel = Math.Max(0, sel - 1); Fill(); e.Handled = true; }
                else if (e.Key == Key.Enter) { if (sel < shown.Count) Pick(shown[sel]); e.Handled = true; }
                else if (e.Key == Key.Escape) { tabSearchPop.IsOpen = false; e.Handled = true; }
            };
            Fill();
            tabSearchPop.Child = card;
            tabSearchPop.PlacementTarget = anchor;
            tabSearchPop.IsOpen = true;
            Dispatcher.BeginInvoke(new Action(() => box.Focus()), DispatcherPriority.Input);
        }

        // ================= Bookmark import =================
        static string ChromeBookmarks(string vendorPath) => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), vendorPath, "User Data", "Default", "Bookmarks");

        void ImportBookmarks(string from)
        {
            string file = from;
            if (from == null)
            {
                var dlg = new Microsoft.Win32.OpenFileDialog { Filter = "Bookmarks file|*.html;*.htm;Bookmarks|All files|*.*", Title = "Pick an exported bookmarks file" };
                if (dlg.ShowDialog(this) != true) return;
                file = dlg.FileName;
            }
            var found = new List<string[]>();
            try
            {
                var text = File.ReadAllText(file);
                if (text.TrimStart().StartsWith("{"))
                {
                    // Chrome and Edge keep bookmarks as JSON.
                    void Walk(object node)
                    {
                        if (node is Dictionary<string, object> d)
                        {
                            if (Store.Str(d, "type") == "url") found.Add(new[] { Store.Str(d, "name"), Store.Str(d, "url") });
                            foreach (var v in d.Values) Walk(v);
                        }
                        else if (node is System.Collections.IEnumerable list && !(node is string)) foreach (var v in list) Walk(v);
                    }
                    Walk(Vault.Json.DeserializeObject(text));
                }
                else
                    foreach (Match m in Regex.Matches(text, "<a\\s[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>", RegexOptions.IgnoreCase | RegexOptions.Singleline))
                        found.Add(new[] { System.Net.WebUtility.HtmlDecode(Regex.Replace(m.Groups[2].Value, "<[^>]+>", "")).Trim(), System.Net.WebUtility.HtmlDecode(m.Groups[1].Value) });
            }
            catch { MessageBox.Show(this, "That file couldn't be read.", "Wick"); return; }
            var have = new HashSet<string>(S.Favs.Select(f => f[1]));
            var added = 0;
            foreach (var b in found)
            {
                if (added >= 150) break;
                if (!IsWeb(b[1]) || !have.Add(b[1])) continue;
                var name = b[0].Length > 0 ? b[0] : Host(b[1]);
                S.Favs.Add(new[] { name.Length > 60 ? name.Substring(0, 60) : name, b[1] });
                added++;
            }
            if (added == 0) { MessageBox.Show(this, "No new bookmarks found there.", "Wick"); return; }
            Changed(); RenderFavs();
            MessageBox.Show(this, "Added " + added + " bookmark" + (added == 1 ? "" : "s") + " to your favorites.", "Wick");
        }

        UIElement ImportButtons()
        {
            var w = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right };
            void Add(string label, string file)
            {
                var b = TextButton(label, () => ImportBookmarks(file)); b.MinHeight = 34; b.Margin = new Thickness(2);
                w.Children.Add(b);
            }
            var chrome = ChromeBookmarks(Path.Combine("Google", "Chrome"));
            var edge = ChromeBookmarks(Path.Combine("Microsoft", "Edge"));
            if (File.Exists(chrome)) Add("From Chrome", chrome);
            if (File.Exists(edge)) Add("From Edge", edge);
            Add("From a file", null);
            return w;
        }
    }
}
