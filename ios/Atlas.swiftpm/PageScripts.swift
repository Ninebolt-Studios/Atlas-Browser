import Foundation
import SwiftUI

/// JavaScript run inside pages. All of it runs in Kite's own script world,
/// so pages can't see or tamper with it.
enum PageScripts {

    /// Waits for one tap, hides what was tapped, and returns a CSS selector for it (or "" if cancelled).
    static let pickElementToHide = #"""
    return await new Promise((resolve) => {
      const style = document.createElement('style');
      style.textContent = '.__atlas_pick{outline:3px solid #f2c14e!important;outline-offset:-3px!important;background-color:rgba(242,193,78,.16)!important;cursor:crosshair!important}';
      document.documentElement.appendChild(style);
      let current = null;
      const mark = (el) => {
        if (current) current.classList.remove('__atlas_pick');
        current = el;
        if (el) el.classList.add('__atlas_pick');
      };
      const target = (el) => {
        // Prefer a whole box over a tiny bit of text or an icon.
        while (el && el.parentElement && el.parentElement !== document.body &&
               (getComputedStyle(el).display === 'inline' || (el.offsetWidth < 80 && el.offsetHeight < 50))) {
          el = el.parentElement;
        }
        return el;
      };
      const selectorFor = (el) => {
        const parts = [];
        while (el && el.nodeType === 1 && el !== document.documentElement) {
          if (el.id && /^[A-Za-z][\w-]*$/.test(el.id)) { parts.unshift('#' + el.id); break; }
          let part = el.tagName.toLowerCase();
          const parent = el.parentElement;
          if (parent) {
            const same = Array.from(parent.children).filter(c => c.tagName === el.tagName);
            if (same.length > 1) part += ':nth-of-type(' + (same.indexOf(el) + 1) + ')';
          }
          parts.unshift(part);
          el = parent;
        }
        return parts.join(' > ');
      };
      let done = false;
      const finish = (value) => {
        if (done) return;
        done = true;
        document.removeEventListener('mouseover', over, true);
        document.removeEventListener('touchstart', touch, true);
        document.removeEventListener('click', click, true);
        mark(null);
        style.remove();
        window.__atlasCancelPick = undefined;
        resolve(value || '');
      };
      const over = (e) => mark(target(e.target));
      const touch = (e) => mark(target(e.target));
      const click = (e) => {
        e.preventDefault();
        e.stopPropagation();
        const el = target(e.target);
        if (!el || el === document.body) { finish(null); return; }
        const selector = selectorFor(el);
        el.style.setProperty('display', 'none', 'important');
        finish(selector);
      };
      window.__atlasCancelPick = () => finish(null);
      document.addEventListener('mouseover', over, true);
      document.addEventListener('touchstart', touch, { capture: true, passive: true });
      document.addEventListener('click', click, true);
      setTimeout(() => finish(null), 60000);
    });
    """#

    static let cancelPick = "if (window.__atlasCancelPick) window.__atlasCancelPick(); return true;"

    /// Applies the items the person hid on each site, before the page draws.
    static func hiddenElementsScript(_ rules: [String: [String]]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data("{}".utf8)
        let json = String(decoding: data, as: UTF8.self)
        return """
        (function () {
          const rules = \(json);
          const host = location.hostname.replace(/^(www|m)\\./, '');
          const list = rules[host];
          if (!list || !list.length) return;
          const style = document.createElement('style');
          style.textContent = list.map(s => s + '{display:none!important}').join('\\n');
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    }

    /// Finds the main article on the page and returns {title, byline, html}, or {} if there's no article.
    static let extractArticle = #"""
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
    const meta = (name) => (document.querySelector(`meta[property="${name}"], meta[name="${name}"]`) || {}).content || '';
    const h1 = document.querySelector('h1');
    return {
      title: meta('og:title') || (h1 && h1.innerText.trim()) || document.title,
      byline: meta('author') || meta('og:site_name') || location.hostname.replace(/^www\./, ''),
      html: clone.innerHTML
    };
    """#

    static func readerPage(_ article: ReaderArticle, fontScale: Double, theme: ReaderTheme = .paper, font: ReaderFont = .serif) -> String {
        let c = theme.colors
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        return """
        <!doctype html>
        <html><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="script-src 'none'">
        <style>
          :root { color-scheme: \(theme == .night ? "dark" : "light"); --text:\(c.text); --muted:\(c.muted); --bg:\(c.bg); --link:\(c.link); --rule:\(c.rule); }
          html { -webkit-text-size-adjust: none; }
          body { margin:0; background:var(--bg); color:var(--text);
                 font: \(Int(19 * fontScale))px/1.62 \(font.css);
                 padding: 28px 22px 80px; }
          main { max-width: 680px; margin: 0 auto; }
          h1.title { font: 700 1.6em/1.2 -apple-system, system-ui, sans-serif; margin: 0 0 .35em; letter-spacing: -0.01em; }
          .byline { color:var(--muted); font: 500 .78em -apple-system, system-ui, sans-serif; text-transform: uppercase; letter-spacing:.06em;
                    padding-bottom: 1.2em; margin-bottom: 1.4em; border-bottom: 1px solid var(--rule); }
          h1,h2,h3,h4 { font-family: -apple-system, system-ui, sans-serif; line-height:1.25; }
          a { color: var(--link); text-decoration: none; }
          img, figure { max-width:100%; height:auto; border-radius: 10px; margin: .6em 0; }
          figure { margin-left:0; margin-right:0; }
          figcaption { color: var(--muted); font-size: .8em; }
          blockquote { margin: 1em 0; padding-left: 1em; border-left: 3px solid var(--link); color: var(--muted); }
          pre, code { font-size: .82em; white-space: pre-wrap; word-wrap: break-word; }
          table { border-collapse: collapse; display:block; overflow-x:auto; }
          td, th { border: 1px solid var(--rule); padding: 4px 8px; }
        </style></head>
        <body><main>
          <h1 class="title">\(escape(article.title))</h1>
          <div class="byline">\(escape(article.byline))</div>
          \(article.html)
        </main></body></html>
        """
    }

    /// Dark mode for websites that don't have one: inverts light pages (and turns photos and videos back),
    /// but leaves alone any site that is already dark.
    static let darkMode = #"""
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
    """#

    /// Lets music and videos keep playing when you switch apps or lock the screen:
    /// pages are told they're still visible, so they don't pause themselves.
    static let keepPlaying = #"""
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
    """#

    /// Reader colors and fonts.
    enum ReaderTheme: String, CaseIterable, Identifiable {
        case paper, white, sepia, night
        var id: String { rawValue }
        var name: String { rawValue.capitalized }
        var colors: (bg: String, text: String, muted: String, link: String, rule: String) {
            switch self {
            case .paper: return ("#fbf8f3", "#1d1d1f", "#6e6e73", "#1f6fe5", "#e6e0d6")
            case .white: return ("#ffffff", "#111111", "#6e6e73", "#1f6fe5", "#e5e5ea")
            case .sepia: return ("#f4ecd8", "#5b4636", "#8a7560", "#9a5b2e", "#e3d6b8")
            case .night: return ("#161618", "#e6e6e6", "#9a9aa0", "#5aa8ff", "#2c2c30")
            }
        }
        var swatch: Color { Color(hexString: colors.bg) }
    }

    enum ReaderFont: String, CaseIterable, Identifiable {
        case serif, sans, rounded
        var id: String { rawValue }
        var name: String { rawValue.capitalized }
        var css: String {
            switch self {
            case .serif: return "\"New York\", -apple-system-ui-serif, ui-serif, Georgia, serif"
            case .sans: return "-apple-system, system-ui, sans-serif"
            case .rounded: return "ui-rounded, -apple-system-ui-rounded, -apple-system, sans-serif"
            }
        }
    }
}
