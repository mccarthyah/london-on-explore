// GitHub Pages service worker for London on Explore.
// Generated from tools/sw.template.js by tools/publish_pages.sh.
//
// Why this exists: an iOS Home Screen web app does not revalidate its launch URL,
// so a redeploy can stay invisible for a very long time no matter how hard you
// pull-to-refresh. Registering this worker with updateViaCache:'none' forces the
// browser to re-check sw.js on every load; the worker then network-firsts the
// shell and caches the big engine files under a build-versioned key. A new build
// therefore becomes visible on the next launch instead of the next cache purge.
const BUILD = "9f3bc14d-76149bwff9a";
const STORE = "loe-" + BUILD;

self.addEventListener("install", function () {
  self.skipWaiting();
});

self.addEventListener("activate", function (e) {
  e.waitUntil((async function () {
    const keys = await caches.keys();
    for (const k of keys) {
      if (k !== STORE) await caches.delete(k); // drop every previous build
    }
    await self.clients.claim();
  })());
});

self.addEventListener("fetch", function (e) {
  const req = e.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  const path = url.pathname;

  // The shell and the version probe must never come from cache: they are the only
  // way a new deploy becomes discoverable.
  if (req.mode === "navigate" || path.endsWith("/build.txt")) {
    e.respondWith((async function () {
      try {
        const fresh = await fetch(req, { cache: "no-store" });
        const c = await caches.open(STORE);
        c.put(req, fresh.clone());
        return fresh;
      } catch (err) {
        const stale = await caches.match(req);
        return stale || Response.error();
      }
    })());
    return;
  }

  // Engine assets are requested as index.wasm?v=BUILD, so a new build is already a
  // new cache key: serve what we have instantly, refresh in the background.
  e.respondWith((async function () {
    const c = await caches.open(STORE);
    const hit = await c.match(req, { ignoreVary: true });
    const net = fetch(req, { cache: "no-store" })
      .then(function (r) {
        if (r && r.ok) c.put(req, r.clone());
        return r;
      })
      .catch(function () { return hit; });
    return hit || net;
  })());
});
