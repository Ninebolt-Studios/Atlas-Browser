using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows.Threading;

namespace Atlas
{
    /// Everything Atlas remembers, kept as one small JSON file in %LOCALAPPDATA%\Atlas.
    sealed class Settings
    {
        public string Engine { get; set; } = "ddg";
        public List<string[]> Favs { get; set; } = new List<string[]>
        {
            new[] { "Wikipedia", "https://en.wikipedia.org" }, new[] { "YouTube", "https://www.youtube.com" },
            new[] { "GitHub", "https://github.com" }, new[] { "Ninebolt", "https://ninebolt-studios.github.io/Ninebolt-Studios-Website/" }
        };
        public List<string[]> Hist { get; set; } = new List<string[]>();   // [url, title, last visit (UTC ticks), visits], newest first
        public List<string[]> Session { get; set; } = new List<string[]>(); // [url, title, group]
        public List<string> Groups { get; set; } = new List<string>();      // tab groups besides the main one ("")
        public List<string[]> Reading { get; set; } = new List<string[]>(); // reading list: [url, title, added (UTC ticks), "1" when read]
        public string Group { get; set; } = "";
        public bool DarkSites { get; set; }
        public bool AutoHideBar { get; set; } = true;
        public int ReaderTheme { get; set; }
        public int ReaderFont { get; set; }
        public double ReaderSize { get; set; } = 1;
        public bool BlockAds { get; set; } = true;
        public bool Restore { get; set; } = true;
        public string Accent { get; set; } = "orange";
        public double Zoom { get; set; } = 1;
        public string TabWidth { get; set; } = "m";
        public string Wp { get; set; } = "wick";
        public bool SetupDone { get; set; }
        public string SaveCode { get; set; } = "";
        public string SaveName { get; set; } = "";
        public long ChangedAt { get; set; }
        public long SyncAt { get; set; }
    }

    static class Store
    {
        public static readonly string Dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Atlas");
        static string FilePath => Path.Combine(Dir, "settings.json");
        static string RemotePath => Path.Combine(Dir, "remote.json");
        public static string PhotoPath => Path.Combine(Dir, "wallpaper.jpg");

        public static Settings S = new Settings();
        static DispatcherTimer timer;

        public static void Load()
        {
            Directory.CreateDirectory(Dir);
            try { if (File.Exists(FilePath)) S = Vault.Json.Deserialize<Settings>(File.ReadAllText(FilePath)) ?? new Settings(); }
            catch { S = new Settings(); }
            if (S.Favs == null) S.Favs = new List<string[]>();
            if (S.Hist == null) S.Hist = new List<string[]>();
            if (S.Session == null) S.Session = new List<string[]>();
            if (S.Groups == null) S.Groups = new List<string>();
            if (S.Reading == null) S.Reading = new List<string[]>();
            if (S.Group == null || !S.Groups.Contains(S.Group)) S.Group = "";
        }

        /// Writes a moment later, so a burst of changes costs one small write.
        public static void Save()
        {
            if (timer == null)
            {
                timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(700) };
                timer.Tick += (s, e) => { timer.Stop(); SaveNow(); };
            }
            timer.Stop(); timer.Start();
        }

        public static void SaveNow()
        {
            try
            {
                var tmp = FilePath + ".tmp";
                File.WriteAllText(tmp, Vault.Json.Serialize(S));
                if (File.Exists(FilePath)) File.Replace(tmp, FilePath, null); else File.Move(tmp, FilePath);
            }
            catch { }
        }

        public static Dictionary<string, object> Remote
        {
            get { try { return File.Exists(RemotePath) ? Vault.Json.DeserializeObject(File.ReadAllText(RemotePath)) as Dictionary<string, object> : null; } catch { return null; } }
            set { try { File.WriteAllText(RemotePath, Vault.Json.Serialize(value)); } catch { } }
        }

        public static void Reset()
        {
            try { File.Delete(FilePath); File.Delete(RemotePath); File.Delete(PhotoPath); } catch { }
            S = new Settings();
        }

        // Small helpers for the loosely typed JSON in saves.
        public static IEnumerable<Dictionary<string, object>> Objects(object list) =>
            (list as IEnumerable)?.OfType<Dictionary<string, object>>() ?? Enumerable.Empty<Dictionary<string, object>>();
        public static string Str(Dictionary<string, object> d, string k) => d != null && d.TryGetValue(k, out var v) && v is string s ? s : "";
        public static long Num(Dictionary<string, object> d, string k)
        {
            if (d == null || !d.TryGetValue(k, out var v) || v == null) return 0;
            try { return Convert.ToInt64(v); } catch { return 0; }
        }
    }
}
