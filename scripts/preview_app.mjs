#!/usr/bin/env node
// Builds a Flutter app for web, opens it in Chromium, optionally drives it, and
// saves screenshots. Exits 1 on any console error, uncaught exception, or
// missing tap target, so it doubles as runtime proof (0 LLM tokens).
//
// Usage: node scripts/preview_app.mjs <app> [options]
//   --tap <id>         Click a Semantics(identifier: ...) node; repeatable, in order
//   --right-tap <id>   Click it with the right mouse button; repeatable, in order with --tap
//   --scroll <id>=<n>  Turn the mouse wheel over it by n notches, up if n is negative; repeatable, in order with --tap
//   --type <id>=<text> Fill a text field by identifier; repeatable, in order with --tap
//   --pick <id>=<path>  Click a node that asks for a file, and give it this file or folder; repeatable
//   --expect <text>    Fail unless this text is in the semantics tree at the end; repeatable
//   --absent <text>    Fail if this text is in the semantics tree at the end; repeatable
//   --api <url>        Forward /api/ to this running server, as Caddy does in production
//   --cards <folder>   Corsair only: play with the cards and pictures of this folder, through its bin/serve.dart
//   --path <path>      Route to open (default /)
//   --page <path>      Path of the page itself, before the #, as in a QR link (default /)
//   --all              Shoot phone + desktop in light + dark, and a small and a sideways phone,
//                      and a full HD screen in light + dark (default: phone light)
//   --large            Shoot only a full HD screen, 1920x1080, in light + dark
//   --edges            Shoot a phone with round corners and a bar at the bottom, upright and sideways, and
//                      fail if a control is under them
//   --list             Print the identifiers on the page
//   --no-build         Reuse the previous build
//   --name <folder>    Save screenshots in build/preview/<app>/<folder>
// PREVIEW_CHANNEL=chrome uses the installed Chrome, as CI does, instead of Playwright's Chromium.
import { spawn, spawnSync } from 'node:child_process';
import { createReadStream, existsSync, mkdirSync, readdirSync, statSync } from 'node:fs';
import { createServer, request as httpRequest } from 'node:http';
import { createRequire } from 'node:module';
import { extname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { stripVTControlCharacters } from 'node:util';

const root = resolve(fileURLToPath(import.meta.url), '../..');
const runnable = () =>
  readdirSync(join(root, 'apps')).filter((d) => existsSync(join(root, 'apps', d, 'web/index.html')));

function fail(message) {
  console.error(`PREVIEW_FAILED: ${message}`);
  process.exit(1);
}

const args = process.argv.slice(2);
const opts = { steps: [], expect: [], absent: [], page: '/', path: '/', api: null, cards: null, name: '', all: false, large: false, edges: false, list: false, build: true };
let app;
while (args.length) {
  const arg = args.shift();
  const value = () => args.shift() ?? fail(`${arg} needs a value`);
  if (arg === '--tap') opts.steps.push({ id: value() });
  else if (arg === '--right-tap') opts.steps.push({ id: value(), button: 'right' });
  else if (arg === '--scroll') {
    const [id, notches] = value().split('=');
    if (!id || !Number.isInteger(Number(notches)) || Number(notches) === 0) fail('--scroll needs <id>=<notches>');
    opts.steps.push({ id, notches: Number(notches) });
  } else if (arg === '--type') {
    const [id, ...text] = value().split('=');
    if (!id || !text.length) fail('--type needs <id>=<text>');
    opts.steps.push({ id, text: text.join('=') });
  } else if (arg === '--pick') {
    const [id, ...path] = value().split('=');
    const file = resolve(root, path.join('='));
    if (!id || !path.length || !existsSync(file)) fail('--pick needs <id>=<path of a file or folder>');
    opts.steps.push({ id, file });
  } else if (arg === '--expect') opts.expect.push(value());
  else if (arg === '--absent') opts.absent.push(value());
  else if (arg === '--api') opts.api = value();
  else if (arg === '--cards') opts.cards = resolve(value());
  else if (arg === '--name') opts.name = value();
  else if (arg === '--path') opts.path = value();
  else if (arg === '--page') opts.page = value();
  else if (arg === '--all') opts.all = true;
  else if (arg === '--large') opts.large = true;
  else if (arg === '--edges') opts.edges = true;
  else if (arg === '--list') opts.list = true;
  else if (arg === '--no-build') opts.build = false;
  else if (!arg.startsWith('-') && !app) app = arg;
  else fail(`unknown argument ${arg}`);
}
if (!runnable().includes(app)) fail(`pick an app: ${runnable().join(', ')}`);

if (opts.cards) {
  if (app !== 'corsair') fail('--cards is for corsair');
  if (opts.api) fail('use --cards or --api, not both');
  if (!existsSync(join(opts.cards, 'bin/serve.dart'))) fail(`no bin/serve.dart in ${opts.cards}`);
}
if (opts.all && opts.large) fail('--all has the large screen already');
if (opts.edges && (opts.all || opts.large)) fail('--edges has its own screens');

let chromium;
try {
  ({ chromium } = createRequire(import.meta.url)('playwright'));
} catch {
  fail('Playwright not found. Install it once: npm i -g playwright && npx playwright install chromium, then set NODE_PATH to `npm root -g`.');
}

const appDir = join(root, 'apps', app);
const webDir = join(appDir, 'build/web');
if (opts.build) {
  // Debug mode keeps assertions and layout-overflow errors, which release hides.
  const build = spawnSync(
    'flutter',
    ['build', 'web', '--debug', '--no-web-resources-cdn', '--no-wasm-dry-run'],
    { cwd: appDir, encoding: 'utf8', shell: process.platform === 'win32' },
  );
  if (build.status !== 0) {
    fail(`build\n${`${build.stdout}${build.stderr}`.split('\n').slice(-30).join('\n')}`);
  }
} else if (!existsSync(webDir)) fail('no previous build; drop --no-build');

let cards;
if (opts.cards) {
  const probe = createServer().listen(0, '127.0.0.1');
  await new Promise((done) => probe.once('listening', done));
  const { port } = probe.address();
  await new Promise((done) => probe.close(done));
  cards = spawn('dart', ['run', 'bin/serve.dart', `${port}`], { cwd: opts.cards, stdio: ['ignore', 'ignore', 'pipe'] });
  let errors = '';
  cards.stderr.on('data', (data) => (errors += data));
  cards.on('error', (e) => (errors += e.message));
  process.on('exit', () => cards.kill());
  for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => process.exit(1));
  opts.api = `http://localhost:${port}`;
  const isThere = () => fetch(`${opts.api}/api/v1/corsair/card-pack`).then((r) => r.ok, () => false);
  let tries = 90; // The first start gets its packages.
  while (!(await isThere())) {
    if (cards.exitCode !== null || !--tries) fail(`the cards are not served\n${errors.slice(-1500)}`);
    await new Promise((done) => setTimeout(done, 1000));
  }
}

const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css',
};
const server = createServer((req, res) => {
  if (opts.api && req.url.startsWith('/api/')) {
    const { host: _, ...headers } = req.headers;
    const upstream = httpRequest(new URL(req.url, opts.api), { method: req.method, headers }, (r) => {
      res.writeHead(r.statusCode, r.headers);
      r.pipe(res);
    });
    upstream.on('error', () => res.writeHead(502).end());
    return req.pipe(upstream);
  }
  const path = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  let file = resolve(join(webDir, path));
  if (file !== webDir && !file.startsWith(webDir + sep)) return res.writeHead(403).end();
  if (!existsSync(file) || statSync(file).isDirectory()) {
    if (extname(file)) return res.writeHead(404).end();
    file = join(webDir, 'index.html'); // Client-side route.
  }
  res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' });
  createReadStream(file).pipe(res);
});
await new Promise((done) => server.listen(0, '127.0.0.1', done));
// Not 127.0.0.1, because a card server gives its pictures only to pages of localhost.
const url = `http://localhost:${server.address().port}${opts.page}#${opts.path}`; // Apps use Flutter's default hash routing.

const phone = { name: 'phone', width: 390, height: 844 };
const desktop = { name: 'desktop', width: 1280, height: 800 };
const large = ['light', 'dark'].map((scheme) => ({ name: 'large', width: 1920, height: 1080, scheme }));
// What an iPhone reports to an app on its Home Screen. The bar with the clock is not part of the page.
const edged = [
  { name: 'edges', width: 393, height: 793, scheme: 'dark', insets: { top: 0, right: 0, bottom: 34, left: 0 } },
  { name: 'edges-sideways', width: 852, height: 393, scheme: 'dark', insets: { top: 0, right: 59, bottom: 21, left: 59 } },
];
const shots = opts.edges ? edged : opts.large ? large : opts.all
  ? [phone, desktop].flatMap((v) => ['light', 'dark'].map((scheme) => ({ ...v, scheme }))).concat(
      { name: 'small', width: 320, height: 568, scheme: 'light' },
      { name: 'sideways', width: 667, height: 375, scheme: 'light' },
      ...large,
    )
  : [{ ...phone, scheme: 'light' }];
const outDir = join(root, 'build/preview', app, opts.name);
mkdirSync(outDir, { recursive: true });

const problems = [];
// The full browser: Playwright's default is a smaller one, which let a flow pass here that failed in CI (#722).
const browser = await chromium.launch({ channel: process.env.PREVIEW_CHANNEL ?? 'chromium' });
try {
  for (const { name, width, height, scheme, insets } of shots) {
    const label = `${name}-${scheme}`;
    const page = await browser.newPage({ viewport: { width, height }, colorScheme: scheme });
    if (insets) {
      const devtools = await page.context().newCDPSession(page);
      await devtools.send('Emulation.setSafeAreaInsetsOverride', { insets });
    }
    page.on('pageerror', (e) => problems.push(`${label}: ${e.message}`));
    page.on('console', (m) => {
      // A card server has nothing else, such as accounts.
      if (opts.cards && m.text().includes('404') && m.location().url.includes('/api/')) return;
      if (m.type() === 'error' || m.text().includes('EXCEPTION CAUGHT')) {
        problems.push(`${label}: ${m.text().slice(0, 600)}`);
      }
    });
    try {
      await page.goto(url);
      // Flutter paints to a canvas; its semantics tree is the DOM we can drive.
      const enable = page.locator('flt-semantics-placeholder');
      await enable.waitFor({ state: 'attached', timeout: 45000 });
      await enable.evaluate((node) => node.click());
      const node = (id) => page.locator(`[flt-semantics-identifier="${id}"]`).first();
      await page.locator('flt-semantics').first().waitFor({ state: 'attached', timeout: 10000 });
      for (const { id, text, file, button, notches } of opts.steps) {
        const target = node(id);
        const chooser = file && page.waitForEvent('filechooser', { timeout: 15000 });
        chooser?.catch(() => {}); // Reported below, unless the tap failed first.
        await target.waitFor({ state: 'attached', timeout: 5000 }).catch(() => {
          throw new Error(`identifier not found: ${id} (see --list)`);
        });
        // A button is a child of the node with its identifier, so Playwright does not see that it is
        // still off, such as while a bot thinks. A tap would do nothing, and nobody would know.
        await page.waitForFunction(
          (name) => {
            // Looked up each time, because Flutter can put a new node in its place.
            const element = document.querySelector(`[flt-semantics-identifier="${CSS.escape(name)}"]`);
            return element && !element.matches('[aria-disabled=true]') && !element.querySelector(':scope > [aria-disabled=true]');
          },
          id,
          { timeout: 15000 },
        ).catch(() => {
          throw new Error(`cannot be used: ${id}`);
        });
        // One behind a bar at the edge counts as visible, so nothing scrolls to it. This only looks
        // if a click would work: a click that is late can have worked, and a second one undoes it.
        await target.click({ trial: true, timeout: 2500 }).catch(() =>
          target.evaluate((element) => element.scrollIntoView({ block: 'center' })),
        );
        if (notches) {
          const box = await target.boundingBox();
          await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
          for (let i = 0; i < Math.abs(notches); i++) {
            await page.mouse.wheel(0, 100 * Math.sign(notches));
            await page.waitForTimeout(100);
          }
          continue;
        }
        await target.click({ timeout: 15000, button });
        if (text !== undefined) {
          await page.waitForTimeout(150); // Flutter empties the field once it has the focus.
          await page.keyboard.insertText(text);
        }
        if (file) {
          const chosen = await chooser;
          // Chrome cancels the choice of a folder on a page as narrow as a phone.
          const isWidened = width < 600 && statSync(file).isDirectory();
          if (isWidened) await page.setViewportSize({ width: 600, height });
          await chosen.setFiles(file);
          if (isWidened) await page.setViewportSize({ width, height });
        }
        // Something new takes no tap for up to 400 ms, so that nobody chooses it by a double tap.
        await page.waitForTimeout(500);
      }
      await page.waitForTimeout(500);
      const readTree = () =>
        page.evaluate(() => {
          const host = document.querySelector('flt-semantics-host') ?? document.body;
          const labels = [...host.querySelectorAll('[aria-label]')].map((n) => n.getAttribute('aria-label'));
          const ids = [...host.querySelectorAll('[flt-semantics-identifier]')].map((n) =>
            n.getAttribute('flt-semantics-identifier'),
          );
          const values = [...document.querySelectorAll('input, textarea')].map((n) => n.value);
          return { text: [host.textContent, ...labels, ...values].join('\n'), ids };
        });
      let tree = await readTree();
      // A result may take a moment, such as an answer of the server.
      for (let i = 0; i < 30 && !opts.expect.every((text) => tree.text.includes(text)); i++) {
        await page.waitForTimeout(300);
        tree = await readTree();
      }
      for (const text of opts.expect) {
        if (!tree.text.includes(text)) problems.push(`${label}: text not found: ${text}`);
      }
      for (const text of opts.absent) {
        if (tree.text.includes(text)) problems.push(`${label}: text should be gone: ${text}`);
      }
      if (insets) {
        const covered = await page.evaluate(({ top, right, bottom, left }) =>
          [...document.querySelectorAll('flt-semantics[flt-tappable], flt-semantics[role=button]')].flatMap((element) => {
            const box = element.getBoundingClientRect();
            // What closes a dialog is as large as the page.
            if (box.width > innerWidth * 0.9 && box.height > innerHeight * 0.9) return [];
            const strips = [
              [0, 0, innerWidth, top], [0, 0, left, innerHeight],
              [0, innerHeight - bottom, innerWidth, innerHeight], [innerWidth - right, 0, innerWidth, innerHeight],
            ];
            const isCovered = strips.some(([x1, y1, x2, y2]) => {
              const [l, r] = [Math.max(box.left, x1), Math.min(box.right, x2)];
              const [t, b] = [Math.max(box.top, y1), Math.min(box.bottom, y2)];
              // A few pixels do no harm. Nothing is there for one that is scrolled out of its list.
              return r - l > 4 && b - t > 4 && element.contains(document.elementFromPoint((l + r) / 2, (t + b) / 2));
            });
            const name = element.closest('[flt-semantics-identifier]')?.getAttribute('flt-semantics-identifier');
            return isCovered ? [name ?? element.textContent.slice(0, 60)] : [];
          }), insets);
        for (const id of covered) problems.push(`${label}: under the edge of the phone: ${id}`);
      }
      if (opts.list) console.log(`${label} identifiers: ${[...new Set(tree.ids)].join(', ') || '(none)'}`);
    } catch (e) {
      // All of it: the log of a click says what was in its way.
      problems.push(`${label}: ${stripVTControlCharacters(e.message)}`);
    }
    const file = join(outDir, `${label}.png`);
    await page.screenshot({ path: file });
    console.log(file);
    await page.close();
  }
} finally {
  await browser.close();
  server.close();
  cards?.kill();
}
if (problems.length) fail(`${problems.length} problem(s)\n${problems.join('\n')}`);
console.log(`PREVIEW_OK: ${app}`);
// An answer of the server that came after its page closed would keep Node alive, until the server
// drops that connection: Dart's does so after 2 to 4 minutes.
process.exit(0);
