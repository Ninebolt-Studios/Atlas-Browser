// Atlas for Windows and Mac: a small tabbed browser. The window is a black shell (ui/index.html);
// each tab is a <webview>. This file sets up the window, menus, shortcuts and ad blocking.
const { app, BrowserWindow, Menu, session, shell, ipcMain, clipboard, net } = require('electron');
const path = require('path');

// Identify as plain Chrome so sites (like Google sign-in) treat Atlas as a normal browser.
app.userAgentFallback = app.userAgentFallback
  .replace(/\sElectron\/\S+/, '')
  .replace(/\satlas(-browser)?\/\S+/i, '');

// Google refuses to sign in from embedded Chromium ("This browser or app may not be secure"),
// but allows Firefox. So on Google's sign-in pages only, Atlas presents itself as Firefox.
const FIREFOX_UA = process.platform === 'darwin'
  ? 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14.7; rv:133.0) Gecko/20100101 Firefox/133.0'
  : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:133.0) Gecko/20100101 Firefox/133.0';
const isGoogleSignIn = (u) => /^https:\/\/accounts\.google\.com\//i.test(u || '');

// Common ad and tracker networks, blocked before they load.
const BLOCKED = [
  'doubleclick.net', 'googlesyndication.com', 'googleadservices.com', 'google-analytics.com',
  'googletagmanager.com', 'googletagservices.com', 'adservice.google.com', 'amazon-adsystem.com',
  'adnxs.com', 'adsrvr.org', 'criteo.com', 'criteo.net', 'taboola.com', 'outbrain.com',
  'scorecardresearch.com', 'quantserve.com', 'rubiconproject.com', 'pubmatic.com', 'openx.net',
  'casalemedia.com', 'moatads.com', 'hotjar.com', 'chartbeat.com', 'ads-twitter.com',
  'yieldmo.com', 'sharethrough.com', 'smartadserver.com', '33across.com', 'media.net',
  'adform.net', 'zedo.com', 'popads.net', 'propellerads.com', 'mgid.com', 'revcontent.com',
  'teads.tv', 'indexww.com', 'bidswitch.net', 'mathtag.com', 'crwdcntrl.net', 'demdex.net',
  'omtrdc.net', 'adsafeprotected.com', 'clarity.ms'
];
// Only requests to these hosts ever reach the blocker, so normal pages pay nothing for it.
const BLOCK_PATTERNS = BLOCKED.flatMap((d) => [`*://${d}/*`, `*://*.${d}/*`]);

let win;

function send(channel, ...args) {
  if (win && !win.isDestroyed()) win.webContents.send(channel, ...args);
}

function createWindow() {
  win = new BrowserWindow({
    width: 1280,
    height: 820,
    minWidth: 520,
    minHeight: 400,
    backgroundColor: '#dfe7ee',
    show: false,
    title: 'Atlas',
    titleBarStyle: process.platform === 'darwin' ? 'hiddenInset' : 'default',
    autoHideMenuBar: true,
    icon: path.join(__dirname, 'ui', 'icon.png'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      webviewTag: true,
      spellcheck: false
    }
  });
  win.once('ready-to-show', () => win.show());
  win.loadFile(path.join(__dirname, 'ui', 'index.html'));
}

// Every tab: links that want a new window open as a new Atlas tab instead;
// keyboard shortcuts work even while a page has focus.
app.on('web-contents-created', (_e, contents) => {
  if (contents.getType() !== 'webview') return;
  contents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/i.test(url)) send('open-tab', url);
    else shell.openExternal(url);
    return { action: 'deny' };
  });
  contents.on('will-navigate', (event, url) => {
    if (!/^(https?|about|data|blob|file):/i.test(url)) { event.preventDefault(); shell.openExternal(url); }
  });
  contents.on('context-menu', (_e, p) => contextMenu(contents, p));
  contents.on('did-start-navigation', (e, url, _inPlace, isMain) => {
    const u = (e && e.url) || url;
    const main = e && typeof e.isMainFrame === 'boolean' ? e.isMainFrame : isMain;
    if (!main) return;
    const want = isGoogleSignIn(u) ? FIREFOX_UA : app.userAgentFallback;
    if (contents.getUserAgent() !== want) contents.setUserAgent(want);
  });
});

// Right-click menu inside pages.
function contextMenu(wc, p) {
  const items = [];
  const nh = wc.navigationHistory || wc;
  const sep = () => { if (items.length && items[items.length - 1].type !== 'separator') items.push({ type: 'separator' }); };
  if (p.linkURL && /^https?:/i.test(p.linkURL)) {
    items.push({ label: 'Open Link in New Tab', click: () => send('open-tab', p.linkURL) });
    items.push({ label: 'Copy Link', click: () => clipboard.writeText(p.linkURL) });
    sep();
  }
  if (p.mediaType === 'image' && p.srcURL) {
    items.push({ label: 'Open Image in New Tab', click: () => send('open-tab', p.srcURL) });
    items.push({ label: 'Copy Image', click: () => wc.copyImageAt(p.x, p.y) });
    items.push({ label: 'Save Image', click: () => wc.downloadURL(p.srcURL) });
    sep();
  }
  if (p.isEditable) {
    items.push({ role: 'undo' }, { role: 'redo' }, { type: 'separator' }, { role: 'cut' }, { role: 'copy' }, { role: 'paste' }, { role: 'selectAll' });
    sep();
  } else if (p.selectionText && p.selectionText.trim()) {
    const text = p.selectionText.trim();
    items.push({ role: 'copy' });
    items.push({ label: `Search for “${text.length > 30 ? text.slice(0, 30) + '…' : text}”`, click: () => send('search-tab', text) });
    sep();
  }
  if (!p.linkURL && !p.isEditable && !p.selectionText) {
    items.push({ label: 'Back', enabled: nh.canGoBack(), click: () => nh.goBack() });
    items.push({ label: 'Forward', enabled: nh.canGoForward(), click: () => nh.goForward() });
    items.push({ label: 'Reload', click: () => wc.reload() });
    sep();
    items.push({ label: 'Copy Page Address', click: () => clipboard.writeText(wc.getURL()) });
    sep();
  }
  items.push({ label: 'Inspect', click: () => wc.inspectElement(p.x, p.y) });
  Menu.buildFromTemplate(items).popup({ window: win });
}

function buildMenu() {
  const mac = process.platform === 'darwin';
  const cmd = (name) => () => send('command', name);
  const template = [
    ...(mac ? [{ role: 'appMenu' }] : []),
    {
      label: 'File',
      submenu: [
        { label: 'New Tab', accelerator: 'CmdOrCtrl+T', click: cmd('new-tab') },
        { label: 'New Private Tab', accelerator: 'CmdOrCtrl+Shift+N', click: cmd('new-private-tab') },
        { label: 'Reopen Closed Tab', accelerator: 'CmdOrCtrl+Shift+T', click: cmd('reopen') },
        { label: 'Close Tab', accelerator: 'CmdOrCtrl+W', click: cmd('close-tab') },
        { type: 'separator' },
        { label: 'Open Location', accelerator: 'CmdOrCtrl+L', click: cmd('focus-address') },
        { label: 'Find on Page', accelerator: 'CmdOrCtrl+F', click: cmd('find') },
        ...(mac ? [] : [{ type: 'separator' }, { role: 'quit' }])
      ]
    },
    { role: 'editMenu' },
    {
      label: 'View',
      submenu: [
        { label: 'Reload', accelerator: 'CmdOrCtrl+R', click: cmd('reload') },
        { label: 'Back', accelerator: mac ? 'Cmd+[' : 'Alt+Left', click: cmd('back') },
        { label: 'Forward', accelerator: mac ? 'Cmd+]' : 'Alt+Right', click: cmd('forward') },
        { type: 'separator' },
        { label: 'Zoom In', accelerator: 'CmdOrCtrl+=', click: cmd('zoom-in') },
        { label: 'Zoom Out', accelerator: 'CmdOrCtrl+-', click: cmd('zoom-out') },
        { label: 'Actual Size', accelerator: 'CmdOrCtrl+0', click: cmd('zoom-reset') },
        { type: 'separator' },
        { label: 'Next Tab', accelerator: 'Ctrl+Tab', click: cmd('next-tab') },
        { label: 'Previous Tab', accelerator: 'Ctrl+Shift+Tab', click: cmd('prev-tab') },
        { type: 'separator' },
        { role: 'togglefullscreen' },
        { label: 'Developer Tools', accelerator: mac ? 'Alt+Cmd+I' : 'Ctrl+Shift+I', click: cmd('devtools') }
      ]
    },
    { role: 'windowMenu' }
  ];
  Menu.setApplicationMenu(Menu.buildFromTemplate(template));
}

let blockAds = true;

function setUpBlocking(ses) {
  ses.webRequest.onBeforeSendHeaders({ urls: ['https://accounts.google.com/*'] }, (d, callback) => {
    const h = d.requestHeaders;
    h['User-Agent'] = FIREFOX_UA;
    for (const k of Object.keys(h)) if (/^sec-ch-ua/i.test(k)) delete h[k];
    callback({ requestHeaders: h });
  });
  ses.webRequest.onBeforeRequest({ urls: BLOCK_PATTERNS }, (details, callback) => {
    callback({ cancel: blockAds && details.resourceType !== 'mainFrame' });
  });
  // Downloads go straight to the Downloads folder, no dialog.
  ses.on('will-download', (_e, item) => {
    const dir = app.getPath('downloads');
    const name = item.getFilename();
    let target = path.join(dir, name), n = 1;
    const fs = require('fs');
    while (fs.existsSync(target)) { const ext = path.extname(name); target = path.join(dir, `${path.basename(name, ext)} (${n++})${ext}`); }
    item.setSavePath(target);
    send('download', { state: 'start', name: path.basename(target) });
    item.once('done', (_ev, state) => send('download', { state, name: path.basename(target), path: target }));
  });
}

ipcMain.handle('private-partition', () => 'atlas-private-' + Date.now());
ipcMain.on('set-block-ads', (_e, on) => { blockAds = !!on; });
ipcMain.handle('clear-data', () => session.fromPartition('persist:atlas').clearStorageData());
ipcMain.on('copy', (_e, t) => { if (typeof t === 'string') clipboard.writeText(t); });
ipcMain.on('show-file', (_e, p) => { if (typeof p === 'string') shell.showItemInFolder(p); });

// Search suggestions (fetched here so the page needs no network access of its own).
ipcMain.handle('suggest', async (_e, q) => {
  try {
    const r = await net.fetch('https://duckduckgo.com/ac/?type=list&q=' + encodeURIComponent(String(q).slice(0, 200)));
    const j = await r.json();
    const list = Array.isArray(j) && Array.isArray(j[1]) ? j[1] : Array.isArray(j) ? j.map((x) => x && x.phrase).filter(Boolean) : [];
    return list.slice(0, 6);
  } catch { return []; }
});

// Auto-save: the window encrypts everything itself; this only carries the sealed data to the save server.
const SYNC_FALLBACK = 'https://atlas-sync.browser-atlas.workers.dev';
let syncBase = null;
async function syncURL() {
  if (syncBase) return syncBase;
  try {
    const r = await net.fetch('https://ninebolt-studios.github.io/Atlas-Browser/app/sync.json', { cache: 'no-store' });
    const j = await r.json();
    if (j && /^https:\/\//.test(j.url)) syncBase = j.url.replace(/\/$/, '');
  } catch {}
  return syncBase || SYNC_FALLBACK;
}
ipcMain.handle('vault', async (_e, req) => {
  try {
    const { method, id, body } = req || {};
    if (!/^[0-9a-f]{64}$/.test(id || '')) return { status: 400 };
    const put = method === 'PUT';
    const r = await net.fetch(`${await syncURL()}/v1/vault/${id}`, {
      method: put ? 'PUT' : 'GET', cache: 'no-store',
      headers: { 'Content-Type': 'application/json' },
      body: put ? JSON.stringify(body) : undefined
    });
    let json = null; try { json = await r.json(); } catch {}
    return { status: r.status, json };
  } catch { return { status: 0 }; }
});

// Tell the window when a newer build is out.
ipcMain.handle('check-update', async () => {
  try {
    const mine = require('./build.json').sha;
    const r = await net.fetch('https://api.github.com/repos/Ninebolt-Studios/Atlas-Browser/releases/tags/atlas-desktop', { headers: { 'User-Agent': 'Atlas' } });
    const j = await r.json();
    return !!(mine && j.target_commitish && j.target_commitish !== mine);
  } catch { return false; }
});

app.whenReady().then(() => {
  setUpBlocking(session.fromPartition('persist:atlas'));
  app.on('session-created', (ses) => setUpBlocking(ses));
  buildMenu();
  createWindow();
  app.on('activate', () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
});

app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
