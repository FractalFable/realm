#!/usr/bin/env node
// Tests apps/grimoire/web/offline_worker.js in a real browser, with a tiny app
// in place of Grimoire: updates, broken updates, and servers that are gone, hang,
// or have an older version. test_deploy_grimoire.sh runs it before it builds.
//
//   node scripts/test_offline_worker.mjs
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';

const { chromium } = createRequire(import.meta.url)('playwright');
const worker = readFileSync(new URL('../apps/grimoire/web/offline_worker.js', import.meta.url), 'utf8');
const hash = (text) => createHash('sha256').update(text).digest('hex').slice(0, 8);

/** The files of a version, listed as `flutter build web --web-content-hash` does. */
function build(version, script = worker) {
  const main = `document.title += ' main ${version}'; navigator.serviceWorker.register('offline_worker.js');`;
  const files = {
    [`main.${hash(main)}.js`]: main,
    'flutter_bootstrap.js': `document.title = 'start ${version}'; const s = document.createElement('script'); s.src = 'main.${hash(main)}.js'; document.head.append(s);`,
    'index.html': '<!DOCTYPE html><title></title><link rel="icon" href="data:,"><script src="flutter_bootstrap.js"></script>',
    'canvaskit/canvaskit.wasm': `renderer ${version}`,
    'canvaskit/wimp.wasm': 'another renderer',
    'fonts/notocoloremoji/v1/a.woff2': 'emoji',
    'fonts/notosansthai/v1/a.woff2': 'Thai',
    'offline_worker.js': script,
  };
  const entries = Object.entries(files).map(([url, text]) => ({ url, hash: hash(text), urlHashed: url.includes(hash(text)) }));
  return { ...files, 'precache_manifest.json': JSON.stringify({ version: 1, entries }) };
}

let files = build('one');
let state = 'up';
let rules = 'first';
let slow = null; // A file that takes 6 seconds.
const types = { js: 'text/javascript', html: 'text/html', json: 'application/json' };
const server = createServer((request, response) => {
  if (state === 'gone') return request.socket.destroy();
  if (state === 'hangs') return;
  const path = request.url.slice(1);
  if (path.startsWith('api/')) return response.end('an answer');
  if (path.startsWith('branding/')) return response.end('a file of the owner');
  if (path.startsWith('windows/')) return response.end('the app for Windows');
  const name = path in files ? path : 'index.html'; // As Caddy does.
  response.writeHead(200, { 'content-type': types[name.split('.').pop()] ?? 'application/octet-stream', 'x-rules': rules });
  setTimeout(() => response.end(files[name]), name === slow ? 6000 : 0);
});
await new Promise((done) => server.listen(0, '127.0.0.1', done));
const address = `http://127.0.0.1:${server.address().port}/`;

const browser = await chromium.launch({ channel: process.env.PREVIEW_CHANNEL });
try {
  const context = await browser.newContext();
  let page = await context.newPage();
  const open = async (title) => {
    const start = Date.now();
    const response = await page.goto(address);
    await page.waitForFunction((title) => document.title === title, title, { timeout: 5000 }).catch(async () => {
      throw new Error(`"${await page.title()}" instead of "${title}"`);
    });
    return { seconds: (Date.now() - start) / 1000, rules: response.headers()['x-rules'] };
  };
  const has = (path) => page.evaluate(async (path) => Boolean(await caches.match(path)), path);
  // Not page.waitForFunction, which takes the promise of an async check for a yes.
  const until = async (check, problem) => {
    for (const end = Date.now() + 30000; !(await check()); await page.waitForTimeout(50)) {
      assert(Date.now() < end, problem);
    }
  };
  const load = (path) => page.evaluate((path) => fetch(path).then((r) => r.text(), () => 'failed'), path);

  await open('start one main one');
  await page.evaluate(() => navigator.serviceWorker.ready);
  await page.waitForFunction(() => navigator.serviceWorker.controller);
  assert(await has('fonts/notocoloremoji/v1/a.woff2'), 'emoji are not kept');
  assert(!(await has('fonts/notosansthai/v1/a.woff2')), 'every font is kept');
  assert(!(await has('canvaskit/wimp.wasm')), 'every renderer is kept');
  await load('fonts/notosansthai/v1/a.woff2');
  assert.equal(await load('api/notes'), 'an answer');
  const opened = await page.goto(`${address}branding/cards.json`);
  assert.equal(await opened.text(), 'a file of the owner', 'the app opened in place of a file');
  const app = await page.goto(`${address}windows/update.json`);
  assert.equal(await app.text(), 'the app for Windows', 'the app opened in place of the one for Windows');
  await open('start one main one');

  state = 'gone';
  await open('start one main one');
  assert.equal(await load('fonts/notosansthai/v1/a.woff2'), 'Thai', 'a font that was used is not kept');
  assert.equal(await load('api/notes'), 'failed', 'the worker answered for the API');

  state = 'hangs';
  const { seconds } = await open('start one main one');
  assert(seconds < 6, `a server that hangs took ${seconds} s`);

  // Ends the update that waits. The next page would still share it.
  state = 'up';
  server.closeAllConnections();
  await until(() => page.evaluate(async () => !(await navigator.locks.query()).held.length), 'an update never ends');
  await page.waitForTimeout(100);

  // A new version is there at once, and so are new rules without one.
  const [old] = Object.keys(files);
  files = build('two');
  await open('start two main two');
  rules = 'second';
  assert.equal((await open('start two main two')).rules, 'second');
  state = 'gone';
  await open('start two main two');

  // The list of the next version is there, but not all of its files.
  state = 'up';
  const [main] = Object.keys(build('three'));
  files = build('three');
  delete files[main];
  await open('start two main two');
  files = build('three');
  await open('start three main three');
  assert(!(await has(old)), 'the first version is still kept');

  // An update that takes long: the page that is open stays with its version.
  files = build('four');
  slow = Object.keys(files)[0];
  await open('start three main three');
  await until(() => has(slow), 'an update that takes long never ends');
  await page.waitForTimeout(300);
  assert.equal(await load('canvaskit/canvaskit.wasm'), 'renderer three', 'the page mixes two versions');
  await open('start four main four');
  assert.equal(await load('canvaskit/canvaskit.wasm'), 'renderer four');

  // One that breaks off changes nothing, whatever the server has afterwards.
  const four = files;
  files = build('five');
  files[Object.keys(files)[0]] = 'half of it';
  await open('start four main four');
  files = four;
  await open('start four main four');
  assert.equal(await load('canvaskit/canvaskit.wasm'), 'renderer four', 'a broken update has left something');

  // A new worker starts while the old one still updates, and then the connection
  // is gone. What the old one got must be complete.
  const current = () => page.evaluate(async () => (await (await caches.open('realm-app')).match('current')).text());
  const before = await current();
  files = build('six', `${worker}\n// Changed.`);
  slow = Object.keys(files)[0];
  await open('start four main four');
  await until(async () => (await current()) !== before, 'the old worker does not update');
  state = 'gone';
  server.closeAllConnections();
  await open('start six main six');

  // A new worker leaves the open pages to the old one, which updates the app too.
  const six = await current();
  state = 'up';
  files = build('seven', `${worker}\n// Changed again.`);
  slow = Object.keys(files)[0];
  await open('start six main six');
  const waits = () => page.evaluate(async () => {
    const { installing, waiting } = await navigator.serviceWorker.getRegistration();
    return Boolean(!installing && waiting);
  });
  await until(async () => (await current()) !== six && (await waits()), 'no new worker waits: it took over while a page was open');
  assert.equal(await load('canvaskit/canvaskit.wasm'), 'renderer six', 'a new worker mixes two versions');
  slow = null;
  await open('start seven main seven');
  assert(await waits(), 'a new worker took over when a page was opened again');
  await page.close();
  page = await context.newPage();
  await open('start seven main seven');
  assert(!(await waits()), 'a new worker never takes over');

  // A page that stays open hears of new versions, and keeps its own files until
  // it loads again, however many come meanwhile.
  const ask = () => page.evaluate(() => new Promise((answer) => {
    const { port1, port2 } = new MessageChannel();
    port1.onmessage = ({ data }) => answer(data);
    navigator.serviceWorker.controller.postMessage('update', [port2]);
  }));
  assert.equal(await ask(), false, 'a new version without one');
  for (const version of ['eight', 'nine', 'ten']) {
    files = build(version, files['offline_worker.js']);
    assert.equal(await ask(), true, `an open page does not hear of version ${version}`);
  }
  assert.equal(await load('canvaskit/canvaskit.wasm'), 'renderer seven', 'an open page lost its version');
  state = 'gone';
  assert.equal(await ask(), true, 'a version that is there is forgotten without a connection');
  state = 'up';
  await open('start ten main ten');
  assert.equal(await ask(), false, 'the page has the new version and still asks for it');

  // An older server without a list: the browser must not stay with this version.
  files = build('older');
  delete files['precache_manifest.json'];
  files[Object.keys(files)[0]] = files[Object.keys(files)[0]].replace(/navigator.*/, '');
  await open('start older main older');
  await open('start older main older');
  assert.equal(await page.evaluate(() => navigator.serviceWorker.getRegistrations().then((all) => all.length)), 0);
  console.log('WORKER_OK: updates, broken updates, and servers that are gone, hang, or are older');
} catch (error) {
  console.error(`WORKER_FAILED: ${error.message}`);
  process.exitCode = 1;
} finally {
  await browser.close();
  server.closeAllConnections();
  server.close();
}
