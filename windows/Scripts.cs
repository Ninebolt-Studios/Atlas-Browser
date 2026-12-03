namespace Atlas
{
    /// JavaScript Atlas runs inside pages (the same scripts as on iPhone, iPad, Mac and Android).
    static class Scripts
    {
        /// Dark mode for websites that don't have one; leaves already-dark sites alone.
        public const string DarkMode = @"
    (function () {
      if (window.__atlasDark) return; window.__atlasDark = true;
      const css = 'html{filter:invert(.9) hue-rotate(180deg)!important;background:#fff!important}' +
        'img,video,picture,canvas,iframe,embed,object,svg image,[style*=""background-image""]{filter:invert(1) hue-rotate(180deg)!important}';
      const style = document.createElement('style');
      style.id = '__atlas_dark';
      style.textContent = css;
      (document.head || document.documentElement).appendChild(style);
      const lum = (c) => {
        const m = c.match(/rgba?\(([\d.]+),\s*([\d.]+),\s*([\d.]+)(?:,\s*([\d.]+))?/);
        if (!m || (m[4] !== undefined && +m[4] < 0.1)) return null;
        return (0.2126 * m[1] + 0.7152 * m[2] + 0.0722 * m[3]) / 255;
      };
      const check = () => {
        style.disabled = true;
        const els = [document.body, document.documentElement];
        let l = null;
        for (const el of els) { if (el && l === null) l = lum(getComputedStyle(el).backgroundColor); }
        // Already dark (its own dark mode, or a dark design): don't touch it.
        style.disabled = l !== null && l < 0.35;
      };
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', check); else check();
      window.addEventListener('load', check);
    })();";

        /// Finds the main article and returns {title, byline, html}, or {} if there's none.
        public const string ExtractArticle = @"(function(){
    const pick = () => {
      const direct = document.querySelector('article, [itemprop=""articleBody""], main, [role=""main""]');
      const textLength = (el) => Array.from(el.querySelectorAll('p')).reduce((n, p) => n + p.innerText.trim().length, 0);
      if (direct && textLength(direct) > 600) return direct;
      // Otherwise, the element whose direct paragraphs hold the most text.
      const scores = new Map();
      for (const p of document.querySelectorAll('p')) {
        const len = p.innerText.trim().length;
        if (len < 40 || !p.parentElement) continue;
        scores.set(p.parentElement, (scores.get(p.parentElement) || 0) + len);
      }
      let best = null, bestScore = 0;
      for (const [el, score] of scores) if (score > bestScore) { best = el; bestScore = score; }
      return bestScore > 600 ? best : null;
    };
    const root = pick();
    if (!root) return {};
    const clone = root.cloneNode(true);
    clone.querySelectorAll('script, style, noscript, iframe, form, button, input, nav, aside, footer, svg, video, audio, [aria-hidden=""true""], [hidden], .ad, .ads, .advert, .share, .social, .newsletter, .related, .comments').forEach(n => n.remove());
    clone.querySelectorAll('*').forEach(n => {
      for (const a of Array.from(n.attributes)) {
        if (!['href', 'src', 'srcset', 'alt', 'title', 'colspan', 'rowspan'].includes(a.name)) n.removeAttribute(a.name);
      }
    });
    clone.querySelectorAll('img').forEach(img => {
      const lazy = img.getAttribute('data-src');
      if (lazy) img.setAttribute('src', lazy);
    });
    const meta = (name) => (document.querySelector(`meta[property=""${name}""], meta[name=""${name}""]`) || {}).content || '';
    const h1 = document.querySelector('h1');
    return {
      title: meta('og:title') || (h1 && h1.innerText.trim()) || document.title,
      byline: meta('author') || meta('og:site_name') || location.hostname.replace(/^www\./, ''),
      html: clone.innerHTML
    };
})()";

        /// Tells Atlas which way the page is scrolling, so the toolbar can tuck away while reading.
        public const string ScrollWatch = @"(function(){
  if (window.top !== window || window.__atlasScroll) return; window.__atlasScroll = true;
  let last = 0, travel = 0, sent = '';
  addEventListener('scroll', () => {
    const y = scrollY, dy = y - last; last = y;
    travel = (dy > 0) === (travel > 0) ? travel + dy : dy;
    let want = y < 40 ? 'show' : travel > 30 ? 'hide' : travel < -40 ? 'show' : sent;
    if (want !== sent) { sent = want; try { chrome.webview.postMessage('atlas:bars:' + want); } catch (e) {} }
  }, { passive: true });
})();";

        public static string HideCss(string css) =>
            "(function(){if(document.getElementById('__atlas_hide'))return;var s=document.createElement('style');s.id='__atlas_hide';s.textContent=" +
            Vault.Json.Serialize(css) + ";(document.head||document.documentElement).appendChild(s);})()";

        public static readonly string[][] ReaderThemes =
        {
            // name, background, text, muted, link, rule
            new[] { "Paper", "#fbf8f3", "#1d1d1f", "#6e6e73", "#1f6fe5", "#e6e0d6" },
            new[] { "White", "#ffffff", "#111111", "#6e6e73", "#1f6fe5", "#e5e5ea" },
            new[] { "Sepia", "#f4ecd8", "#5b4636", "#8a7560", "#9a5b2e", "#e3d6b8" },
            new[] { "Night", "#161618", "#e6e6e6", "#9a9aa0", "#5aa8ff", "#2c2c30" }
        };
        public static readonly string[][] ReaderFonts =
        {
            new[] { "Serif", "Georgia, Cambria, serif" },
            new[] { "Sans", "'Segoe UI Variable Text', 'Segoe UI', sans-serif" },
            new[] { "Rounded", "'Segoe UI Variable Display', 'Segoe UI', sans-serif" }
        };

        public static string ReaderPage(string title, string byline, string html, double scale, int theme, int font)
        {
            string Esc(string s) => (s ?? "").Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;");
            var t = ReaderThemes[System.Math.Max(0, System.Math.Min(theme, ReaderThemes.Length - 1))];
            var f = ReaderFonts[System.Math.Max(0, System.Math.Min(font, ReaderFonts.Length - 1))];
            return "<!doctype html><html><head><meta charset='utf-8'><meta http-equiv='Content-Security-Policy' content=\"script-src 'none'\"><style>" +
                "body{margin:0;background:" + t[1] + ";color:" + t[2] + ";font:" + (int)(19 * scale) + "px/1.62 " + f[1] + ";padding:36px 28px 80px}" +
                "main{max-width:700px;margin:0 auto}h1.t{font:700 1.7em/1.2 'Segoe UI Variable Display','Segoe UI',sans-serif;margin:0 0 .35em}" +
                ".by{color:" + t[3] + ";font:600 .76em 'Segoe UI',sans-serif;text-transform:uppercase;letter-spacing:.06em;padding-bottom:1.2em;margin-bottom:1.4em;border-bottom:1px solid " + t[5] + "}" +
                "h1,h2,h3,h4{font-family:'Segoe UI Variable Display','Segoe UI',sans-serif;line-height:1.25}a{color:" + t[4] + ";text-decoration:none}" +
                "img,figure{max-width:100%;height:auto;border-radius:10px}figure{margin:.6em 0}figcaption{color:" + t[3] + ";font-size:.8em}" +
                "blockquote{margin:1em 0;padding-left:1em;border-left:3px solid " + t[4] + ";color:" + t[3] + "}pre,code{font-size:.85em;white-space:pre-wrap}" +
                "table{border-collapse:collapse;display:block;overflow-x:auto}td,th{border:1px solid " + t[5] + ";padding:4px 8px}" +
                "</style></head><body><main><h1 class='t'>" + Esc(title) + "</h1><div class='by'>" + Esc(byline) + "</div>" + html + "</main></body></html>";
        }
    }
}
