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
    tabs: [], cur: null, closed: [], editing: false, hist: store.get('hist', []),
    blockAds: store.get('blockAds', true), restore: store.get('restore', true), accent: store.get('accent', 'blue'),
    zoom: store.get('zoom', 1), tabWidth: store.get('tabWidth', 'm'), wp: store.get('wp', 'black')
  };
  const WP = {
    black: '#000',
    dusk: 'linear-gradient(165deg,#2a2350 0%,#0d0b1c 55%,#000 100%)',
    ember: 'radial-gradient(120% 80% at 20% 0%,#5a2410 0%,#1a0a05 45%,#000 80%)',
    ocean: 'linear-gradient(170deg,#0e3550 0%,#06131d 55%,#000 100%)',
    forest: 'linear-gradient(170deg,#163d27 0%,#08140d 55%,#000 100%)',
    aurora: 'linear-gradient(160deg,#103b3a 0%,#1f1946 45%,#000 100%)'
  };
  function applyWp() {
    const h = document.getElementById('home'); if (!h) return;
    const img = S.wp === 'photo' ? store.get('wpimg', '') : '';
    h.style.background = img ? `linear-gradient(rgba(0,0,0,.35),rgba(0,0,0,.35)), #000 url("${img}") center/cover no-repeat` : (WP[S.wp] || '#000');
    document.body.classList.toggle('wp', S.wp !== 'black');
  }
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
  async function newTab(url, { priv = false, focus = true, title = '' } = {}) {
    if (priv) await partitionFor(true);
    const tab = { id: nextId++, url: url || '', title, favicon: '', priv, loading: false, view: null, used: Date.now() };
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
    const upd = render;
    v.addEventListener('page-title-updated', (e) => { tab.title = e.title; if (!tab.priv) addHist(tab.url, e.title); upd(); save(); });
    v.addEventListener('page-favicon-updated', (e) => { tab.favicon = e.favicons && e.favicons[0] || ''; upd(); });
    v.addEventListener('did-navigate', (e) => { tab.url = e.url; tab.favicon = ''; if (!tab.priv) addHist(e.url, ''); upd(); save(); });
    v.addEventListener('found-in-page', (e) => { if (tab.id === S.cur && e.result) $('fc').textContent = e.result.matches ? `${e.result.activeMatchOrdinal}/${e.result.matches}` : 'No matches'; });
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
    if (S.cur !== id) closeFind();
    S.cur = id;
    const t = current();
    if (t) t.used = Date.now();
    if (t && t.url && !t.view) createView(t, t.priv ? privPart : 'persist:atlas');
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
  let histTimer = 0;
  function addHist(u, t) {
    if (!/^https?:/i.test(u || '')) return;
    const old = S.hist.findIndex((h) => h.u === u);
    const prev = old >= 0 ? S.hist.splice(old, 1)[0] : null;
    S.hist.unshift({ u, t: t || (prev && prev.t) || '' });
    if (S.hist.length > 400) S.hist.length = 400;
    clearTimeout(histTimer); histTimer = setTimeout(() => store.set('hist', S.hist), 800);
  }
  // Tabs you haven't looked at for 20 minutes let go of their memory; they reload when you open them.
  setInterval(() => {
    const now = Date.now();
    for (const t of S.tabs) {
      if (t.id === S.cur || !t.view || now - (t.used || now) < 20 * 60e3) continue;
      try { if (t.view.isCurrentlyAudible()) continue; } catch {}
      t.view.remove(); t.view = null; t.loading = false;
    }
  }, 60e3);
  function save() {
    store.set('session', S.tabs.filter((t) => !t.priv && t.url).map((t) => ({ url: t.url, title: t.title })));
  }

  // ---------- Drawing ----------
  const tabEls = new Map();
  function renderTabs() {
    const box = $('tabs');
    const live = new Set(S.tabs.map((t) => t.id));
    for (const [id, el] of tabEls) if (!live.has(id)) { el.remove(); tabEls.delete(id); }
    let ref = $('plus');
    for (let i = S.tabs.length - 1; i >= 0; i--) {
      const t = S.tabs[i];
      let el = tabEls.get(t.id);
      if (!el) { el = document.createElement('div'); el.dataset.id = t.id; tabEls.set(t.id, el); }
      const cls = 'tab' + (t.id === S.cur ? ' on' : '') + (t.priv ? ' priv' : '');
      if (el.className !== cls) el.className = cls;
      const title = t.title || (t.url ? host(t.url) : 'New Tab');
      const src = t.url ? (t.favicon || icon(t.url)) : '';
      const sig = (t.loading ? 1 : 0) + '|' + src + '|' + title;
      if (el._sig !== sig) {
        el._sig = sig;
        const ic = t.loading ? '<span class="sp"></span>'
          : t.url ? `<img src="${esc(src)}" alt="" onerror="this.outerHTML='<span class=lt>${esc((host(t.url)[0] || '•').toUpperCase())}</span>'">` : '<span class="lt">+</span>';
        el.innerHTML = `${ic}<span class="tt">${esc(title)}</span><button class="x" title="Close tab">×</button>`;
        el.title = title;
      }
      if (el.nextSibling !== ref || el.parentNode !== box) box.insertBefore(el, ref);
      ref = el;
    }
  }
  // What the address bar shows when you're not typing: the site, or your search words.
  function pretty(u) {
    try {
      const x = new URL(u);
      if (!/^https?:$/.test(x.protocol)) return u;
      const q = x.searchParams.get('q') || x.searchParams.get('query') || x.searchParams.get('search_query');
      if (q && /(duckduckgo|google|bing|brave|startpage|ecosia|youtube)\./.test(x.hostname) && /search|results|^\/$/.test(x.pathname)) return q;
      return x.hostname.replace(/^www\./, '');
    } catch { return u; }
  }
  function toolbar() {
    const t = current(), v = t && t.view && t.url ? t.view : null;
    let back = false, fwd = false;
    try { back = !!v && v.canGoBack(); fwd = !!v && v.canGoForward(); } catch {}
    $('back').disabled = !back; $('fwd').disabled = !fwd; $('rel').disabled = !v;
    if (document.activeElement !== $('addr')) $('addr').value = t && t.url ? pretty(t.url) : '';
    $('lock').hidden = !(t && t.url && t.url.startsWith('https:'));
    $('star').style.color = t && t.url && S.favs.some((f) => f[1] === t.url) ? 'var(--hi)' : '';
    document.title = t && t.title ? t.title + ' — Atlas' : 'Atlas';
  }
  function progress() {
    const t = current(), bar = $('prog').firstElementChild;
    bar.style.opacity = t && t.loading ? '1' : '0';
    bar.style.width = t && t.loading ? '70%' : '100%';
    if (!(t && t.loading)) setTimeout(() => { bar.style.width = '0'; }, 300);
  }
  let homeSig = '';
  function renderHome() {
    const sig = JSON.stringify(S.favs) + S.editing + S.engine;
    if (sig !== homeSig) {
    homeSig = sig;
    $('favs').classList.toggle('ed', S.editing);
    $('favs').innerHTML = S.favs.map((f, i) => `<button class="fv" data-i="${i}"><em><img src="${esc(icon(f[1]))}" alt="" onerror="this.outerHTML='${esc((f[0][0] || '•').toUpperCase())}'"></em><span>${S.editing ? 'Remove' : esc(f[0])}</span></button>`).join('')
      + '<button class="fv" data-i="+"><em>+</em><span>Add</span></button>';
    $('ed').textContent = S.editing ? 'Done' : 'Edit';
    $('eng').innerHTML = Object.keys(ENGINES).map((k) => `<option value="${k}"${k === S.engine ? ' selected' : ''}>${ENGINES[k][0]}</option>`).join('');
    }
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
      `<div class="row"><div>Wallpaper<small>Behind the new-tab page.</small></div><div class="seg">${Object.keys(WP).map((k) => `<button class="dot wpd${k === S.wp ? ' on' : ''}" data-s="wp" data-v="${k}" style="background:${WP[k]}" title="${k}"></button>`).join('')}<button id="wpp" class="${S.wp === 'photo' ? 'on' : ''}">Your photo</button></div></div>` +
      `<div class="row"><div>Page zoom<small>For newly opened tabs.</small></div>${seg('zoom', [[0.8, '80%'], [0.9, '90%'], [1, '100%'], [1.1, '110%'], [1.25, '125%']], S.zoom)}</div>` +
      `<div class="row"><div>Tab width</div>${seg('tabWidth', [['s', 'Small'], ['m', 'Medium'], ['l', 'Large']], S.tabWidth)}</div>` +
      `<div class="row"><div>Search engine</div><div>${ENGINES[S.engine][0]}</div></div>` +
      `<div class="row"><div>Clear cookies & site data<small>Signs you out of websites.</small></div><button class="warn" id="clr">Clear</button></div>` +
      `<div class="row"><div>Reset Atlas<small>Favorites and settings go back to default.</small></div><button class="warn" id="rst">Reset</button></div>`;
  }
  let rq = 0;
  function render() {
    if (rq) return;
    rq = requestAnimationFrame(() => { rq = 0; renderTabs(); toolbar(); renderHome(); });
  }

  // ---------- Suggestions (address bar and home search) ----------
  let sugSeq = 0, sugSel = -1, sugItems = [], sugFor = null, sugTimer = 0;
  function hideSug() { $('sug').hidden = true; sugItems = []; sugSel = -1; sugFor = null; }
  function drawSug() {
    const box = $('sug');
    if (!sugFor || !sugItems.length) { box.hidden = true; return; }
    const r = sugFor.getBoundingClientRect();
    box.style.left = r.left + 'px'; box.style.top = (r.bottom + 6) + 'px'; box.style.width = Math.max(r.width, 320) + 'px';
    box.innerHTML = sugItems.map((it, i) => `<div class="si${i === sugSel ? ' on' : ''}" data-i="${i}">${it.u
      ? `<img src="${esc(icon(it.u))}" alt=""><span class="st">${esc(it.t)}</span><span class="su">${esc(host(it.u))}</span>`
      : `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><circle cx="11" cy="11" r="6.5"/><path d="m20 20-4.2-4.2"/></svg><span class="st">${esc(it.t)}</span>`}</div>`).join('');
    box.hidden = false;
  }
  function suggest(inp) {
    const q = inp.value.trim(), ql = q.toLowerCase();
    sugFor = inp; sugSel = -1;
    if (!q) { hideSug(); return; }
    const seen = new Set(), local = [];
    for (const x of [...S.favs.map((f) => ({ t: f[0], u: f[1] })), ...S.hist]) {
      const key = x.u.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, '');
      if (local.length >= 3 || seen.has(key)) continue;
      if (x.u.toLowerCase().includes(ql) || (x.t || '').toLowerCase().includes(ql)) { seen.add(key); local.push({ t: x.t || host(x.u), u: x.u }); }
    }
    sugItems = local; drawSug();
    clearTimeout(sugTimer);
    const seq = ++sugSeq;
    sugTimer = setTimeout(async () => {
      const remote = A.suggest ? await A.suggest(q) : [];
      if (seq !== sugSeq || sugFor !== inp) return;
      sugItems = [...local, ...remote.filter((r) => r.toLowerCase() !== ql).slice(0, 6 - local.length).map((t) => ({ t }))];
      drawSug();
    }, 90);
  }
  function sugKeys(e, inp) {
    if ($('sug').hidden || !sugItems.length) return false;
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      const n = sugItems.length;
      sugSel = e.key === 'ArrowDown' ? (sugSel + 1 >= n ? -1 : sugSel + 1) : (sugSel - 1 < -1 ? n - 1 : sugSel - 1);
      drawSug(); return true;
    }
    if (e.key === 'Enter' && sugSel >= 0) { e.preventDefault(); pick(sugItems[sugSel], inp); return true; }
    if (e.key === 'Escape') { hideSug(); return false; }
    return false;
  }
  function pick(it, inp) { hideSug(); go(it.u || it.t); inp.value = ''; inp.blur(); }
  $('sug').addEventListener('mousedown', (e) => {
    e.preventDefault();
    const row = e.target.closest('.si'); if (!row || !sugFor) return;
    pick(sugItems[+row.dataset.i], sugFor);
  });

  // ---------- Find on page ----------
  function openFind() {
    const t = current(); if (!t || !t.view) return;
    $('find').hidden = false; $('fi').focus(); $('fi').select();
    if ($('fi').value) t.view.findInPage($('fi').value);
  }
  function closeFind() {
    if ($('find').hidden) return;
    $('find').hidden = true; $('fc').textContent = '';
    const t = current(); try { t && t.view && t.view.stopFindInPage('clearSelection'); } catch {}
  }
  $('fi').addEventListener('input', () => { const t = current(); if (!t || !t.view) return; if ($('fi').value) t.view.findInPage($('fi').value); else { t.view.stopFindInPage('clearSelection'); $('fc').textContent = ''; } });
  $('fi').addEventListener('keydown', (e) => {
    const t = current();
    if (e.key === 'Enter' && t && t.view && $('fi').value) t.view.findInPage($('fi').value, { findNext: true, forward: !e.shiftKey });
    if (e.key === 'Escape') closeFind();
  });
  $('fx').onclick = closeFind;

  // ---------- Downloads ----------
  let toastTimer = 0;
  function toast(html, ms = 6000) {
    $('toast').innerHTML = html; $('toast').classList.add('on');
    clearTimeout(toastTimer); toastTimer = setTimeout(() => $('toast').classList.remove('on'), ms);
  }
  let lastDl = '';
  if (A.onDownload) A.onDownload((d) => {
    if (d.state === 'start') toast(`<span class="sp"></span>Downloading ${esc(d.name)}…`, 60e3);
    else if (d.state === 'completed') { lastDl = d.path; toast(`Downloaded ${esc(d.name)}<button id="showdl">Show</button>`); }
    else toast(`Download failed: ${esc(d.name)}`);
  });
  $('toast').addEventListener('click', (e) => { if (e.target.id === 'showdl' && A.showFile) A.showFile(lastDl); });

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
  $('addr').addEventListener('focus', () => { const t = current(); $('addr').value = t && t.url ? t.url : ''; setTimeout(() => $('addr').select(), 0); });
  $('addr').addEventListener('blur', () => { hideSug(); toolbar(); });
  $('addr').addEventListener('input', () => suggest($('addr')));
  $('addr').addEventListener('keydown', (e) => {
    if (sugKeys(e, $('addr'))) return;
    if (e.key === 'Enter') { hideSug(); go($('addr').value); $('addr').blur(); }
    if (e.key === 'Escape') { hideSug(); $('addr').blur(); }
  });
  $('hs').addEventListener('input', () => suggest($('hs')));
  $('hs').addEventListener('blur', hideSug);
  $('hs').addEventListener('keydown', (e) => {
    if (sugKeys(e, $('hs'))) return;
    if (e.key === 'Enter') { hideSug(); go($('hs').value); $('hs').value = ''; }
  });
  window.addEventListener('resize', () => { if (!$('sug').hidden) drawSug(); });
  $('upd').onclick = () => newTab('https://atlas.browser-atlas.workers.dev/#get');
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
    else if (s) { const k = s.dataset.s; S[k] = k === 'zoom' ? +s.dataset.v : s.dataset.v; store.set(k, S[k]); applyLook(); applyWp(); }
    else if (e.target.id === 'wpp') { $('wpf').click(); return; }
    else if (e.target.id === 'clr') { if (!confirm('Clear cookies and website data? You will be signed out of websites.')) return; if (A.clearData) await A.clearData(); e.target.textContent = 'Cleared'; return; }
    else if (e.target.id === 'rst') { if (!confirm('Reset Atlas favorites and settings?')) return; Object.keys(localStorage).filter((k) => k.startsWith('atlas.')).forEach((k) => localStorage.removeItem(k)); location.reload(); return; }
    else return;
    renderSettings();
  };
  // Your own photo: shrunk to screen size and saved with your settings.
  $('wpf').onchange = () => {
    const f = $('wpf').files && $('wpf').files[0]; if (!f) return;
    const url = URL.createObjectURL(f), img = new Image();
    img.onload = () => {
      const sc = Math.min(1, 2200 / Math.max(img.width, img.height));
      const c = document.createElement('canvas'); c.width = Math.round(img.width * sc); c.height = Math.round(img.height * sc);
      c.getContext('2d').drawImage(img, 0, 0, c.width, c.height); URL.revokeObjectURL(url);
      let d = c.toDataURL('image/jpeg', 0.82); store.set('wpimg', d);
      if (store.get('wpimg', '') !== d) { d = c.toDataURL('image/jpeg', 0.6); store.set('wpimg', d); }
      if (store.get('wpimg', '') === d) { S.wp = 'photo'; store.set('wp', 'photo'); applyWp(); renderSettings(); }
      $('wpf').value = '';
    };
    img.src = url;
  };
  applyWp();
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
      case 'find': openFind(); break;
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
  if (A.onSearchTab) A.onSearchTab((text) => newTab(ENGINES[S.engine][1] + encodeURIComponent(text), { priv: !!(current() && current().priv) }));

  // ---------- Start: bring back last session's tabs ----------
  (async () => {
    const saved = S.restore ? store.get('session', []) : [];
    for (const s of saved) await newTab(s.url, { focus: false, title: s.title || '' });
    if (S.tabs.length) select(S.tabs[S.tabs.length - 1].id); else await newTab();
    render();
    setTimeout(async () => { if (A.checkUpdate && await A.checkUpdate()) $('upd').hidden = false; }, 4000);
  })();
})();
