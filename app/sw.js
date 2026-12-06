// Atlas: opens instantly, even offline. Serves the saved copy first, then quietly updates it.
const CACHE = 'atlas-v28';
const SHELL = ['./', 'index.html', 'open.html', 'manifest.webmanifest', 'atlas-touch.png', 'atlas-192.png'];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL.map((u) => new Request(u, { cache: 'reload' })))).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  const url = new URL(req.url);
  if (req.method !== 'GET' || url.origin !== location.origin) return;
  // Each page keeps its own cache entry (the start page is "index.html"; query strings ignored).
  const base = new URL('./', self.registration.scope).pathname;
  const path = url.pathname === base ? base + 'index.html' : url.pathname;
  e.respondWith(
    caches.open(CACHE).then(async (cache) => {
      const cached = await cache.match(path, { ignoreSearch: true });
      // Pages: always try the newest version first, so updates show up right away.
      // The saved copy is only used when offline (or the network takes over 3 seconds).
      if (req.mode === 'navigate' || path.endsWith('.html')) {
        const net = fetch(req.url, { cache: 'no-store', credentials: 'same-origin' }).then((res) => { if (res.ok && res.type === 'basic') cache.put(path, res.clone()); return res; });
        if (!cached) return net;
        // A server error page (500, 404 during a deploy...) shouldn't replace a good saved copy.
        const good = net.then((res) => (res.ok ? res : cached), () => cached);
        return Promise.race([good, new Promise((r) => setTimeout(() => r(cached), 3000))]);
      }
      const fresh = fetch(req)
        .then((res) => { if (res.ok && res.type === 'basic') cache.put(path, res.clone()); return res; })
        .catch(() => cached);
      return cached || fresh;
    })
  );
});
