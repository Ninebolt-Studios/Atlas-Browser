// Atlas for Windows and Mac: a small tabbed browser. The window is a black shell (ui/index.html);
// each tab is a <webview>. This file sets up the window, menus, shortcuts and ad blocking.
const { app, BrowserWindow, Menu, session, shell, ipcMain } = require('electron');
const path = require('path');

// Identify as plain Chrome so sites (like Google sign-in) treat Atlas as a normal browser.
app.userAgentFallback = app.userAgentFallback
  .replace(/\sElectron\/\S+/, '')
  .replace(/\satlas(-browser)?\/\S+/i, '');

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
const isBlocked = (host) => BLOCKED.some((d) => host === d || host.endsWith('.' + d));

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
    backgroundColor: '#000000',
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
});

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
  ses.webRequest.onBeforeRequest({ urls: ['http://*/*', 'https://*/*'] }, (details, callback) => {
    let block = false;
    try {
      if (blockAds && details.resourceType !== 'mainFrame') block = isBlocked(new URL(details.url).hostname);
    } catch {}
    callback({ cancel: block });
  });
}

ipcMain.handle('private-partition', () => 'atlas-private-' + Date.now());
ipcMain.on('set-block-ads', (_e, on) => { blockAds = !!on; });
ipcMain.handle('clear-data', () => session.fromPartition('persist:atlas').clearStorageData());

app.whenReady().then(() => {
  setUpBlocking(session.fromPartition('persist:atlas'));
  app.on('session-created', (ses) => setUpBlocking(ses));
  buildMenu();
  createWindow();
  app.on('activate', () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
});

app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
