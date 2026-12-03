using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Atlas
{
    /// EasyList + EasyPrivacy (the lists uBlock Origin uses), downloaded on this PC and refreshed weekly.
    /// Kept as small lookups: blocked domains, allowed domains, and per-site things to hide.
    static class Filters
    {
        static volatile HashSet<string> blocked = new HashSet<string>(), firstParty = new HashSet<string>(), allowed = new HashSet<string>();
        static volatile Dictionary<string, string> hide = new Dictionary<string, string>();
        static volatile string genericCss = "";
        public static int Count => blocked.Count + firstParty.Count + hide.Count;
        public static DateTime UpdatedAt => File.Exists(FilePath) ? File.GetLastWriteTimeUtc(FilePath) : DateTime.MinValue;
        public static bool Stale => DateTime.UtcNow - UpdatedAt > TimeSpan.FromDays(7);
        static string FilePath => Path.Combine(Store.Dir, "filters.txt");
        static readonly HttpClient Http = new HttpClient { Timeout = TimeSpan.FromSeconds(60) };

        static readonly string[][] Sources =
        {
            new[] { "https://easylist.to/easylist/easylist.txt", "https://easylist-downloads.adblockplus.org/easylist.txt" },
            new[] { "https://easylist.to/easylist/easyprivacy.txt", "https://easylist-downloads.adblockplus.org/easyprivacy.txt" }
        };

        public static void Load() { try { if (File.Exists(FilePath)) Read(File.ReadAllText(FilePath)); } catch { } }

        /// Downloads and converts the lists. Returns an error message, or null.
        public static async Task<string> Update()
        {
            var texts = new List<string>();
            foreach (var mirrors in Sources)
            {
                string got = null;
                foreach (var u in mirrors)
                {
                    try { var t = await Http.GetStringAsync(u); if (t.Contains("[Adblock")) { got = t; break; } } catch { }
                }
                if (got == null) return "Couldn't download the block lists.";
                texts.Add(got);
            }
            var output = await Task.Run(() => Convert(texts));
            if (output.Length == 0) return "The block lists were empty.";
            try { File.WriteAllText(FilePath, output); } catch { }
            Read(output);
            return null;
        }

        static readonly Regex DomainRule = new Regex(@"^\|\|([a-z0-9.-]+\.[a-z]{2,})\^?(\$(.*))?$", RegexOptions.Compiled);
        static readonly HashSet<string> TypeOpts = new HashSet<string> { "script", "image", "stylesheet", "xmlhttprequest", "subdocument", "media", "font", "ping", "other", "websocket", "object", "third-party", "3p" };
        static readonly HashSet<string> AllowOpts = new HashSet<string> { "document", "elemhide", "generichide", "third-party", "script", "image", "xmlhttprequest", "subdocument", "stylesheet" };

        static string Convert(List<string> texts)
        {
            var sb = new StringBuilder();
            var generic = new List<string>();
            var genericSeen = new HashSet<string>();
            var site = new Dictionary<string, List<string>>();
            foreach (var text in texts)
                foreach (var raw in text.Split('\n'))
                {
                    var line = raw.Trim();
                    if (line.Length == 0 || line[0] == '!' || line[0] == '[') continue;
                    var hash = line.IndexOf("##", StringComparison.Ordinal);
                    if (hash >= 0)
                    {
                        var sel = line.Substring(hash + 2);
                        if (!SafeSelector(sel)) continue;
                        if (hash == 0) { if (genericSeen.Add(sel)) generic.Add(sel); continue; }
                        foreach (var d in line.Substring(0, hash).Split(','))
                            if (!d.StartsWith("~") && !d.Contains("*")) { var k = d.ToLowerInvariant(); if (!site.TryGetValue(k, out var l)) site[k] = l = new List<string>(); l.Add(sel); }
                        continue;
                    }
                    if (line.Contains("#@#") || line.Contains("#?#") || line.Contains("#$#")) continue;
                    var allow = line.StartsWith("@@");
                    var m = DomainRule.Match(allow ? line.Substring(2) : line);
                    if (!m.Success) continue;
                    var domain = m.Groups[1].Value;
                    var opts = m.Groups[3].Value.Split(new[] { ',' }, StringSplitOptions.RemoveEmptyEntries);
                    if (allow) { if (opts.All(AllowOpts.Contains)) sb.Append("a ").Append(domain).Append('\n'); continue; }
                    if (opts.Length == 0) sb.Append("f ").Append(domain).Append('\n');
                    else if (opts.All(TypeOpts.Contains)) sb.Append("b ").Append(domain).Append('\n');
                }
            foreach (var kv in site) sb.Append("h ").Append(kv.Key).Append('\t').Append(string.Join(",", kv.Value)).Append('\n');
            foreach (var g in generic.Take(6000)) sb.Append("g ").Append(g).Append('\n');
            return sb.ToString();
        }

        static bool SafeSelector(string s) => s.Length > 0 && s.Length < 300 && !s.Contains(":-abp") && !s.Contains(":has") && !s.Contains(":contains")
            && !s.Contains(":xpath") && !s.Contains("{") && !s.Contains(":style") && !s.Contains(":remove") && !s.StartsWith("+js");

        static void Read(string text)
        {
            var b = new HashSet<string>(); var f = new HashSet<string>(); var a = new HashSet<string>(); var h = new Dictionary<string, string>();
            var g = new StringBuilder();
            foreach (var line in text.Split('\n'))
            {
                if (line.Length < 3) continue;
                var v = line.Substring(2);
                switch (line[0])
                {
                    case 'b': b.Add(v); break;
                    case 'f': f.Add(v); break;
                    case 'a': a.Add(v); break;
                    case 'h': var tab = v.IndexOf('\t'); if (tab > 0) h[v.Substring(0, tab)] = v.Substring(tab + 1); break;
                    case 'g': if (g.Length > 0) g.Append(','); g.Append(v); break;
                }
            }
            blocked = b; firstParty = f; allowed = a; hide = h;
            // :is() skips selectors it doesn't understand instead of dropping the whole rule.
            genericCss = g.Length == 0 ? "" : ":is(" + g + "){display:none!important}";
        }

        static bool Matches(string host, HashSet<string> set)
        {
            while (host.Length > 0)
            {
                if (set.Contains(host)) return true;
                var dot = host.IndexOf('.');
                if (dot < 0) return false;
                host = host.Substring(dot + 1);
            }
            return false;
        }

        /// Whether a request to `host` from a page on `page` should be blocked.
        public static bool ShouldBlock(string host, string page)
        {
            if (blocked.Count == 0 && firstParty.Count == 0) return false;
            if (Matches(page, allowed)) return false;
            var h = host;
            while (true)
            {
                if (firstParty.Contains(h)) return true;
                if (blocked.Contains(h)) return !(page == h || page.EndsWith("." + h));
                if (allowed.Contains(h)) return false;
                var dot = h.IndexOf('.');
                if (dot < 0 || h.IndexOf('.', dot + 1) < 0) return false;
                h = h.Substring(dot + 1);
            }
        }

        /// CSS hiding the ads on this site (its own rules plus the general ones).
        public static string CssFor(string host)
        {
            if (Matches(host, allowed)) return "";
            var sb = new StringBuilder(genericCss);
            var h = host;
            while (h.Length > 0)
            {
                if (hide.TryGetValue(h, out var sels)) sb.Append(":is(").Append(sels).Append("){display:none!important}");
                var dot = h.IndexOf('.');
                if (dot < 0) break;
                h = h.Substring(dot + 1);
            }
            return sb.ToString();
        }
    }
}
