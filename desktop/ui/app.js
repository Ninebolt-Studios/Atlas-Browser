// Atlas desktop: tabs are <webview>s; this file runs the tab strip, address bar and new-tab page.
(() => {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const A = window.atlas || { platform: 'web', onCommand() {}, onOpenTab() {}, privatePartition: async () => 'atlas-private' };
  if (A.platform === 'darwin') document.body.classList.add('mac');

  const ENGINES = {
    ddg: ['DuckDuckGo', 'https://duckduckgo.com/?q='], google: ['Google', 'https://www.google.com/search?q='],
    bing: ['Bing', 'https://www.bing.com/search?q='], brave: ['Brave', 'https://search.brave.com/search?q='],
    startpage: ['Startpage', 'https://www.startpage.com/do/search?query='], ecosia: ['Ecosia', 'https://www.ecosia.org/search?q=']
  };
  const SC = { w: 'https://en.wikipedia.org/w/index.php?search=', yt: 'https://www.youtube.com/results?search_query=',
    gh: 'https://github.com/search?q=', r: 'https://www.reddit.com/search/?q=', a: 'https://www.amazon.com/s?k=',
    m: 'https://www.google.com/maps/search/', g: 'https://www.google.com/search?q=' };
  const store = {
    get(k, d) { try { const v = localStorage.getItem('atlas.' + k); return v == null ? d : JSON.parse(v); } catch { return d; } },
    set(k, v) { try { localStorage.setItem('atlas.' + k, JSON.stringify(v)); } catch {} }
  };
  const S = {
    engine: ENGINES[store.get('engine')] ? store.get('engine') : 'ddg',
    favs: store.get('favs', [['Wikipedia', 'https://en.wikipedia.org'], ['YouTube', 'https://www.youtube.com'], ['GitHub', 'https://github.com'], ['Ninebolt', 'https://ninebolt-studios.github.io/Ninebolt-Studios-Website/']]),
    tabs: [], cur: null, closed: [], editing: false,
    blockAds: store.get('blockAds', true), restore: store.get('restore', true), accent: store.get('accent', 'blue'),
    zoom: store.get('zoom', 1), tabWidth: store.get('tabWidth', 'm')
  };
  const ACC = { blue: '#4d7cff', purple: '#a78bfa', green: '#30d158', orange: '#ff9f0a', pink: '#ff375f', white: '#f5f5f7' };
  const TABW = { s: '150px', m: '220px', l: '280px' };
  function applyLook() {
    document.documentElement.style.setProperty('--hi', ACC[S.accent] || ACC.blue);
    document.documentElement.style.setProperty('--tabw', TABW[S.tabWidth] || TABW.m);
  }
  applyLook();
  if (A.setBlockAds) A.setBlockAds(S.blockAds);
  const host = (u) => { try { return new URL(u).hostname.replace(/^www\./, ''); } catch { return ''; } };
  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => '&#' + c.charCodeAt(0) + ';');
  const icon = (u) => `https://www.google.com/s2/favicons?sz=64&domain=${encodeURIComponent(host(u))}`;

  function resolve(text) {
    const t = text.trim();
    if (!t) return null;
    const m = t.match(/^(\S+)\s+(.+)$/);
    if (m && SC[m[1].toLowerCase()]) return SC[m[1].toLowerCase()] + encodeURIComponent(m[2]);
    if (/^[a-z][a-z0-9+.-]*:\/\//i.test(t)) return t;
    if (!/\s/.test(t) && (/^[^\s/]+\.[a-z]{2,}(:\d+)?([/?#].*)?$/i.test(t) || /^localhost(:\d+)?/i.test(t))) return 'https://' + t;
    return ENGINES[S.engine][1] + encodeURIComponent(t);
  }

  // ---------- Tabs ----------
  let nextId = 1;
  async function newTab(url, { priv = false, focus = true } = {}) {
    const tab = { id: nextId++, url: url || '', title: '', favicon: '', priv, loading: false, view: null };
    if (url) createView(tab, await partitionFor(priv));
    S.tabs.splice(S.cur ? S.tabs.indexOf(current()) + 1 : S.tabs.length, 0, tab);
    if (focus) select(tab.id);
    render(); save();
    if (!url && focus) setTimeout(() => $('hs').focus(), 30);
    return tab;
  }
  let privPart = null;
  async function partitionFor(priv) {
    if (!priv) return 'persist:atlas';
    if (!privPart) privPart = await A.privatePartition();
    return privPart;
  }
  function createView(tab, partition) {
    const v = document.createElement('webview');
    v.setAttribute('partition', partition);
    v.setAttribute('allowpopups', '');
    v.addEventListener('dom-ready', () => { if (!v.dataset.z) { v.dataset.z = 1; try { v.setZoomFactor(S.zoom); } catch {} } });
    v.src = tab.url;
    tab.view = v;
    const upd = () => { if (tab.id === S.cur) toolbar(); renderTabs(); };
    v.addEventListener('page-title-updated', (e) => { tab.title = e.title; upd(); save(); });
    v.addEventListener('page-favicon-updated', (e) => { tab.favicon = e.favicons && e.favicons[0] || ''; upd(); });
    v.addEventListener('did-navigate', (e) => { tab.url = e.url; tab.favicon = ''; upd(); save(); });
    v.addEventListener('did-navigate-in-page', (e) => { if (e.isMainFrame) { tab.url = e.url; upd(); save(); } });
    v.addEventListener('did-start-loading', () => { tab.loading = true; upd(); progress(); });
    v.addEventListener('did-stop-loading', () => { tab.loading = false; upd(); progress(); });
    $('views').appendChild(v);
  }
  async function load(tab, url) {
    tab.url = url; tab.title = ''; tab.favicon = '';
    if (!tab.view) createView(tab, await partitionFor(tab.priv));
    else tab.view.loadURL(url).catch(() => {});
    select(tab.id); render(); save();
  }
  const current = () => S.tabs.find((t) => t.id === S.cur);
  function select(id) {
    S.cur = id;
    const t = current();
    S.tabs.forEach((x) => x.view && x.view.classList.toggle('on', x === t && !!x.url));
    $('home').classList.toggle('on', !t || !t.url);
    document.body.classList.toggle('priv', !!(t && t.priv));
    render();
  }
  function close(id) {
    const i = S.tabs.findIndex((t) => t.id === id);
    if (i < 0) return;
    const [t] = S.tabs.splice(i, 1);
    if (t.url && !t.priv) S.closed.push(t.url);
    if (t.view) t.view.remove();
    if (!S.tabs.some((x) => x.priv)) privPart = null;
    if (!S.tabs.length) { newTab(); return; }
    if (S.cur === id) select(S.tabs[Math.min(i, S.tabs.length - 1)].id);
    render(); save();
  }
  function save() {
    store.set('session', S.tabs.filter((t) => !t.priv && t.url).map((t) => ({ url: t.url, title: t.title })));
  }

  // ---------- Drawing ----------
  function renderTabs() {
    const box = $('tabs'), plus = $('plus');
    box.querySelectorAll('.tab').forEach((n) => n.remove());
    for (const t of S.tabs) {
      const el = document.createElement('div');
      el.className = 'tab' + (t.id === S.cur ? ' on' : '') + (t.priv ? ' priv' : '');
      el.dataset.id = t.id;
      const title = t.title || (t.url ? host(t.url) : 'New Tab');
      const ic = t.url ? `<img src="${esc(t.favicon || icon(t.url))}" alt="" onerror="this.outerHTML='<span class=lt>${esc((host(t.url)[0] || '•').toUpperCase())}</span>'">` : '<span class="lt">+</span>';
      el.innerHTML = `${t.loading ? '<span class="lt">…</span>' : ic}<span class="tt">${esc(title)}</span><button class="x" title="Close tab">×</button>`;
      el.title = title;
      box.insertBefore(el, plus);
    }
  }
  function toolbar() {
    const t = current(), v = t && t.view && t.url ? t.view : null;
    let back = false, fwd = false;
    try { back = !!v && v.canGoBack(); fwd = !!v && v.canGoForward(); } catch {}
    $('back').disabled = !back; $('fwd').disabled = !fwd; $('rel').disabled = !v;
    if (document.activeElement !== $('addr')) $('addr').value = t && t.url ? t.url : '';
    $('star').style.color = t && t.url && S.favs.some((f) => f[1] === t.url) ? 'var(--hi)' : '';
    document.title = t && t.title ? t.title + ' — Atlas' : 'Atlas';
  }
  function progress() {
    const t = current(), bar = $('prog').firstElementChild;
    bar.style.opacity = t && t.loading ? '1' : '0';
    bar.style.width = t && t.loading ? '70%' : '100%';
    if (!(t && t.loading)) setTimeout(() => { bar.style.width = '0'; }, 300);
  }
  function renderHome() {
    $('favs').classList.toggle('ed', S.editing);
    $('favs').innerHTML = S.favs.map((f, i) => `<button class="fv" data-i="${i}"><em><img src="${esc(icon(f[1]))}" alt="" onerror="this.outerHTML='${esc((f[0][0] || '•').toUpperCase())}'"></em><span>${S.editing ? 'Remove' : esc(f[0])}</span></button>`).join('')
      + '<button class="fv" data-i="+"><em>+</em><span>Add</span></button>';
    $('ed').textContent = S.editing ? 'Done' : 'Edit';
    $('eng').innerHTML = Object.keys(ENGINES).map((k) => `<option value="${k}"${k === S.engine ? ' selected' : ''}>${ENGINES[k][0]}</option>`).join('');
    const t = current();
    $('pv').classList.toggle('on', !!(t && t.priv));
    $('pv').textContent = t && t.priv ? 'Private tab: on' : 'Private tab';
  }
  function renderSettings() {
    const sw = (k, on, label, sub) => `<div class="row"><div>${label}${sub ? `<small>${sub}</small>` : ''}</div><button class="sw${on ? ' on' : ''}" data-t="${k}"></button></div>`;
    const seg = (k, opts, cur) => `<div class="seg">${opts.map(([v, l]) => `<button data-s="${k}" data-v="${v}" class="${String(v) === String(cur) ? 'on' : ''}">${l}</button>`).join('')}</div>`;
    $('set').innerHTML =
      sw('blockAds', S.blockAds, 'Block ads & trackers', 'Stops them before they load.') +
      sw('restore', S.restore, 'Reopen tabs on start', 'Bring back last session\'s tabs.') +
      `<div class="row"><div>Accent</div><div class="seg">${Object.keys(ACC).map((k) => `<button class="dot${k === S.accent ? ' on' : ''}" data-s="accent" data-v="${k}" style="background:${ACC[k]}" title="${k}"></button>`).join('')}</div></div>` +
      `<div class="row"><div>Page zoom<small>For newly opened tabs.</small></div>${seg('zoom', [[0.8, '80%'], [0.9, '90%'], [1, '100%'], [1.1, '110%'], [1.25, '125%']], S.zoom)}</div>` +
      `<div class="row"><div>Tab width</div>${seg('tabWidth', [['s', 'Small'], ['m', 'Medium'], ['l', 'Large']], S.tabWidth)}</div>` +
      `<div class="row"><div>Search engine</div><div>${ENGINES[S.engine][0]}</div></div>` +
      `<div class="row"><div>Clear cookies & site data<small>Signs you out of websites.</small></div><button class="warn" id="clr">Clear</button></div>` +
      `<div class="row"><div>Reset Atlas<small>Favorites and settings go back to default.</small></div><button class="warn" id="rst">Reset</button></div>`;
  }
  function render() { renderTabs(); toolbar(); renderHome(); }

  // ---------- Events ----------
  $('plus').onclick = () => newTab();
  $('tabs').addEventListener('mousedown', (e) => {
    const tab = e.target.closest('.tab');
    if (!tab) return;
    if (e.target.closest('.x') || e.button === 1) { e.preventDefault(); close(+tab.dataset.id); }
    else select(+tab.dataset.id);
  });
  $('back').onclick = () => { const t = current(); t && t.view && t.view.goBack(); };
  $('fwd').onclick = () => { const t = current(); t && t.view && t.view.goForward(); };
  $('rel').onclick = () => { const t = current(); t && t.view && (t.loading ? t.view.stop() : t.view.reload()); };
  const go = (text) => { const u = resolve(text); if (!u) return; const t = current() || null; if (t) load(t, u); else newTab(u); };
  $('addr').addEventListener('focus', () => setTimeout(() => $('addr').select(), 0));
  $('addr').addEventListener('keydown', (e) => {
    if (e.key === 'Enter') { go($('addr').value); $('addr').blur(); }
    if (e.key === 'Escape') { toolbar(); $('addr').blur(); }
  });
  $('hs').addEventListener('keydown', (e) => { if (e.key === 'Enter') { go($('hs').value); $('hs').value = ''; } });
  $('star').onclick = () => {
    const t = current(); if (!t || !t.url) return;
    const i = S.favs.findIndex((f) => f[1] === t.url);
    if (i >= 0) S.favs.splice(i, 1); else S.favs.push([t.title || host(t.url), t.url]);
    store.set('favs', S.favs); render();
  };
  $('favs').onclick = (e) => {
    const b = e.target.closest('.fv'); if (!b) return;
    const i = b.dataset.i;
    if (i === '+') { $('add').classList.toggle('on'); $('an').focus(); return; }
    if (S.editing) { S.favs.splice(+i, 1); store.set('favs', S.favs); if (!S.favs.length) S.editing = false; renderHome(); return; }
    go(S.favs[+i][1]);
  };
  $('ed').onclick = () => { S.editing = !S.editing; renderHome(); };
  $('as').onclick = () => {
    const u = resolve($('au').value); if (!u || !/^https?:/i.test(u)) return;
    S.favs.push([$('an').value.trim() || host(u), u]); store.set('favs', S.favs);
    $('an').value = $('au').value = ''; $('add').classList.remove('on'); renderHome();
  };
  $('eng').onchange = () => { S.engine = $('eng').value; store.set('engine', S.engine); };
  $('sb').onclick = () => { $('set').classList.toggle('on'); renderSettings(); if ($('set').classList.contains('on')) $('set').scrollIntoView({ behavior: 'smooth' }); };
  $('set').onclick = async (e) => {
    const t = e.target.closest('[data-t]'), s = e.target.closest('[data-s]');
    if (t) { const k = t.dataset.t; S[k] = !S[k]; store.set(k, S[k]); if (k === 'blockAds' && A.setBlockAds) A.setBlockAds(S.blockAds); }
    else if (s) { const k = s.dataset.s; S[k] = k === 'zoom' ? +s.dataset.v : s.dataset.v; store.set(k, S[k]); applyLook(); }
    else if (e.target.id === 'clr') { if (!confirm('Clear cookies and website data? You will be signed out of websites.')) return; if (A.clearData) await A.clearData(); e.target.textContent = 'Cleared'; return; }
    else if (e.target.id === 'rst') { if (!confirm('Reset Atlas favorites and settings?')) return; Object.keys(localStorage).filter((k) => k.startsWith('atlas.')).forEach((k) => localStorage.removeItem(k)); location.reload(); return; }
    else return;
    renderSettings();
  };
  $('pv').onclick = () => newTab('', { priv: !(current() && current().priv) });

  const zoom = (d) => { const t = current(); if (!t || !t.view) return; const z = d === 0 ? 1 : Math.min(3, Math.max(0.3, t.view.getZoomFactor() + d)); t.view.setZoomFactor(z); };
  A.onCommand((name) => {
    const t = current();
    switch (name) {
      case 'new-tab': newTab(); break;
      case 'new-private-tab': newTab('', { priv: true }); break;
      case 'close-tab': if (t) close(t.id); break;
      case 'reopen': if (S.closed.length) newTab(S.closed.pop()); break;
      case 'focus-address': $('addr').focus(); break;
      case 'reload': $('rel').click(); break;
      case 'back': $('back').click(); break;
      case 'forward': $('fwd').click(); break;
      case 'zoom-in': zoom(0.1); break;
      case 'zoom-out': zoom(-0.1); break;
      case 'zoom-reset': zoom(0); break;
      case 'next-tab': case 'prev-tab': {
        const i = S.tabs.indexOf(t), n = S.tabs.length, d = name === 'next-tab' ? 1 : -1;
        if (n > 1) select(S.tabs[(i + d + n) % n].id); break;
      }
      case 'devtools': if (t && t.view) t.view.openDevTools(); break;
    }
  });
  A.onOpenTab((url) => newTab(url, { priv: !!(current() && current().priv) }));

  // ---------- Start: bring back last session's tabs ----------
  (async () => {
    const saved = S.restore ? store.get('session', []) : [];
    for (const s of saved) { const t = await newTab(s.url, { focus: false }); t.title = s.title || ''; }
    if (S.tabs.length) select(S.tabs[S.tabs.length - 1].id); else await newTab();
    render();
  })();
})();
