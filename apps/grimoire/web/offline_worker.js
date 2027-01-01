// Keeps the app on this device, so that the page opens without a connection.
// Never what comes from /api/: an app keeps what it needs of that itself. Each app
// that opens offline has a copy of this file, and check_hygiene.py compares them.
// Nor what comes from /branding/, the files of whoever runs the server, or from
// /windows/, the app for Windows.
//
// `flutter build web --web-content-hash` lists all files with their hashes in
// precache_manifest.json. While the server can be reached, opening the page
// first gets the version that it has now. Each version has a cache of its own,
// and a page gets all its files from the one that it was opened with. A build
// without that list has no worker.
//
// Nothing that has to last is in a variable: the browser stops a worker that is
// idle. A new version of this file waits until no page is open (no skipWaiting):
// if it took over while a page loads, Chrome would get that page's next files
// past both workers, or never. The old one gets new versions of the app as well.

// Says under `current` which version counts, and under `page/` and the id of a
// page which one it was opened with.
const cacheName = 'realm-app';
const manifestName = 'precache_manifest.json';
const scope = self.registration.scope;
const urlOf = (path) => new URL(path, scope).href;

// Flutter's other renderers, which flutter_bootstrap.js does not use, and the
// fonts of all scripts. Emoji and symbols are here from the start, and the other
// fonts once a text has needed them. So does music, which is large.
const isMusic = (url) => url.endsWith('.mp3') && url.includes('/music/');
const isWanted = ({ url }) =>
  url.startsWith('canvaskit/') ? /^canvaskit\/canvaskit\.(js|wasm)$/.test(url)
  : url.startsWith('fonts/') ? /^fonts\/(notocoloremoji|notosanssymbols2?|notosansmath)\//.test(url)
  : url !== 'offline_worker.js' && !isMusic(url);

// Only one update runs at a time, so one that hangs must end for the next.
const ask = (path, seconds) => fetch(urlOf(path), { cache: 'no-cache', signal: AbortSignal.timeout(seconds * 1000) });
const get = async (path) => {
  const response = await ask(path, 120);
  if (!response.ok) throw new Error(`${path}: ${response.status}`);
  return response;
};

/** The server has a build without a list again, such as an older version. */
class NoList extends Error {}

/** The first 8 digits of its SHA-256, as Flutter writes them. */
async function hashOf(response) {
  const digest = await crypto.subtle.digest('SHA-256', await response.clone().arrayBuffer());
  return [...new Uint8Array(digest).slice(0, 4)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}

let updating;

/**
 * Gets the version that the server has now, all of it or nothing. A new version
 * of this file is another worker that updates as well, so the lock is for both.
 */
const update = () => (updating ??= navigator.locks.request(cacheName, getUpdate).finally(() => (updating = undefined)));

async function versionOf(name) {
  const version = await (await caches.open(cacheName)).match(urlOf(name));
  return version && (await version.text());
}
const setVersion = async (name, version) => (await caches.open(cacheName)).put(urlOf(name), new Response(version));

/** The versions that the open pages were opened with. */
async function usedVersions() {
  const pages = await self.clients.matchAll({ includeUncontrolled: true });
  return Promise.all(pages.map(({ id }) => versionOf(`page/${id}`)));
}

async function getUpdate() {
  const list = await ask(manifestName, 20);
  // For a name that is not there, the server sends the page.
  if (list.status === 404 || (list.ok && list.headers.get('content-type')?.startsWith('text/html'))) {
    // Otherwise this device would keep its version for good.
    for (const name of await caches.keys()) if (name.startsWith(cacheName)) await caches.delete(name);
    throw new NoList();
  }
  if (!list.ok) throw new Error(`${manifestName}: ${list.status}`);
  const version = `${cacheName}-${await hashOf(list)}`;
  const { entries } = await list.json();

  // In the middle of an update, the server may still have an old file, or the
  // page in place of a missing one.
  const load = async ({ url, hash }) => {
    const response = await get(url);
    if ((await hashOf(response)) !== hash) throw new Error(`${url} does not fit`);
    return response;
  };
  const page = await load(entries.find(({ url }) => url === 'index.html'));
  const before = await versionOf('current');
  if (version === before) {
    // This page has rules for what may run in it, which come from the server's
    // settings. So it is replaced also when the app is the same.
    await (await caches.open(version)).put(urlOf('index.html'), page);
    return;
  }

  await caches.delete(version); // What an update that was interrupted has left.
  const [old, next] = [before && (await caches.open(before)), await caches.open(version)];
  const known = old && (await old.match(urlOf(manifestName)));
  const hashes = new Map(known ? (await known.json()).entries.map(({ url, hash }) => [url, hash]) : []);
  await Promise.all(
    entries.map(async (entry) => {
      const url = urlOf(entry.url);
      if (entry.url === 'index.html') return next.put(url, page);
      const kept = hashes.get(entry.url) === entry.hash && (await old.match(url));
      if (kept || isWanted(entry)) await next.put(url, kept || (await load(entry)));
    }),
  );
  await next.put(urlOf(manifestName), new Response(JSON.stringify({ entries })));
  await setVersion('current', version);
  // The version before goes one update later, since a page may be opening with
  // it. Others stay for as long as a page is open that uses them.
  const needed = new Set([version, before, ...(await usedVersions())]);
  for (const name of await caches.keys()) {
    if (name.startsWith(`${cacheName}-`) && !needed.has(name)) await caches.delete(name);
  }
  const notes = await caches.open(cacheName);
  for (const request of await notes.keys()) {
    if (!needed.has(await (await notes.match(request)).text())) await notes.delete(request);
  }
}

const after = (seconds) => new Promise((done) => setTimeout(done, seconds * 1000));

async function openPage(event) {
  // Without an answer the version here is as good as any. A new one may take
  // longer, and is then there the next time.
  const updated = update().catch((error) => error);
  event.waitUntil(updated);
  if ((await Promise.race([updated, after(4)])) instanceof NoList) {
    await self.registration.unregister();
    return fetch(event.request);
  }
  const version = await versionOf('current');
  if (!version) return fetch(event.request);
  // A full disk must not keep the page from opening.
  await setVersion(`page/${event.resultingClientId}`, version).catch(() => {});
  return (await (await caches.open(version)).match(urlOf('index.html'))) ?? fetch(event.request);
}

async function getFile(event) {
  const { request } = event;
  const version = (await versionOf(`page/${event.clientId}`)) ?? (await versionOf('current'));
  if (!version) return fetch(request);
  const cache = await caches.open(version);
  const kept = await cache.match(request.url);
  if (kept) return kept;
  const response = await fetch(request);
  if (response.ok && (request.url.startsWith(urlOf('fonts/')) || isMusic(request.url))) {
    event.waitUntil(cache.put(request.url, response.clone()).catch(() => {}));
  }
  return response;
}

/**
 * A page asks for a new version while it is open. The answer says whether there
 * is one, complete on this device, that it gets when it loads again.
 */
async function answerPage({ source, ports: [port] }) {
  let isNew = false;
  try {
    // The first page of all was opened without a worker.
    const name = `page/${source.id}`;
    const opened = (await versionOf(name)) ?? (await versionOf('current'));
    if (opened) await setVersion(name, opened);
    // Without a connection, one that came before still counts.
    await update().catch(() => {});
    isNew = Boolean(opened) && opened !== (await versionOf('current'));
  } catch {
    // The browser may refuse its storage. The page asks again.
  }
  port.postMessage(isNew);
}

self.addEventListener('install', (event) => event.waitUntil(update()));
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));
self.addEventListener('message', (event) => {
  if (event.data === 'update' && event.ports.length) event.waitUntil(answerPage(event));
});
self.addEventListener('fetch', (event) => {
  const { method, mode, url } = event.request;
  if (method !== 'GET' || !url.startsWith(scope) || url.startsWith(urlOf('api/')) || ['branding/', 'windows/'].some((path) => url.startsWith(urlOf(path)))) return;
  // A browser may refuse the worker its storage. Then the server has to do.
  event.respondWith((mode === 'navigate' ? openPage(event) : getFile(event)).catch(() => fetch(event.request)));
});
