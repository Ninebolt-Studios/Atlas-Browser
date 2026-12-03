// The only bridge between the Atlas window and the app: menu commands and "open in a new tab".
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('atlas', {
  platform: process.platform,
  onCommand: (fn) => ipcRenderer.on('command', (_e, name) => fn(name)),
  onOpenTab: (fn) => ipcRenderer.on('open-tab', (_e, url) => fn(url)),
  privatePartition: () => ipcRenderer.invoke('private-partition'),
  setBlockAds: (on) => ipcRenderer.send('set-block-ads', on),
  clearData: () => ipcRenderer.invoke('clear-data'),
  onSearchTab: (fn) => ipcRenderer.on('search-tab', (_e, text) => fn(text)),
  onDownload: (fn) => ipcRenderer.on('download', (_e, d) => fn(d)),
  showFile: (p) => ipcRenderer.send('show-file', p),
  suggest: (q) => ipcRenderer.invoke('suggest', q),
  checkUpdate: () => ipcRenderer.invoke('check-update'),
  vault: (req) => ipcRenderer.invoke('vault', req),
  copy: (text) => ipcRenderer.send('copy', text)
});
