package com.ninebolt.atlas

/** JavaScript Atlas runs inside pages (the same scripts as on iPhone, iPad and Mac). */
object Scripts {
    /** Dark mode for websites that don't have one; leaves already-dark sites alone. */
    val darkMode = """
    (function () {
      if (window.__atlasDark) return; window.__atlasDark = true;
      const css = 'html{filter:invert(.9) hue-rotate(180deg)!important;background:#fff!important}' +
        'img,video,picture,canvas,iframe,embed,object,svg image,[style*="background-image"]{filter:invert(1) hue-rotate(180deg)!important}';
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
    })();
    """.trimIndent()

    /** Pages are told they're still visible, so music and videos keep playing in the background. */
    val keepPlaying = """
    (function () {
      try {
        Object.defineProperty(document, 'hidden', { get: () => false, configurable: true });
        Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true });
        Object.defineProperty(document, 'webkitVisibilityState', { get: () => 'visible', configurable: true });
        const stop = (e) => e.stopImmediatePropagation();
        document.addEventListener('visibilitychange', stop, true);
        document.addEventListener('webkitvisibilitychange', stop, true);
        window.addEventListener('pagehide', stop, true);
      } catch (e) {}
    })();
    """.trimIndent()

    /** Finds the main article and returns {title, byline, html}, or {} if there's none. */
    val extractArticle = "(function(){" + """
    const pick = () => {
      const direct = document.querySelector('article, [itemprop="articleBody"], main, [role="main"]');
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
    clone.querySelectorAll('script, style, noscript, iframe, form, button, input, nav, aside, footer, svg, video, audio, [aria-hidden="true"], [hidden], .ad, .ads, .advert, .share, .social, .newsletter, .related, .comments').forEach(n => n.remove());
    clone.querySelectorAll('*').forEach(n => {
      for (const a of Array.from(n.attributes)) {
        if (!['href', 'src', 'srcset', 'alt', 'title', 'colspan', 'rowspan'].includes(a.name)) n.removeAttribute(a.name);
      }
    });
    clone.querySelectorAll('img').forEach(img => {
      const lazy = img.getAttribute('data-src');
      if (lazy) img.setAttribute('src', lazy);
    });
    const meta = (name) => (document.querySelector(`meta[property="${"$"}{name}"], meta[name="${"$"}{name}"]`) || {}).content || '';
    const h1 = document.querySelector('h1');
    return {
      title: meta('og:title') || (h1 && h1.innerText.trim()) || document.title,
      byline: meta('author') || meta('og:site_name') || location.hostname.replace(/^www\./, ''),
      html: clone.innerHTML
    };
    """.trimIndent() + "})()"

    /** Adds the ad-hiding CSS to the page. */
    fun hideCss(css: String): String {
        val q = org.json.JSONObject.quote(css)
        return "(function(){if(document.getElementById('__atlas_hide'))return;var s=document.createElement('style');s.id='__atlas_hide';s.textContent=" + q + ";(document.head||document.documentElement).appendChild(s);})()"
    }

    enum class ReaderTheme(val label: String, val bg: String, val text: String, val muted: String, val link: String, val rule: String) {
        PAPER("Paper", "#fbf8f3", "#1d1d1f", "#6e6e73", "#1f6fe5", "#e6e0d6"),
        WHITE("White", "#ffffff", "#111111", "#6e6e73", "#1f6fe5", "#e5e5ea"),
        SEPIA("Sepia", "#f4ecd8", "#5b4636", "#8a7560", "#9a5b2e", "#e3d6b8"),
        NIGHT("Night", "#161618", "#e6e6e6", "#9a9aa0", "#5aa8ff", "#2c2c30")
    }

    enum class ReaderFont(val label: String, val css: String) {
        SERIF("Serif", "Georgia, 'Noto Serif', serif"),
        SANS("Sans", "Roboto, system-ui, sans-serif"),
        ROUNDED("Rounded", "'Google Sans', Nunito, system-ui, sans-serif")
    }

    fun readerPage(title: String, byline: String, html: String, scale: Float, t: ReaderTheme, f: ReaderFont): String {
        fun esc(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        return "<!doctype html><html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>" +
            "<meta http-equiv='Content-Security-Policy' content=\"script-src 'none'\"><style>" +
            "body{margin:0;background:${t.bg};color:${t.text};font:${(19 * scale).toInt()}px/1.62 ${f.css};padding:24px 20px 80px}" +
            "main{max-width:680px;margin:0 auto}h1.t{font:700 1.6em/1.2 system-ui,sans-serif;margin:0 0 .35em}" +
            ".by{color:${t.muted};font:500 .78em system-ui,sans-serif;text-transform:uppercase;letter-spacing:.06em;padding-bottom:1.2em;margin-bottom:1.4em;border-bottom:1px solid ${t.rule}}" +
            "h1,h2,h3,h4{font-family:system-ui,sans-serif;line-height:1.25}a{color:${t.link};text-decoration:none}" +
            "img,figure{max-width:100%;height:auto;border-radius:10px}figure{margin:.6em 0}figcaption{color:${t.muted};font-size:.8em}" +
            "blockquote{margin:1em 0;padding-left:1em;border-left:3px solid ${t.link};color:${t.muted}}pre,code{font-size:.82em;white-space:pre-wrap}" +
            "table{border-collapse:collapse;display:block;overflow-x:auto}td,th{border:1px solid ${t.rule};padding:4px 8px}" +
            "</style></head><body><main><h1 class='t'>" + esc(title) + "</h1><div class='by'>" + esc(byline) + "</div>" + html + "</main></body></html>"
    }
}
