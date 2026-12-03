// Atlas: opens instantly, even offline. Serves the saved copy first, then quietly updates it.
const CACHE = 'atlas-v14';
const SHELL = ['./', 'index.html', 'open.html', 'manifest.webmanifest', 'atlas-touch.png', 'atlas-192.png', 'atlas-512.png'];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting()));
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
      const fresh = fetch(req)
        .then((res) => { if (res.ok && res.type === 'basic') cache.put(path, res.clone()); return res; })
        .catch(() => cached);
      return cached || fresh;
    })
  );
});
