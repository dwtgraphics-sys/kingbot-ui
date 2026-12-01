// GUIDE-20: CrownBot dashboard service worker - makes the panel installable and shows device notifications.
// v2 (fast start): the panel opens at once from the copy kept on the device, and the newest version is fetched
// in the background. When it differs it is stored and the page is told ("kb-update") - the page reloads by itself
// if nobody has touched it yet, otherwise it offers the update; the next open uses it anyway.
// Pictures under assets/ are kept too. Live data (GitHub API, status, *.json, ?t=...) and videos always go
// to the network as before.
const C = "kb-shell-v2";
const PAGE = "index.html";

self.addEventListener("install", e => {
  self.skipWaiting();
  e.waitUntil(caches.open(C).then(c => c.add(new Request(PAGE, { cache: "no-cache" }))).catch(() => {}));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== C).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

async function refreshPage(clientId) {
  try {
    const fresh = await fetch(PAGE, { cache: "no-cache" });
    if (!fresh.ok) return;
    const c = await caches.open(C);
    const old = await c.match(PAGE);
    const nt = await fresh.clone().text();
    const ot = old ? await old.text() : "";
    if (nt === ot) return;
    await c.put(PAGE, fresh);
    if (!old) return;
    const list = await self.clients.matchAll({ type: "window" });
    list.forEach(w => w.postMessage({ type: "kb-update" }));
  } catch (_) {}
}

self.addEventListener("fetch", e => {
  const req = e.request;
  const u = new URL(req.url);
  if (req.method !== "GET" || u.origin !== location.origin) return;      // GitHub API etc. go straight to the network
  if (req.mode === "navigate") {
    e.respondWith((async () => {
      const c = await caches.open(C);
      const hit = await c.match(PAGE);
      if (hit) { e.waitUntil(refreshPage()); return hit; }                 // instant start, update behind it
      try { const r = await fetch(req, { cache: "no-cache" }); if (r.ok) c.put(PAGE, r.clone()); return r; }
      catch (_) { return new Response("Offline", { status: 503 }); }
    })());
    return;
  }
  // pictures under assets/ (assets/i/<hash> never changes its name): cache first
  if (!u.search && u.pathname.includes("/assets/")) {
    e.respondWith(caches.open(C).then(async c => {
      const hit = await c.match(req);
      if (hit) return hit;
      const r = await fetch(req);
      if (r.ok) c.put(req, r.clone());
      return r;
    }));
  }
});

self.addEventListener("notificationclick", e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(l => l.length ? l[0].focus() : self.clients.openWindow("./")));
});
