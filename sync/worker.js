// Atlas Sync: stores one encrypted "vault" per sync code.
// The browser encrypts everything with a key made from the sync code before sending it,
// and sends only a hash of the code as the vault id, so this server can't read anything.
const ORIGINS = [/^https:\/\/ninebolt-studios\.github\.io$/, /^https:\/\/atlas\.[a-z0-9-]+\.workers\.dev$/, /^https:\/\/(atlas|atlasbrowser|atlas-browser)[a-z0-9-]*\.pages\.dev$/, /^https:\/\/atlas-ninebolt\.netlify\.app$/, /^http:\/\/localhost(:\d+)?$/];
const MAX_BYTES = 2_000_000;

function cors(req) {
  const o = req.headers.get('Origin') || '';
  // "null" is the Atlas Android app's built-in pages. Vaults are end-to-end encrypted, so this exposes nothing.
  const allow = o === 'null' || ORIGINS.some((r) => r.test(o)) ? o : 'https://ninebolt-studios.github.io';
  return {
    'Access-Control-Allow-Origin': allow,
    'Access-Control-Allow-Methods': 'GET, PUT, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
    'Access-Control-Max-Age': '86400',
    'Vary': 'Origin'
  };
}
const json = (req, body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...cors(req) } });

export default {
  async fetch(req, env) {
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(req) });
    const url = new URL(req.url);
    // Google search hop for the iPhone web app: a server redirect keeps iOS from handing the
    // search to the Google app. Only Google search pages are allowed (no open redirect).
    if (url.pathname === '/go') {
      let to;
      try { to = new URL(url.searchParams.get('u') || ''); } catch { to = null; }
      if (!to || to.protocol !== 'https:' || !/^(www\.)?google\.[a-z.]{2,12}$/i.test(to.hostname) || to.pathname !== '/search')
        return new Response('Not allowed', { status: 400 });
      return new Response(null, { status: 302, headers: { Location: to.href, 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' } });
    }
    if (url.pathname === '/' || url.pathname === '/health') return json(req, { ok: true, service: 'atlas-sync' });

    const m = url.pathname.match(/^\/v1\/vault\/([0-9a-f]{64})$/);
    if (!m) return json(req, { error: 'not found' }, 404);
    const id = m[1];

    if (req.method === 'GET') {
      const row = await env.DB.prepare('SELECT data, updated FROM vaults WHERE id = ?').bind(id).first();
      return row ? json(req, row) : json(req, { error: 'no vault' }, 404);
    }

    if (req.method === 'PUT') {
      const len = Number(req.headers.get('Content-Length') || 0);
      if (len > MAX_BYTES) return json(req, { error: 'too large' }, 413);
      let body;
      try { body = await req.json(); } catch { return json(req, { error: 'bad json' }, 400); }
      const { data, updated } = body || {};
      if (typeof data !== 'string' || data.length > MAX_BYTES || !Number.isFinite(updated)) return json(req, { error: 'bad vault' }, 400);
      const row = await env.DB.prepare('SELECT updated FROM vaults WHERE id = ?').bind(id).first();
      if (row && row.updated > updated) {
        // Someone (another device) saved something newer: hand it back instead of overwriting it.
        const cur = await env.DB.prepare('SELECT data, updated FROM vaults WHERE id = ?').bind(id).first();
        return json(req, { conflict: true, ...cur }, 409);
      }
      const now = Date.now();
      await env.DB.prepare(
        'INSERT INTO vaults (id, data, updated, created) VALUES (?1, ?2, ?3, ?4) ' +
        'ON CONFLICT(id) DO UPDATE SET data = excluded.data, updated = excluded.updated'
      ).bind(id, data, updated, now).run();
      return json(req, { ok: true, updated });
    }

    if (req.method === 'DELETE') {
      await env.DB.prepare('DELETE FROM vaults WHERE id = ?').bind(id).run();
      return json(req, { ok: true });
    }

    return json(req, { error: 'method not allowed' }, 405);
  }
};
