#!/usr/bin/env node
// The one path that has to work: an admin sets up the venue, two tables, their
// floor plan, and a keg, prints what to buy, a guest orders from the QR link with the code that
// staff have just changed, the staff see it at once and the keg has less in it,
// the guest sees how it goes, asks for the bill, moves to another table, and
// pays. Then the admin counts the cash, plans a shift, writes a recipe and two
// checklists, looks at the statistics and downloads them for the accountant, publishes an event and photos that the guest looks at,
// hosts a quiz that the guest plays, and saves the keys for online payments and
// the AI assistant, and the guest pays
// the next bill on the website. At last the admin gets a notification, connects
// a pretend till, sends a receipt again that it refused, lets the assistant add
// a delivery, and lets guests choose a size and extras, somebody without a table
// orders to take away, and the admin imports the menu from a spreadsheet and
// looks at how the server is doing, and gives the venue another name, color and
// logo, which the next guest sees, and turns events off and on again,
// and lets a guest reserve a table, who gets the answer by email. In between, a guest asks for a song, and a
// waiter takes an order for a table, removes one item from it, and takes one by
// name for somebody without a table. The admin then finds all of that in the
// activity log. A category can be ordered only at some hours. Real apps, real server, an empty Postgres that is gone afterwards, and something that plays
// Besteron, the language model and the service that delivers emails.
//
// Usage: node scripts/run_order_e2e.mjs [--no-build]
//        node scripts/run_order_e2e.mjs --deployed <address> <setup token>
// `--no-build` uses the web builds that are there, such as those of
// run_flows.mjs, and builds only what is missing. Needs the Postgres programs,
// as the server tests do. `--deployed` uses a new installation
// that is already running (see test_deploy.sh), and leaves out paying online. Saves screenshots in build/preview/order_e2e.
import { execFileSync, spawn } from 'node:child_process';
import { createECDH, randomBytes } from 'node:crypto';
import { createReadStream, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { createServer, request as httpRequest } from 'node:http';
import { createRequire } from 'node:module';
import { createServer as createNetServer } from 'node:net';
import { tmpdir } from 'node:os';
import { extname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(fileURLToPath(import.meta.url), '../..');
const serverDir = join(root, 'apps/tavern_server');
const { chromium } = createRequire(import.meta.url)('playwright');
const cleanUp = [];

const freePort = () =>
  new Promise((done) => {
    const probe = createNetServer().listen(0, '127.0.0.1', () => {
      const { port } = probe.address();
      probe.close(() => done(port));
    });
  });

/** Starts an empty Postgres and returns its address. */
async function startPostgres() {
  const versions = '/usr/lib/postgresql';
  const bin = existsSync(versions)
    ? join(versions, readdirSync(versions).sort((a, b) => b - a)[0], 'bin')
    : execFileSync('pg_config', ['--bindir'], { encoding: 'utf8' }).trim();
  const dir = mkdtempSync(join(tmpdir(), 'realm_e2e_'));
  cleanUp.push(() => rmSync(dir, { recursive: true, force: true }));
  // Postgres refuses to run as root, which is who runs this in a container.
  const isRoot = process.getuid?.() === 0;
  if (isRoot) execFileSync('chown', ['postgres', dir]);
  const run = (program, args) => {
    const command = [join(bin, program), ...args];
    if (isRoot) command.unshift('runuser', '-u', 'postgres', '--');
    execFileSync(command[0], command.slice(1), { cwd: dir, stdio: 'ignore' });
  };
  const data = join(dir, 'data');
  const port = await freePort();
  run('initdb', ['--pgdata', data, '--username', 'postgres', '--auth', 'trust', '--encoding', 'UTF8', '--locale', 'C']);
  run('pg_ctl', [
    'start', '--wait', '--pgdata', data, '--log', join(dir, 'log'),
    '--options', `-p ${port} -c listen_addresses=127.0.0.1 -c fsync=off -c unix_socket_directories=`,
  ]);
  cleanUp.push(() => run('pg_ctl', ['stop', '--pgdata', data, '--mode', 'immediate']));
  return `postgres://postgres@127.0.0.1:${port}/postgres?sslmode=disable`;
}

/** Starts Tavern's server and returns its port and the admin's setup token. */
async function startTavern(databaseUrl, besteron, messages) {
  mkdirSync(join(root, 'build'), { recursive: true });
  const exe = join(root, 'build/tavern_server_e2e');
  execFileSync('dart', ['compile', 'exe', 'bin/tavern_server.dart', '-o', exe], { cwd: serverDir, stdio: 'ignore' });
  const port = await freePort();
  const env = {
    ...process.env,
    HOST: '127.0.0.1',
    PORT: `${port}`,
    DATABASE_URL: databaseUrl,
    MIGRATIONS_DIR: join(serverDir, 'migrations'),
    AUTH_MIGRATIONS_DIR: join(root, 'packages/realm_auth/migrations'),
    REALM_MASTER_KEY: randomBytes(32).toString('base64'),
    PUBLIC_URL: publicUrl,
    BESTERON_STAND_IN: besteron,
    MESSAGES_STAND_IN: messages,
    TAKEAWAY: 'true',
    TIME_ZONE: 'Europe/London',
    VENUE_CODE: 'true',
    SONG_REQUESTS: 'true',
  };
  const options = { cwd: serverDir, env, stdio: ['ignore', 'pipe', 'inherit'] };
  execFileSync(exe, ['import-menu', 'example/menu.json'], options);
  // Always open, or takeaway would only work at some times of the day.
  const venue = JSON.parse(readFileSync(join(serverDir, 'example/example_venue.json'), 'utf8'));
  const days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
  venue.openingHours = { weekly: Object.fromEntries(days.map((day) => [day, [{ opens: '00:00', closes: '00:00' }]])) };
  const venueFile = join(root, 'build/venue_e2e.json');
  writeFileSync(venueFile, JSON.stringify(venue));
  execFileSync(exe, ['import-venue', venueFile], options);
  const server = spawn(exe, [], options);
  cleanUp.push(() => server.kill());
  let log = '';
  return await new Promise((done, failed) => {
    server.on('exit', () => failed(new Error(`the server stopped\n${log}`)));
    server.stdout.on('data', (chunk) => {
      log += chunk;
      const token = log.match(/\/setup\/(\S+)/)?.[1];
      if (token) done({ port, token });
    });
  });
}

// Without an address on HTTPS there are no notifications.
const publicUrl = 'https://example.com';

/**
 * Plays Besteron, with a payment page that has two buttons. Returns its address.
 * What the server says is at `publicUrl` is really at `guestUrl()`.
 */
async function startBesteron(guestUrl) {
  const payments = new Map();
  const server = createServer(async (req, res) => {
    let body = '';
    for await (const chunk of req) body += chunk;
    const json = (value) => res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify(value));
    const address = `http://127.0.0.1:${server.address().port}`;
    const { pathname } = new URL(req.url, address);
    const id = pathname.split('/').pop();
    const payment = payments.get(id);
    if (pathname.endsWith('/oauth2/token')) return json({ access_token: 'token', expires_in: 600 });
    if (pathname === '/gate/api/v1/payment-intents') {
      const transactionId = `transaction-${payments.size + 1}`;
      payments.set(transactionId, { intent: JSON.parse(body), status: 'Created' });
      return json({ data: { transactionId, redirectUrl: `${address}/page/${transactionId}` } });
    }
    if (!payment) return res.writeHead(204).end();
    const { intent } = payment;
    if (pathname.startsWith('/passive/')) {
      return json({ transaction: { transactionId: id, status: payment.status, paymentIntent: intent } });
    }
    if (pathname.startsWith('/page/')) {
      const amount = (intent.totalAmount / 100).toFixed(2);
      return res.writeHead(200, { 'content-type': 'text/html' }).end(
        `<h1>${intent.description}: ${amount} ${intent.currencyCode}</h1>
        <a href="/Completed/${id}">Pay</a> <a href="/Canceled/${id}">Cancel</a>`,
      );
    }
    payment.status = pathname.split('/')[1];
    const [returnUrl, notificationUrl] = [intent.callback.returnUrl, intent.callback.notificationUrl].map((url) => {
      if (!url.startsWith(`${publicUrl}/`)) throw new Error(`Besteron cannot reach ${url}`);
      return url.replace(publicUrl, guestUrl());
    });
    await fetch(`${notificationUrl}?transactionId=${id}`);
    res.writeHead(303, { location: `${returnUrl}?transactionId=${id}` }).end();
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return `http://127.0.0.1:${server.address().port}`;
}

/** Plays the service that delivers emails. */
async function startMessages() {
  const emails = [];
  const server = createServer(async (req, res) => {
    let body = '';
    for await (const chunk of req) body += chunk;
    const isRight = req.url === '/api.resend.com/emails' && req.headers.authorization === 'Bearer example-key-5656787890';
    if (isRight) emails.push(JSON.parse(body));
    res.writeHead(isRight ? 200 : 401, { 'content-type': 'application/json' }).end('{"id":"1"}');
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return { address: `http://127.0.0.1:${server.address().port}`, emails };
}

/** Pretends to be eBlagajna. It refuses the first sale. */
async function startTill() {
  const sales = [];
  const answers = {
    token: { access_token: 'example-token', expires_in: 3600 },
    articles: { results: [{ id: 42, name: 'House lager' }, { id: 43, name: 'Other' }] },
    payment_methods: { results: [{ payment_method_id: 1, name: 'Cash' }, { payment_method_id: 2, name: 'Card' }] },
    orders: { results: [{ id: 'sale-1' }] },
    // What it sold on every day, without Tavern.
    article: { results: [{ article_id: 42, article_name: 'House lager', qty: 3, neto: 9.84, bruto: 12 }] },
    payment: { results: [{ payment_id: 1, payment_name: 'Cash', bruto: 12 }] },
    time: { results: [{ hour_range: '18 - 19', count: 2, bruto: 12 }] },
  };
  const server = createServer(async (req, res) => {
    let body = '';
    for await (const chunk of req) body += chunk;
    const what = new URL(req.url, 'http://x').pathname.split('/').pop();
    if (what === 'orders') sales.push(JSON.parse(body));
    const isRefused = what === 'orders' && sales.length === 1;
    res.writeHead(isRefused ? 400 : 200, { 'content-type': 'application/json' });
    res.end(JSON.stringify(isRefused ? { error: 'Example reason' } : (answers[what] ?? { additional: { zoi: 'z', eor: 'e' } })));
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return { address: `http://127.0.0.1:${server.address().port}`, sales };
}

/** Plays a language model that looks at the stock, and suggests to add 2 kegs. */
async function startModel() {
  const problems = [];
  const server = createServer(async (req, res) => {
    let body = '';
    for await (const chunk of req) body += chunk;
    const { messages } = JSON.parse(body);
    if (req.headers.authorization !== 'Bearer example-key-1212343456') problems.push('wrong key');
    if (/ana@example\.com|guest@example\.com/.test(body)) problems.push('it got an email address');
    const results = messages.filter((m) => m.role === 'tool');
    const call = (name, input) => ({
      finish_reason: 'tool_calls',
      message: {
        role: 'assistant',
        content: null,
        tool_calls: [{ id: `call_${results.length}`, type: 'function', function: { name, arguments: JSON.stringify(input) } }],
      },
    });
    const id = results[0]?.content.match(/"id":"([^"]+)"/)?.[1];
    const choice = [
      () => call('look_up_stock', {}),
      () => call('suggest_delivery', { stock_id: id, count: 2 }),
      () => ({ finish_reason: 'stop', message: { role: 'assistant', content: 'I can add 2 kegs of lager to the stock for you.' } }),
    ][results.length]();
    res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify({ choices: [choice] }));
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return { address: `http://127.0.0.1:${server.address().port}`, problems };
}

const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css',
};

// What the apps may load and reach once deployed. Breaking it is a console error.
const policy = readFileSync(join(root, 'deploy/tavern/Caddyfile'), 'utf8').match(/Content-Security-Policy "(.+)"/)[1];

/** Serves the web build of `app`, and passes /api/ on, as Caddy does. */
async function serveApp(app, apiPort) {
  const dir = join(root, 'apps', app, 'build/web');
  if (!process.argv.includes('--no-build') || !existsSync(join(dir, 'index.html'))) {
    execFileSync('flutter', ['build', 'web', '--debug', '--no-web-resources-cdn', '--no-wasm-dry-run'], {
      cwd: join(root, 'apps', app),
      stdio: 'ignore',
    });
  }
  const forward = (req) =>
    httpRequest({ host: '127.0.0.1', port: apiPort, path: req.url, method: req.method, headers: req.headers });
  const server = createServer((req, res) => {
    if (req.url.startsWith('/api/')) {
      const upstream = forward(req);
      upstream.on('response', (r) => r.pipe(res.writeHead(r.statusCode, r.headers)));
      upstream.on('error', () => res.writeHead(502).end());
      return req.pipe(upstream);
    }
    let file = resolve(join(dir, decodeURIComponent(new URL(req.url, 'http://x').pathname)));
    if (!file.startsWith(dir + sep) || !existsSync(file) || statSync(file).isDirectory()) {
      if (extname(file)) return res.writeHead(404).end();
      file = join(dir, 'index.html'); // Such as /t/<code>.
    }
    res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream', 'content-security-policy': policy });
    createReadStream(file).pipe(res);
  });
  server.on('upgrade', (req, socket) => {
    const upstream = forward(req);
    socket.on('error', () => upstream.destroy());
    upstream.on('error', () => socket.destroy());
    upstream.on('response', () => socket.destroy()); // The server said no.
    upstream.on('upgrade', (r, live, head) => {
      const headers = Object.entries(r.headers).map(([name, value]) => `${name}: ${value}\r\n`);
      socket.write(`HTTP/1.1 101 Switching Protocols\r\n${headers.join('')}\r\n`);
      socket.write(head);
      live.on('error', () => socket.destroy()).pipe(socket);
      socket.on('close', () => live.destroy()).pipe(live);
    });
    upstream.end();
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return `http://127.0.0.1:${server.address().port}`;
}

const deployed = process.argv[2] === '--deployed';
const problems = [];
const loaded = new Set(); // Addresses.

/** Opens `url` for `who`, at `time` if it matters, with helpers that find things as a screen reader does. */
async function open(browser, who, url, viewport, time) {
  // Twice as sharp, because people look at the pictures.
  const context = await browser.newContext({
    viewport, deviceScaleFactor: 2, locale: 'en-GB', ignoreHTTPSErrors: deployed, permissions: ['notifications'],
  });
  if (time) await context.clock.setFixedTime(time); // Timers still run.
  const page = await context.newPage();
  page.on('pageerror', (e) => problems.push(`${who}: ${e.message}`));
  page.on('console', (m) => {
    if (m.type() === 'error' || m.text().includes('EXCEPTION CAUGHT')) problems.push(`${who}: ${m.text().slice(0, 600)}`);
  });
  page.on('response', (r) => r.ok() && loaded.add(r.url()));
  const start = async () => {
    const enable = page.locator('flt-semantics-placeholder');
    await enable.waitFor({ state: 'attached', timeout: 45000 });
    await enable.evaluate((node) => node.click());
  };
  await page.goto(url);
  await start();
  const find = (id) => page.locator(`[flt-semantics-identifier="${id}"]`).first();
  // Flutter scrolls and slides a moment after its semantics are told to, and a tap
  // before it rests lands on a neighbor, such as the same field of another option.
  const rests = async (id) => {
    let last;
    for (let tries = 0; tries < 50; tries++) {
      const box = await find(id).boundingBox({ timeout: 10000 }).catch(() => null);
      if (!box || JSON.stringify(box) === last) return box;
      last = JSON.stringify(box);
      await page.waitForTimeout(100);
    }
  };
  // A list can end up scrolled so that a control is under the bar above it. What
  // lies over it for a moment, such as a dialog that closes, goes away by itself.
  const staysCovered = async (id) => {
    for (let tries = 0; tries < 10; tries++) {
      const isCovered = await find(id).evaluate((node) => {
        const { left, top, width, height } = node.getBoundingClientRect();
        const hit = document.elementFromPoint(left + width / 2, top + height / 2);
        return hit !== null && !node.contains(hit) && !hit.contains(node);
      }).catch(() => false);
      if (!isCovered) return false;
      await page.waitForTimeout(100);
    }
    return true;
  };
  const show = async (id) => {
    await find(id).scrollIntoViewIfNeeded({ timeout: 10000 }).catch(() => {});
    const box = await rests(id);
    if (!box) return;
    const { width, height } = page.viewportSize();
    const x = box.x + box.width / 2;
    // All of it, or the browser scrolls again for the tap. Not all of a big one.
    const isShown = (b) => {
      const half = Math.min(b.height, height / 2) / 2;
      const middle = b.y + b.height / 2;
      return middle - half >= 0 && middle + half <= height;
    };
    if (isShown(box) && !(await staysCovered(id))) return;
    // The browser forgets how far a list is scrolled when Flutter builds its
    // semantics again, and then cannot scroll back up. The wheel still can.
    await page.mouse.move(Math.min(Math.max(x, 1), width - 1), height / 2);
    // A turn moves a list less than it asks for, so one may not be enough.
    let from = box;
    for (let turns = 0; turns < 6; turns++) {
      await page.mouse.wheel(0, from.y + from.height / 2 - height / 2);
      // It slides there, and the semantics may stand still until it is there.
      let now = from;
      for (let tries = 0; tries < 30 && now.y === from.y; tries++) {
        await page.waitForTimeout(100);
        now = await rests(id);
        if (!now) return;
      }
      if (now.y === from.y || (isShown(now) && !(await staysCovered(id)))) return;
      from = now;
    }
  };
  const act = async (id, run) => {
    await show(id);
    await find(id).click({ timeout: 10000 }).catch(async ({ message }) => {
      await page.screenshot({ path: join(outDir, 'failed.png') }).catch(() => {});
      throw new Error(`${who}: cannot tap ${id}\n${message.slice(0, 1500)}`);
    });
    await run?.();
    await page.waitForTimeout(300); // Until a page or a dialog has slid in.
  };
  const see = (text, isThere, timeout = 10000) =>
    page
      .waitForFunction(
        ([wanted, isThere]) => {
          const host = document.querySelector('flt-semantics-host');
          const labels = [...host.querySelectorAll('[aria-label]')].map((n) => n.getAttribute('aria-label'));
          return [host.textContent, ...labels].join('\n').includes(wanted) === isThere;
        },
        [text, isThere],
        { timeout },
      )
      .catch(async () => {
        const shown = await page.locator('flt-semantics-host').ariaSnapshot().catch(() => '');
        throw new Error(
          `${who}: ${isThere ? 'does not see' : 'still sees'} "${text}" in:\n${shown.replace(/\s+/g, ' ').slice(-1500)}`,
        );
      });
  return {
    page,
    /** Waits for the app after the page has loaded again. */
    start,
    tap: (id) => act(id),
    // Flutter moves the focus to its own field a moment after the tap, and text
    // that comes before that is lost.
    type: async (id, text) => {
      for (let tries = 0; tries < 5; tries++) {
        await act(id);
        // Never type into another field. One that had the focus before the
        // semantics were on lies outside of them, so only its place tells.
        const isThere = await find(id).evaluate((node) => {
          const active = document.activeElement;
          if (node.contains(active)) return true;
          const other = active.closest('[flt-semantics-identifier]');
          if (other && !other.contains(node)) return false;
          const [own, focus] = [node, active].map((n) => n.getBoundingClientRect());
          const middle = (focus.top + focus.bottom) / 2;
          return middle > own.top && middle < own.bottom;
        });
        if (!isThere) continue;
        await page.keyboard.press('ControlOrMeta+A');
        await page.keyboard.insertText(text);
        await page.waitForTimeout(200);
        if ((await page.evaluate(() => document.activeElement?.value)) === text) return;
      }
      throw new Error(`${who}: cannot type into ${id}`);
    },
    sees: (text, timeout) => see(text, true, timeout),
    seesNo: (text, timeout) => see(text, false, timeout),
  };
}

/**
 * Turns notifications on, and delivers one as a push service does. Neither the
 * test browser nor CI reaches a real one, so the subscription is made up.
 */
async function getNotified(name, who, control, path, messages) {
  const { page } = who;
  const keys = createECDH('prime256v1');
  const fake = { p256dh: [...keys.generateKeys()], auth: [...randomBytes(16)] };
  await page.evaluate((secrets) => {
    PushManager.prototype.subscribe = async () => ({
      endpoint: 'https://fcm.googleapis.com/fcm/send/example',
      getKey: (name) => new Uint8Array(secrets[name]).buffer,
    });
  }, fake);
  const subscribed = page.waitForResponse((r) => r.url().endsWith(path), { timeout: 15000 });
  await who.tap(control);
  if (!(await subscribed).ok()) throw new Error(`${name}: the server refuses the browser`);

  // Opening the app again must not put another service worker in its place.
  const again = await page.context().newPage();
  await again.goto(page.url());
  await again.locator('flt-semantics-placeholder').waitFor({ state: 'attached', timeout: 45000 });
  await again.close();
  const worker = await page.evaluate(async () => (await navigator.serviceWorker.getRegistration())?.active?.scriptURL);
  if (!worker?.endsWith('/push_worker.js')) throw new Error(`${name}: the service worker is ${worker}`);

  const devtools = await page.context().newCDPSession(page);
  const registered = new Promise((done) => {
    devtools.on('ServiceWorker.workerRegistrationUpdated', ({ registrations }) => registrations[0] && done(registrations[0]));
  });
  await devtools.send('ServiceWorker.enable');
  const { registrationId, scopeURL } = await registered;
  const shown = [];
  for (const data of Object.keys(messages)) {
    await devtools.send('ServiceWorker.deliverPushMessage', { origin: new URL(scopeURL).origin, registrationId, data });
    for (let waits = 0; ; waits++) {
      // Chromium drops a notification if someone lists them while it appears.
      await page.waitForTimeout(1000);
      const all = await page.evaluate(async () =>
        (await (await navigator.serviceWorker.ready).getNotifications()).map((n) => `${n.title}|${n.body}`),
      );
      if (all.length > shown.length) {
        shown.push(all.find((text) => !shown.includes(text)));
        break;
      }
      if (waits === 10) throw new Error(`${name}: no notification for ${data || 'an empty message'}`);
    }
  }
  if (`${shown}` !== `${Object.values(messages)}`) throw new Error(`${name}: wrong notifications: ${shown}`);
}

const staffMessages = {
  '{"notice":"bill","table":"12","zone":"Terrace"}': 'A guest asks for the bill|Table 12, Terrace',
  '{"notice":"order","table":"40","zone":null}': 'New order|Table 40',
  '{"notice":"checklist","checklists":"Bar, Kitchen"}': 'A checklist is late|Bar, Kitchen',
  '': 'Something new|',
};
const guestMessages = {
  '{"order":6,"status":"ready","language":"en"}': 'Order 6 is ready|You can collect it now.',
  '{"order":7,"status":"cancelled","language":"sl"}': 'Naročilo 7 je preklicano|Obrnite se na osebje.',
  '': 'There is news about your order|',
};

/** Puts two tables on the floor plan, drags the first one, and saves. */
async function drawFloorPlan(staff, [first, second]) {
  const { page } = staff;
  await staff.tap('tavern_tables_plan_button');
  await staff.tap(`tavern_tables_plan_place_${second.id}`);
  await staff.tap('tavern_tables_plan_round');
  await staff.tap(`tavern_tables_plan_place_${first.id}`);
  const box = await page.locator(`[flt-semantics-identifier="tavern_tables_spot_${first.id}"]`).boundingBox();
  const cell = box.width / 3;
  const [x, y] = [box.x + box.width / 2, box.y + box.height / 2];
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x + 4 * cell, y + 5 * cell, { steps: 10 });
  await page.mouse.up();
  await staff.tap('tavern_tables_plan_wider');
  await page.screenshot({ path: join(outDir, 'floor_plan.png') });
  await staff.tap('tavern_tables_plan_save_button');
  await staff.sees('Print all cards');
  const { tables } = await page.evaluate(() => fetch('/api/v1/tables').then((r) => r.json()));
  const spots = JSON.stringify(tables.map(({ spot }) => spot));
  const wanted = JSON.stringify([
    { x: 9, y: 6, width: 4, height: 3, shape: 'rectangle' },
    { x: 1, y: 1, width: 3, height: 3, shape: 'round' },
  ]);
  if (spots !== wanted) throw new Error(`staff: the plan is ${spots}`);
}

/** Waits until the server has sent `page` the photo at `path`. */
async function showsPhoto(page, path) {
  for (let waits = 0; ![...loaded].some((url) => url.endsWith(path)); waits++) {
    if (waits === 40) throw new Error(`${path} is not on the screen`);
    await page.waitForTimeout(250);
  }
  await page.waitForTimeout(500); // Until it is drawn.
}

/** Publishes an event with a photo, and a gallery with two. Returns their ids. */
async function publishEvents(staff) {
  const { page } = staff;
  const choose = async (id) => {
    const chooser = page.waitForEvent('filechooser', { timeout: 10000 });
    await staff.tap(id);
    return await chooser;
  };
  // What is on the screen will do for a photo.
  const photo = { name: 'photo.jpg', mimeType: 'image/jpeg', buffer: await page.screenshot({ type: 'jpeg' }) };
  const events = () => page.evaluate(() => fetch('/api/v1/events/all').then((r) => r.json()));
  await staff.tap('tavern_staff_nav_events');
  await staff.sees('Nothing is planned');
  await staff.tap('tavern_events_admin_add_button');
  await staff.type('tavern_events_admin_title_en_field', 'Quiz night');
  await staff.type('tavern_events_admin_title_sl_field', 'Kviz');
  await staff.type('tavern_events_admin_starts_field', '23:59');
  await staff.type('tavern_events_admin_description_en_field', 'Teams of up to six.');
  await staff.tap('tavern_events_admin_add_de');
  await staff.type('tavern_events_admin_title_de_field', 'Quizabend');
  await page.screenshot({ path: join(outDir, 'event_form.png') });
  await staff.tap('tavern_events_admin_save_button');
  await staff.sees('Quiz night');
  const [{ id, title }] = (await events()).events;
  if (title.de !== 'Quizabend') throw new Error(`staff: the event is called ${JSON.stringify(title)}`);
  await staff.tap(`tavern_events_admin_menu_${id}`);
  await (await choose('tavern_events_admin_choosePhoto')).setFiles(photo);
  await staff.tap('tavern_events_admin_add_gallery');
  await staff.type('tavern_events_admin_title_en_field', 'Last weekend');
  await staff.tap('tavern_events_admin_save_button');
  await staff.sees('Last weekend');
  await page.screenshot({ path: join(outDir, 'events.png') });
  await staff.tap(`tavern_events_admin_gallery_${(await events()).galleries[0].id}`);
  await (await choose('tavern_events_admin_add_photos')).setFiles([photo, { ...photo, name: 'other.jpg' }]);
  await staff.sees('2 / 60');
  const all = await events();
  const photos = [all.events[0].photo, ...all.galleries[0].photos].map(({ id }) => id);
  for (const id of photos) await showsPhoto(page, `/api/v1/photos/${id}/small`);
  await page.screenshot({ path: join(outDir, 'gallery.png') });
  await staff.tap('tavern_events_admin_back_button');
  return photos;
}

/** The code that guests need now, as the staff's screen shows it. */
const venueCode = async (staff) =>
  (await staff.page.evaluate(() => fetch('/api/v1/venue-code').then((r) => r.json()))).code;

/** Staff change the code for guests, and the guest first types the old one. */
async function enterVenueCode(guest, staff) {
  const old = await venueCode(staff);
  await staff.sees(old);
  await staff.page.screenshot({ path: join(outDir, 'venue_code_staff.png') });
  await staff.tap('tavern_venue_code_change_button');
  await staff.sees('Make a new code?');
  await staff.page.screenshot({ path: join(outDir, 'venue_code_change.png') });
  await staff.tap('tavern_venue_code_confirm_button');
  await staff.seesNo(old);
  await guest.type('tavern_order_code_field', old.toLowerCase());
  await guest.tap('tavern_order_place_button');
  await guest.sees('This code is wrong');
  await guest.page.screenshot({ path: join(outDir, 'venue_code_wrong.png') });
  // The browser reports the refusal too, and only that one is fine.
  const refusal = problems.findIndex((problem) => problem.startsWith('guest: ') && problem.includes('status of 403'));
  if (refusal >= 0) problems.splice(refusal, 1);
  const now = await venueCode(staff);
  await staff.sees(now);
  await guest.type('tavern_order_code_field', now.toLowerCase());
  await guest.page.screenshot({ path: join(outDir, 'venue_code_guest.png') });
}

/** An admin writes two checklists, ticks one off, and takes a tick back. */
async function tickOff(staff) {
  const shot = (name) => staff.page.screenshot({ path: join(outDir, `checklist_${name}.png`) });
  const write = async (name, tasks, starts, ends) => {
    await staff.tap('tavern_checklists_add_button');
    await staff.type('tavern_checklists_name_field', name);
    await staff.type('tavern_checklists_tasks_field', tasks);
    await staff.type('tavern_checklists_starts_field', starts);
    await staff.type('tavern_checklists_ends_field', ends);
  };
  await staff.tap('tavern_staff_nav_checklists');
  await staff.sees('Add the first one');
  // Open all day, so that it is due whenever this runs.
  await write('Opening', 'Turn on the lights\nCount the till', '00:00', '00:00');
  await shot('form');
  await staff.tap('tavern_checklists_save_button');
  await staff.sees('0 of 2');
  await write('Cleaning', 'Wipe the tables\nCheck the restrooms\nEmpty the bins', '00:00', '23:59');
  await staff.tap('tavern_checklists_repeat_field');
  await staff.page.getByRole('menuitem', { name: 'Every 2 h' }).click();
  await staff.tap('tavern_checklists_save_button');
  await staff.sees('0 of 3');
  await staff.tap('tavern_checklists_task_Cleaning_Wipe the tables');
  await staff.sees('1 of 3');
  await staff.tap('tavern_checklists_task_Opening_Turn on the lights');
  await staff.sees('1 of 2');
  await shot('open');
  await staff.tap('tavern_checklists_task_Opening_Count the till');
  await staff.sees('2 of 2');
  await staff.sees('Done');
  await shot('done');
  await staff.tap('tavern_checklists_open_Opening');
  await staff.tap('tavern_checklists_task_Opening_Count the till');
  await staff.sees('1 of 2');
  await staff.tap('tavern_checklists_history_button');
  await staff.sees('Nothing is recorded for that day');
  await staff.tap('tavern_checklists_next_day_button');
  // Not what is open: the lists were written after these rounds began.
  await staff.sees('Turn on the lights');
  await shot('history');
  await staff.tap('tavern_checklists_close_history_button');
  const { ticks } = await staff.page.evaluate(() => fetch('/api/v1/checklists').then((r) => r.json()));
  const tasks = ticks.map(({ task }) => task).join(', ');
  if (tasks !== 'Wipe the tables, Turn on the lights') throw new Error(`staff: ticked off: ${tasks}`);
}

/** A guest who looks at the menu asks for a song, and hears that staff played it. */
async function askForSong(guest, staff) {
  await guest.tap('tavern_songs_button');
  await guest.type('tavern_songs_title_field', 'Example Song');
  await guest.type('tavern_songs_artist_field', 'The Examples');
  await guest.type('tavern_songs_code_field', await venueCode(staff));
  await guest.tap('tavern_songs_send_button');
  await guest.sees('Our staff have your wish.');
  await guest.sees('Waiting');
  await guest.page.screenshot({ path: join(outDir, 'song_guest.png') });
  await staff.tap('tavern_staff_nav_songs');
  await staff.sees('Example Song');
  await staff.page.screenshot({ path: join(outDir, 'song_staff.png') });
  await staff.tap('tavern_songs_played_12_Example Song');
  await staff.sees('Put back');
  await staff.page.screenshot({ path: join(outDir, 'song_played.png') });
  await guest.sees('Played', 35000); // It asks every 30 seconds.
  await guest.tap('tavern_songs_back_button');
  await staff.tap('tavern_staff_nav_orders');
}

/**
 * An admin writes two questions and hosts a quiz. A table plays it on a phone,
 * and everyone sees it on a big screen, which must not give anything away.
 */
async function playQuiz(browser, staff, guest, guestUrl) {
  const shot = (who, name) => who.page.screenshot({ path: join(outDir, `quiz_${name}.png`) });
  await staff.tap('tavern_staff_nav_quiz');
  await staff.sees('A quiz needs questions first');
  await staff.tap('tavern_trivia_host_questions_button');
  for (const [en, sl, answers] of [
    ['How many legs does a spider have?', 'Koliko nog ima pajek?', [['Six', 'Šest'], ['Eight', 'Osem'], ['Ten', 'Deset']]],
    ['What do bees make?', 'Kaj delajo čebele?', [['Milk', 'Mleko'], ['Honey', 'Med']]],
  ]) {
    await staff.tap('tavern_trivia_host_add_button');
    await staff.type('tavern_trivia_host_question_en_field', en);
    await staff.type('tavern_trivia_host_question_sl_field', sl);
    for (const [index, [inEnglish, inSlovenian]] of answers.entries()) {
      await staff.type(`tavern_trivia_host_answer_${index}_en_field`, inEnglish);
      await staff.type(`tavern_trivia_host_answer_${index}_sl_field`, inSlovenian);
    }
    await staff.tap('tavern_trivia_host_correct_1');
    await shot(staff, 'form');
    await staff.tap('tavern_trivia_host_save_button');
    await staff.sees(en);
  }
  await shot(staff, 'questions');
  await staff.tap('tavern_trivia_host_back_button');
  await staff.sees('Number of questions');
  await shot(staff, 'start');
  await staff.tap('tavern_trivia_host_open_button');
  await staff.sees('No table has joined yet');

  const board = await open(browser, 'board', `${guestUrl}/quiz?lang=en`, { width: 1920, height: 1080 });
  await board.sees('Scan the code on your table');
  await guest.sees('A quiz is on', 20000);
  await shot(guest, 'guest_button');
  await guest.tap('tavern_trivia_button');
  await guest.sees('Your table is in!');
  await board.sees('Tables playing: 1');
  await staff.sees('Tables: 1');
  await Promise.all([shot(staff, 'lobby'), shot(guest, 'guest_lobby'), shot(board, 'board_lobby')]);

  for (const [number, button] of [[1, 'Next question'], [2, 'Show who has won']]) {
    await staff.tap('tavern_trivia_host_advance_button');
    await guest.sees(`Question ${number} of 2`);
    await shot(guest, `guest_question_${number}`);
    await guest.tap(`tavern_trivia_answer_${number === 1 ? 1 : 0}`); // Right, then wrong.
    await guest.sees('Your table has answered');
    await staff.sees('Answered: 1 of 1 tables');
    await board.sees('Answered: 1 of 1 tables');
    await Promise.all([shot(staff, `question_${number}`), shot(board, `board_question_${number}`)]);
    const hints = await board.page.evaluate(() =>
      fetch('/api/v1/trivia/state', { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' })
        .then((r) => r.json())
        .then(({ game }) => [game.question.correct, ...game.question.picks, ...game.scores]),
    );
    if (hints.some((hint) => hint != null)) throw new Error(`the quiz tells guests ${JSON.stringify(hints)}`);
    await staff.tap('tavern_trivia_host_advance_button');
    await guest.sees(number === 1 ? 'Right! +' : 'Not this time.');
    await board.sees('Right answer');
    await staff.sees(button);
    await Promise.all([shot(staff, `answer_${number}`), shot(guest, `guest_answer_${number}`), shot(board, `board_answer_${number}`)]);
  }
  await staff.tap('tavern_trivia_host_advance_button');
  await guest.sees('Your table has won!');
  await board.sees('Final scores');
  await staff.sees('The last quiz');
  await Promise.all([shot(staff, 'winners'), shot(guest, 'guest_winners'), shot(board, 'board_winners')]);
  await board.page.context().close();
  await guest.tap('tavern_trivia_back_button');
}

/**
 * An admin lets guests choose a size and extras for the lemonade. A guest picks
 * some, and staff see which. `number` is that of the order.
 */
async function orderWithOptions(staff, guest, number) {
  await staff.tap('tavern_staff_nav_menu');
  for (const [name, min, max, options] of [
    ['Size', 1, 1, [['Small', '0'], ['Large', '1.20']]],
    ['Extras', 0, 2, [['Mint', '0'], ['Ginger', '0.50']]],
  ]) {
    await staff.tap('tavern_menu_admin_add_group_button');
    await staff.type('tavern_menu_admin_name_en_field', name);
    for (const [id, count, before] of [['max', max, 1], ['min', min, 1]]) {
      if (count === before) continue;
      await staff.tap(`tavern_menu_admin_${id}_field`);
      await staff.tap(`tavern_menu_admin_${id}_${count}`);
    }
    for (const [index, [option, price]] of options.entries()) {
      await staff.type(`tavern_menu_admin_option_${index}_name_en_field`, option);
      await staff.type(`tavern_menu_admin_option_${index}_price_field`, price);
    }
    await staff.page.screenshot({ path: join(outDir, `options_form_${name.toLowerCase()}.png`) });
    await staff.tap('tavern_menu_admin_save_button');
    await staff.sees(name);
  }
  const { optionGroups } = await staff.page.evaluate(() => fetch('/api/v1/menu').then((r) => r.json()));
  await staff.tap('tavern_menu_admin_item_menu_lemonade');
  await staff.tap('tavern_menu_admin_edit');
  await staff.tap('tavern_menu_admin_add_de');
  await staff.type('tavern_menu_admin_name_de_field', 'Limonade');
  await staff.page.screenshot({ path: join(outDir, 'menu_languages.png') });
  for (const { id } of optionGroups) await staff.tap(`tavern_menu_admin_group_${id}`);
  await staff.page.screenshot({ path: join(outDir, 'options_item.png') });
  await staff.tap('tavern_menu_admin_save_button');
  await staff.sees('Size · Extras');
  await staff.page.screenshot({ path: join(outDir, 'options_menu.png') });

  const [[, large], extras] = optionGroups.map(({ options }) => options);
  await stockGinger(staff, extras[1].id);

  await guest.page.reload(); // The app loads the menu when it starts.
  await guest.start();
  await guest.tap('tavern_order_choose_lemonade');
  for (const { id } of [large, ...extras]) await guest.tap(`tavern_order_option_${id}`);
  await guest.sees('€4.60'); // 2.90 + 1.20 + 0.50
  await guest.page.screenshot({ path: join(outDir, 'options_guest.png') });
  await guest.tap('tavern_order_options_add_button');
  await guest.tap('tavern_order_cart_button');
  await guest.sees('Large, Mint, Ginger');
  // The page is new, but the app still knows the code.
  await guest.page.screenshot({ path: join(outDir, 'options_cart.png') });
  await guest.tap('tavern_order_place_button');
  await guest.sees(`Order ${number}: Sent`);

  await staff.tap('tavern_staff_nav_orders');
  await staff.sees('Large, Mint, Ginger');
  await staff.page.screenshot({ path: join(outDir, 'options_board.png') });
  await staff.tap('tavern_staff_open_bar');
  await staff.sees('+ Ginger');
  await staff.page.screenshot({ path: join(outDir, 'options_bar.png') });
  await staff.tap('tavern_staff_back_button');

  // That was the last piece, so the ginger is sold out, and the lemonade is not.
  await staff.tap('tavern_staff_nav_stock');
  await staff.sees('0 pieces');
  await staff.page.screenshot({ path: join(outDir, 'options_stock.png') });
  const menu = await staff.page.evaluate(() => fetch('/api/v1/menu').then((r) => r.json()));
  const lemonade = menu.categories.flatMap(({ items }) => items).find(({ id }) => id === 'lemonade');
  const soldOut = [lemonade, ...menu.optionGroups.flatMap(({ options }) => options)].filter(({ isAvailable }) => !isAvailable);
  if (soldOut.length !== 1 || soldOut[0].id !== extras[1].id) throw new Error(`staff: sold out is ${JSON.stringify(soldOut)}`);
}

/** One full keg is few enough to get more, so it is on the brewery's list. */
async function printShoppingList(staff) {
  await staff.tap('tavern_stock_shopping_button');
  await staff.sees('Example Brewery');
  await staff.sees('3 ×');
  await staff.page.screenshot({ path: join(outDir, 'shopping_list.png') });
  const paper = staff.page.waitForEvent('popup');
  await staff.tap('tavern_stock_print_0');
  const sheet = await paper;
  await sheet.getByText('Lager keg (30 l)').waitFor({ timeout: 5000 });
  await sheet.screenshot({ path: join(outDir, 'shopping_list_paper.png') });
  await sheet.close();
  await staff.tap('tavern_stock_close_button');
}

/** An admin counts one piece of ginger, which the extra with this `optionId` takes. */
async function stockGinger(staff, optionId) {
  await staff.tap('tavern_staff_nav_stock');
  await staff.tap('tavern_stock_add_button');
  await staff.type('tavern_stock_name_field', 'Ginger');
  await staff.tap('tavern_stock_kind_pieces');
  await staff.type('tavern_stock_low_field', '1');
  await staff.tap('tavern_stock_add_option_use');
  await staff.tap(`tavern_stock_use_option_${optionId}`);
  await staff.page.screenshot({ path: join(outDir, 'options_stock_form.png') });
  await staff.tap('tavern_stock_save_button');
  await staff.sees('Ginger');
  const { items } = await staff.page.evaluate(() => fetch('/api/v1/stock').then((r) => r.json()));
  const { id } = items.find(({ name }) => name === 'Ginger');
  await staff.tap(`tavern_stock_count_${id}`);
  await staff.type('tavern_stock_count_field', '1');
  await staff.tap('tavern_stock_save_button');
  await staff.sees('1 piece');
}

/** An admin downloads the menu, changes it as a spreadsheet would, and imports it. */
async function importMenu(staff) {
  const { page } = staff;
  const menu = () => page.evaluate(() => fetch('/api/v1/menu').then((r) => r.json()));
  const before = await menu();
  await staff.tap('tavern_staff_nav_menu');
  await staff.tap('tavern_menu_admin_import_button');
  const download = page.waitForEvent('download', { timeout: 10000 });
  await staff.tap('tavern_menu_admin_download_button');
  const text = readFileSync(await (await download).path(), 'utf8');
  if (!text.includes('\nlemonade,')) throw new Error(`import: the file is ${text}`);
  const choose = async (content) => {
    const chooser = page.waitForEvent('filechooser', { timeout: 10000 });
    await staff.tap('tavern_menu_admin_choose_file_button');
    await (await chooser).setFiles({ name: 'menu.csv', mimeType: 'text/csv', buffer: Buffer.from(content) });
  };
  const columns = text.split('\r\n')[0].replace('\ufeff', '').split(',');
  const row = (values) => `${columns.map((column) => values[column] ?? '').join(',')}\r\n`;
  const tea = { category_en: 'Drinks', name_en: 'Iced tea', name_sl: 'Ledeni čaj', name_de: 'Eistee', price: '3.10' };
  await choose(text + row(tea));
  await staff.sees('allergens: this cell is empty');
  await page.screenshot({ path: join(outDir, 'import_mistake.png') });
  await choose(text.replace('2.90', '3.00') + row({ ...tea, allergens: 'none' }));
  await staff.sees('New items: 1');
  await staff.sees('Changed items: 1');
  await page.screenshot({ path: join(outDir, 'import_preview.png') });
  await staff.tap('tavern_menu_admin_import_confirm_button');
  await staff.sees('Iced tea');
  await page.screenshot({ path: join(outDir, 'import_done.png') });

  const items = ({ categories }) => categories.flatMap((category) => category.items);
  const now = items(await menu());
  const lemonade = (list) => list.find(({ id }) => id === 'lemonade');
  const old = lemonade(items(before));
  if (now.length !== items(before).length + 1 || lemonade(now).price.minorUnits !== 300) throw new Error('import: the menu is wrong');
  const german = now.map(({ name }) => name.de).filter(Boolean);
  if (`${german}` !== 'Limonade,Eistee') throw new Error(`import: the German names are ${german}`);
  // The file says nothing about what guests can choose.
  if (`${lemonade(now).optionGroupIds}` !== `${old.optionGroupIds}`) throw new Error('import: the options are gone');
}

/** An admin gives the venue another name, color and logo, and a guest who comes later sees them. */
async function changeBranding(browser, guestUrl, staff) {
  const { page } = staff;
  await staff.tap('tavern_staff_settings_back');
  await staff.tap('tavern_staff_branding');
  await staff.type('tavern_branding_name_field', 'Second Tavern');
  await staff.type('tavern_branding_tagline_field', 'Songs and stories');
  await staff.tap('tavern_branding_color_4');
  // As many logos are: a drawing that does not say how large it is.
  const logo = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 80 80"><circle cx="40" cy="40" r="40" fill="#1b5e20"/><path d="M25 20h30v45H25z" fill="#ffd54f"/></svg>';
  const chooser = page.waitForEvent('filechooser', { timeout: 10000 });
  await staff.tap('tavern_branding_choose_logo_button');
  await (await chooser).setFiles({ name: 'logo.svg', mimeType: 'image/svg+xml', buffer: Buffer.from(logo) });
  let logoPath;
  for (let waits = 0; !logoPath; waits++) {
    if (waits === 40) throw new Error('staff: the logo did not arrive');
    await page.waitForTimeout(250);
    ({ logoPath } = await page.evaluate(() => fetch('/api/v1/bootstrap').then((r) => r.json())));
  }
  await showsPhoto(page, logoPath);
  await staff.tap('tavern_branding_save_button');
  await staff.sees('Second Tavern — Staff'); // Without opening the app again.
  await page.screenshot({ path: join(outDir, 'branding_staff.png') });

  loaded.clear(); // The guest has to get the logo too.
  const guest = await open(browser, 'later guest', guestUrl, { width: 390, height: 844 });
  pages.laterGuest = guest.page;
  await guest.sees('Second Tavern');
  await guest.sees('Songs and stories');
  await showsPhoto(guest.page, logoPath);
  await guest.page.screenshot({ path: join(outDir, 'branding_guest.png') });
}

/** An admin changes a day of the week and closes today, and a guest who comes later sees both. */
async function changeHours(browser, guestUrl, staff) {
  const { page } = staff;
  await staff.tap('tavern_staff_settings_back');
  await staff.tap('tavern_staff_hours');
  // Not which hours: with --deployed they are those of the example venue.
  await staff.sees('Normal week');
  await staff.tap('tavern_hours_admin_day_saturday');
  await staff.type('tavern_hours_admin_opens_0_field', '9');
  await staff.type('tavern_hours_admin_closes_0_field', '23.30');
  await staff.tap('tavern_hours_admin_also_sunday');
  await page.screenshot({ path: join(outDir, 'hours_day.png') });
  await staff.tap('tavern_hours_admin_save_button');
  await staff.sees('09:00–23:30');
  await staff.tap('tavern_hours_admin_add_button');
  await staff.type('tavern_hours_admin_note_en_field', 'Private party');
  await staff.tap('tavern_hours_admin_add_de');
  await staff.type('tavern_hours_admin_note_de_field', 'Geschlossene Gesellschaft');
  await page.screenshot({ path: join(outDir, 'hours_special_day.png') });
  await staff.tap('tavern_hours_admin_save_button');
  await staff.sees('Private party');
  await page.screenshot({ path: join(outDir, 'hours.png') });

  // At noon, because after midnight the night before can still be going on.
  const noon = new Date();
  noon.setHours(12, 0, 0, 0);
  const guest = await open(browser, 'guest on a special day', guestUrl, { width: 390, height: 844 }, noon);
  pages.specialDayGuest = guest.page;
  await guest.sees('Closed today');
  await guest.tap('tavern_venue_hours_button');
  await guest.sees('09:00–23:30');
  await guest.sees('Private party');
  await guest.page.screenshot({ path: join(outDir, 'hours_guest.png') });
}

/** An admin turns events off and on again, and guests who come then see that. */
async function switchFeatures(browser, guestUrl, staff) {
  const { page } = staff;
  await staff.tap('tavern_staff_settings_back');
  await staff.tap('tavern_staff_features');
  await staff.sees('Ordering at the table');
  // Not from the page, where a 404 would count as a problem.
  const events = () => page.request.get(new URL('/api/v1/events', page.url()).href).then((r) => r.status());
  for (const isOn of [false, true]) {
    await staff.tap('tavern_features_admin_events_switch');
    for (let waits = 0; (await events()) !== (isOn ? 200 : 404); waits++) {
      if (waits === 40) throw new Error(`staff: events are not ${isOn ? 'on' : 'off'}`);
      await page.waitForTimeout(250);
    }
    // Without opening the app again, and with this page still there.
    await page.locator('[flt-semantics-identifier="tavern_staff_nav_events"]').waitFor({ state: isOn ? 'attached' : 'detached', timeout: 10000 });
    await page.screenshot({ path: join(outDir, `features_events_${isOn ? 'on' : 'off'}.png`) });
    const guest = await open(browser, `guest with events ${isOn ? 'on' : 'off'}`, guestUrl, { width: 390, height: 844 });
    await guest.sees('House lager');
    const buttons = await guest.page.locator('[flt-semantics-identifier="tavern_events_button"]').count();
    if (buttons !== (isOn ? 1 : 0)) throw new Error(`guest: ${buttons} buttons for events`);
    await guest.page.close();
  }
}

/**
 * An admin lets guests reserve, and a guest does. Then the admin turns it off:
 * nobody else can reserve, but that guest still sees the answer, and cancels.
 */
async function reserveTable(browser, guestUrl, staff, emails) {
  const shoot = (who, name) => who.page.screenshot({ path: join(outDir, `reservation_${name}.png`) });
  const turn = async () => {
    await staff.tap('tavern_staff_nav_settings');
    await staff.tap('tavern_staff_features');
    await staff.tap('tavern_features_admin_reservations_switch');
  };
  await staff.tap('tavern_staff_settings_back');
  await turn();
  if (deployed) {
    // The settings of this server do not say where it is.
    await staff.type('tavern_features_admin_time_zone_field', 'Europe/London');
    await staff.tap('tavern_features_admin_save_button');
  }
  await staff.tap('tavern_staff_nav_reservations');
  await staff.sees('Nobody has reserved a table');

  const guest = await open(browser, 'guest who reserves', guestUrl, { width: 390, height: 844 });
  pages.reservingGuest = guest.page;
  await guest.tap('tavern_reservations_button');
  for (const field of ['day', 'time', 'guests']) {
    await guest.tap(`tavern_reservations_${field}_field`);
    await guest.page.waitForTimeout(400); // Until the list has opened.
    await guest.page.keyboard.press('ArrowDown');
    await guest.page.keyboard.press('Enter');
    await guest.page.waitForTimeout(400);
  }
  await guest.type('tavern_reservations_name_field', 'Ana Example');
  await guest.type('tavern_reservations_phone_field', '+1 555 010 0123');
  // A deployed server has no key for emails.
  if (!deployed) await guest.type('tavern_reservations_email_field', 'guest@example.com');
  await shoot(guest, 'form');
  await guest.tap('tavern_reservations_send_button');
  await guest.sees('Waiting for our staff');
  await staff.sees('Ana Example');
  await staff.tap('tavern_reservations_admin_accept_Ana Example');
  await shoot(staff, 'tables');
  await staff.tap('tavern_reservations_admin_save_button');
  await staff.sees('Confirmed');
  if (!deployed) {
    await staff.sees('Email sent to the guest');
    const [email, ...more] = emails;
    if (more.length || email.to[0] !== 'guest@example.com' || !email.subject.includes('your table is reserved')) {
      throw new Error(`guest: wrong emails ${JSON.stringify(emails)}`);
    }
  }
  await shoot(staff, 'staff');

  await turn();
  await staff.tap('tavern_staff_nav_reservations');
  await staff.sees('Ana Example');
  // Not from the page, where a 404 would count as a problem.
  const times = () =>
    staff.page.request.get(new URL('/api/v1/reservations/times', staff.page.url()).href).then((r) => r.status());
  for (let waits = 0; (await times()) !== 404; waits++) {
    if (waits === 40) throw new Error('guest: reservations are not off');
    await staff.page.waitForTimeout(250);
  }
  await guest.page.reload();
  await guest.start();
  await guest.sees('Table reserved');
  await guest.tap('tavern_reservations_button');
  await guest.sees('cannot reserve a table right now');
  await shoot(guest, 'guest_off');
  await guest.tap('tavern_reservations_cancel_button');
  await guest.tap('tavern_reservations_cancel_yes');
  await guest.sees('Cancelled');
  await staff.sees('Cancelled');
}

/** Somebody without a table orders, and collects it once it is ready. `number` is that of the order. */
async function takeAway(browser, guestUrl, staff, number) {
  const guest = await open(browser, 'takeaway', guestUrl, { width: 390, height: 844 });
  pages.takeaway = guest.page;
  const shoot = (name) => guest.page.screenshot({ path: join(outDir, `takeaway_${name}.png`) });
  await guest.sees('Order here, and collect it from us.');
  await guest.seesNo('Call the waiter');
  await guest.tap('tavern_order_add_lager');
  await shoot('menu');
  await guest.tap('tavern_order_cart_button');
  await guest.type('tavern_order_name_field', 'Eva');
  await shoot('cart');
  await guest.tap('tavern_order_place_button');
  await guest.sees(`Order ${number}: Sent`);
  await guest.sees('Takeaway: Eva');
  await guest.sees('Tell me when my order is ready');
  await shoot('notices_offered');
  await getNotified('takeaway', guest, 'tavern_order_notices_switch', '/orders/notices', guestMessages);
  await guest.sees('You can close this page now.');
  await shoot('notices_on');
  await staff.tap('tavern_staff_nav_orders');
  // The older orders are done, or the new one is out of sight below them.
  for (let older = 2; older < number; older++) {
    for (const _ of ['accept', 'ready', 'served']) await staff.tap(`tavern_board_next_${older}`);
  }
  await staff.sees('Takeaway: Eva', 5000);
  await staff.tap(`tavern_board_next_${number}`);
  await staff.tap(`tavern_board_next_${number}`);
  await guest.sees(`Order ${number}: Ready to collect`, 20000); // It asks every 15 seconds.
  await shoot('ready');
  await staff.sees('Collected');
  await staff.tap('tavern_board_takeaway_button');
  await staff.sees('Paused. Guests cannot order without a table until you end this.', 5000);
  await staff.page.screenshot({ path: join(outDir, 'takeaway_paused_staff.png') });
  await guest.page.getByRole('button', { name: 'Back' }).click();
  await guest.sees('We do not take takeaway orders right now.', 40000); // It asks every 30 seconds.
  await shoot('paused');
  await staff.tap('tavern_board_takeaway_button');
  await staff.sees('Guests can order without a table.', 5000);
  await staff.page.screenshot({ path: join(outDir, 'takeaway_staff.png') });
  await staff.tap(`tavern_board_next_${number}`);
  await staff.tap('tavern_staff_nav_bills');
  await staff.sees('Takeaway: Eva');
  await staff.page.screenshot({ path: join(outDir, 'takeaway_bills.png') });
}

/** A waiter orders for guests who don't use a phone. `number` is that of the order. */
async function takeOrder(staff, table, number) {
  const shoot = (name) => staff.page.screenshot({ path: join(outDir, `entry_${name}.png`) });
  const { optionGroups } = await staff.page.evaluate(() => fetch('/api/v1/menu').then((r) => r.json()));
  await staff.tap('tavern_staff_nav_floor');
  await staff.tap(`tavern_floor_table_${table}`);
  await shoot('floor');
  await staff.tap('tavern_entry_open_button');
  await staff.sees('Nothing chosen yet.');
  await staff.tap('tavern_entry_item_lager');
  await staff.tap('tavern_entry_item_lager');
  await staff.tap('tavern_entry_item_lemonade');
  await shoot('options');
  await staff.tap(`tavern_entry_option_${optionGroups[0].options[1].id}`);
  await staff.tap('tavern_entry_options_add_button');
  await staff.type('tavern_entry_note_field', 'No ice');
  await staff.sees('Total: €11.70'); // 2 × 3.80 + 2.90 + 1.20
  await shoot('order');
  await staff.tap('tavern_entry_send_button');
  await staff.sees(`order ${number} is in.`);
  await staff.tap('tavern_staff_nav_orders');
  await staff.sees('taken by ana@example.com', 5000); // Who set the venue up has no name.
  await shoot('board');
  await staff.tap('tavern_staff_open_bar');
  await staff.sees('No ice');
  await staff.tap('tavern_staff_back_button');
}

/** Somebody at the bar has no table, so the order goes by name. */
async function takeOrderByName(staff) {
  await staff.tap('tavern_staff_nav_orders');
  await staff.tap('tavern_entry_open_button');
  await staff.sees('Nothing chosen yet.');
  await staff.tap('tavern_entry_item_lager');
  await staff.tap('tavern_entry_table_field');
  await staff.page.getByRole('menuitem', { name: 'No table, by name' }).click();
  await staff.type('tavern_entry_name_field', 'Eva');
  await staff.page.screenshot({ path: join(outDir, 'entry_name.png') });
  await staff.tap('tavern_entry_send_button');
  await staff.sees('Eva: order ');
  await staff.sees('Takeaway: Eva', 5000);
  await staff.page.screenshot({ path: join(outDir, 'entry_name_board.png') });
}

/** One of the two lagers of the order `number` from takeOrder was a mistake. */
async function removeItem(staff, number) {
  const order = async () => {
    const { bills } = await staff.page.evaluate(() => fetch('/api/v1/bills/open').then((r) => r.json()));
    return bills.flatMap((bill) => bill.orders).find((one) => one.number === number);
  };
  const { table, total } = await order();
  await staff.tap('tavern_staff_nav_bills');
  await staff.tap(`tavern_bills_open_${table.name}`);
  await staff.tap(`tavern_bills_remove_${number}_0`);
  await staff.sees('Remove (€3.80)');
  await staff.page.screenshot({ path: join(outDir, 'remove_item.png') });
  await staff.tap('tavern_bills_confirm_button');
  await staff.sees('Removed: 1 × ');
  await staff.page.screenshot({ path: join(outDir, 'removed_item.png') });
  const now = await order();
  if (now.total.minorUnits !== total.minorUnits - 380) throw new Error(`the order costs ${now.total.minorUnits} now`);
  await staff.tap('tavern_bills_close_button');
  await staff.tap('tavern_staff_nav_orders');
  await staff.sees('Removed: 1 × ', 5000);
  await staff.page.screenshot({ path: join(outDir, 'removed_board.png') });
}

/** Eva's beer costs half, and then as much as before. */
async function discountBill(staff) {
  await staff.tap('tavern_staff_nav_bills');
  await staff.tap('tavern_bills_open_Eva');
  await staff.tap('tavern_bills_discount_button');
  await staff.tap('tavern_bills_percent_50');
  await staff.sees('The bill then comes to €1.90.');
  await staff.page.screenshot({ path: join(outDir, 'discount.png') });
  await staff.tap('tavern_bills_confirm_button');
  await staff.sees('Discount: 50 %');
  await staff.sees('instead of €3.80');
  await staff.page.screenshot({ path: join(outDir, 'discounted_bill.png') });
  await staff.tap('tavern_bills_discount_button');
  await staff.tap('tavern_bills_no_discount_button');
  await staff.seesNo('instead of €3.80');
  await staff.tap('tavern_bills_close_button');
}

/** The admin sees all that, with who did it, and can look for one kind of thing. */
async function lookAtActivity(staff) {
  await staff.tap('tavern_staff_nav_activity');
  await staff.sees('Discount taken back: 1 × House lager');
  await staff.sees('50% off 1 × House lager');
  await staff.sees('Removed 1 × House lager');
  await staff.page.screenshot({ path: join(outDir, 'activity.png') });
  await staff.tap('tavern_activity_group_field');
  await staff.tap('tavern_activity_group_money');
  await staff.sees('Reason: Warm beer');
  await staff.sees('-€1.00');
  await staff.seesNo('50% off');
  await staff.page.screenshot({ path: join(outDir, 'activity_money.png') });
}

/** What the admin did to the menu is in the activity log too. */
async function lookAtMenuChanges(staff) {
  await staff.tap('tavern_staff_nav_activity');
  await staff.tap('tavern_activity_group_field');
  await staff.tap('tavern_activity_group_menu');
  await staff.sees('Happy hour deleted: 50% off');
  await staff.sees('Happy hour added: 50% off');
  await staff.sees('Menu imported from a spreadsheet');
  await staff.sees('New items: 1, changed: 1');
  await staff.seesNo('Reason: Warm beer');
  await staff.page.screenshot({ path: join(outDir, 'activity_menu.png') });
}

/** So is what the admin did in the settings, and to the accounts. */
async function lookAtOtherChanges(staff) {
  const status = await staff.page.evaluate(() =>
    fetch('/api/v1/staff', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ displayName: 'Bor', email: 'bor@example.com', role: 'member' }),
    }).then((r) => r.status),
  );
  if (status !== 200) throw new Error(`staff: adding somebody gave ${status}`);
  await staff.tap('tavern_activity_group_field');
  await staff.tap('tavern_activity_group_settings');
  await staff.sees('Turned off: Reservations');
  await staff.sees('Turned on: Reservations');
  await staff.page.screenshot({ path: join(outDir, 'activity_settings.png') });
  await staff.tap('tavern_activity_group_field');
  await staff.tap('tavern_activity_group_staff');
  await staff.sees('Account added: Bor');
  await staff.sees('Not an admin');
  await staff.page.screenshot({ path: join(outDir, 'activity_staff.png') });
}

/** Everything costs half all day, for guests too, until the admin deletes that. */
async function haveHappyHour(browser, guestUrl, staff) {
  const shoot = (who, name) => who.page.screenshot({ path: join(outDir, `happy_${name}.png`) });
  await staff.tap('tavern_staff_nav_menu');
  await staff.sees('House lager');
  // It is below the menu, where Flutter has no semantics until it is near.
  await staff.page.mouse.move(640, 500);
  await staff.page.mouse.wheel(0, 10000);
  await staff.tap('tavern_menu_admin_add_happy_hour_button');
  for (const day of ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday']) {
    await staff.tap(`tavern_menu_admin_day_${day}`);
  }
  await staff.type('tavern_menu_admin_starts_field', '00:00');
  await staff.type('tavern_menu_admin_ends_field', '00:00');
  await staff.type('tavern_menu_admin_percent_field', '50');
  await shoot(staff, 'form');
  await staff.tap('tavern_menu_admin_save_button');
  await staff.sees('−50 % · The whole menu');
  await shoot(staff, 'admin');
  const guest = await open(browser, 'guest in a happy hour', guestUrl, { width: 390, height: 844 });
  await guest.sees('instead of €');
  await shoot(guest, 'guest');
  await guest.page.close();

  const id = await staff.page.evaluate(() => fetch('/api/v1/happy-hours').then((r) => r.json()).then((all) => all.happyHours[0].id));
  await staff.tap(`tavern_menu_admin_happy_hour_menu_${id}`);
  await staff.tap('tavern_menu_admin_delete');
  await staff.tap('tavern_menu_admin_confirm_button');
  await staff.seesNo('−50 %');
}

/** Guests can order drinks only on another day, also those who have one in the cart, until the admin takes that back. */
async function serveOnlySometimes(browser, guestUrl, staff) {
  const shoot = (who, name) => who.page.screenshot({ path: join(outDir, `serving_${name}.png`) });
  const { tables } = await staff.page.evaluate(() => fetch('/api/v1/tables').then((r) => r.json()));
  const guest = await open(browser, 'guest too late', `${guestUrl}/t/${tables[0].code}`, { width: 390, height: 844 });
  await guest.tap('tavern_order_add_lager');

  const editDrinks = async () => {
    await staff.tap('tavern_menu_admin_category_menu_drinks');
    await staff.tap('tavern_menu_admin_edit');
  };
  // Two days before or after today is another day in every time zone.
  const days = ['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday'];
  const other = days[(new Date().getUTCDay() + 3) % 7];
  await staff.page.reload(); // Back to the top.
  await staff.start();
  await staff.tap('tavern_staff_nav_menu');
  await editDrinks();
  await staff.tap('tavern_menu_admin_add_hours_button');
  await staff.tap(`tavern_menu_admin_hours_0_day_${other}`);
  await staff.type('tavern_menu_admin_hours_0_starts_field', '11:00');
  await staff.type('tavern_menu_admin_hours_0_ends_field', '15:00');
  await shoot(staff, 'form');
  await staff.tap('tavern_menu_admin_save_button');
  await staff.sees('11:00–15:00');
  await shoot(staff, 'admin');

  await guest.tap('tavern_order_cart_button');
  const { capabilities } = await guest.page.evaluate(() => fetch('/api/v1/bootstrap').then((r) => r.json()));
  if (capabilities.venueCodeEnabled) await guest.type('tavern_order_code_field', await venueCode(staff));
  await guest.tap('tavern_order_place_button');
  await guest.sees('is not served at this time');
  await shoot(guest, 'refused');
  // The browser reports the refusal too, and only that one is fine.
  const refusal = problems.findIndex((problem) => problem.startsWith('guest too late: ') && problem.includes('status of 409'));
  if (refusal >= 0) problems.splice(refusal, 1);
  await guest.page.goBack();
  await guest.sees('Not served now');
  await guest.page.mouse.move(195, 600);
  await guest.page.mouse.wheel(0, 10000); // What is not served now comes last.
  await guest.page.waitForTimeout(500);
  await shoot(guest, 'guest');
  await guest.page.close();

  await editDrinks();
  await staff.tap('tavern_menu_admin_hours_0_remove_button');
  await staff.tap('tavern_menu_admin_save_button');
  await staff.seesNo('11:00–15:00');
}

const outDir = join(root, 'build/preview/order_e2e');
mkdirSync(outDir, { recursive: true });
let browser;
let pages = {};
try {
  let [, , , guestUrl, token] = process.argv;
  let staffUrl = `${guestUrl}/staff`;
  const messages = await startMessages();
  if (!deployed) {
    const tavern = await startTavern(await startPostgres(), await startBesteron(() => guestUrl), messages.address);
    token = tavern.token;
    guestUrl = await serveApp('tavern_guest', tavern.port);
    staffUrl = await serveApp('tavern_staff', tavern.port);
  }
  browser = await chromium.launch({
    // Playwright's default is a smaller browser that has no notifications.
    channel: process.env.PREVIEW_CHANNEL ?? 'chromium',
    // `ignoreHTTPSErrors` does not count for service workers.
    args: deployed ? ['--ignore-certificate-errors'] : [],
  });

  const staff = await open(browser, 'staff', `${staffUrl}/#/setup/${token}`, { width: 1280, height: 800 });
  pages.staff = staff.page;
  await staff.type('auth_email_field', 'ana@example.com');
  await staff.type('auth_newPassword_field', 'kava ob petih');
  await staff.tap('auth_submit_button');
  await staff.sees('No open orders');
  await staff.tap('tavern_staff_nav_tables');
  for (const name of ['12', '40']) {
    await staff.tap('tavern_tables_add_button');
    await staff.type('tavern_tables_name_field', name);
    await staff.tap('tavern_tables_save_button');
    await staff.sees(name);
  }
  const { tables } = await staff.page.evaluate(() => fetch('/api/v1/tables').then((r) => r.json()));
  await drawFloorPlan(staff, tables);

  // One full keg, and one that is open. Each beer takes half a litre.
  await staff.tap('tavern_staff_nav_stock');
  await staff.tap('tavern_stock_add_button');
  await staff.type('tavern_stock_name_field', 'Lager keg');
  await staff.type('tavern_stock_container_field', '30');
  await staff.type('tavern_stock_low_field', '1');
  await staff.type('tavern_stock_fill_field', '4');
  await staff.type('tavern_stock_supplier_field', 'Example Brewery');
  await staff.tap('tavern_stock_add_use');
  await staff.tap('tavern_stock_use_lager');
  await staff.type('tavern_stock_amount_lager', '0.5');
  await staff.page.screenshot({ path: join(outDir, 'stock_form.png') });
  await staff.tap('tavern_stock_save_button');
  await staff.sees('Lager keg');
  const { items: kegs } = await staff.page.evaluate(() => fetch('/api/v1/stock').then((r) => r.json()));
  await staff.tap(`tavern_stock_count_${kegs[0].id}`);
  await staff.type('tavern_stock_count_field', '1');
  await staff.type('tavern_stock_open_field', '20');
  await staff.tap('tavern_stock_save_button');
  await staff.sees('Open: 20 of 30 l');
  await printShoppingList(staff);
  await staff.tap('tavern_staff_nav_orders');

  const guest = await open(browser, 'guest', `${guestUrl}/t/${tables[0].code}`, { width: 390, height: 844 });
  pages.guest = guest.page;
  await guest.sees('Table 12');
  for (let waits = 0; deployed && !loaded.has(`${guestUrl}/branding/logo.png`); waits++) {
    if (waits === 40) throw new Error('guest: no logo');
    await guest.page.waitForTimeout(250);
  }
  await guest.tap('tavern_order_add_lager');
  await guest.tap('tavern_order_more_lager');
  await guest.tap('tavern_order_cart_button');
  await guest.type('tavern_order_note_field', 'No ice');
  if (!deployed) await enterVenueCode(guest, staff);
  await guest.tap('tavern_order_place_button');
  await guest.sees('Order 1: Sent');

  // Much sooner than the 20 seconds after which the board asks by itself.
  await staff.sees('2 × House lager', 5000);
  await staff.sees('No ice');
  await staff.page.screenshot({ path: join(outDir, 'staff.png') });
  await staff.tap('tavern_staff_nav_stock');
  await staff.sees('Open: 19 of 30 l');
  await staff.page.screenshot({ path: join(outDir, 'stock.png') });
  await staff.tap('tavern_staff_nav_orders');
  await staff.tap('tavern_board_next_1');
  await staff.sees('In progress (1)');
  await guest.sees('Order 1: Being prepared', 20000); // It asks every 15 seconds.
  await guest.page.screenshot({ path: join(outDir, 'guest.png') });

  // The bar makes all of it, so the order is ready.
  await staff.tap('tavern_staff_open_bar');
  await staff.sees('Bar (1)');
  await staff.page.screenshot({ path: join(outDir, 'bar.png') });
  await staff.tap('tavern_tickets_done_1');
  await staff.sees('Nothing to make');
  await staff.tap('tavern_staff_back_button');
  await staff.sees('Ready (1)');

  await guest.page.getByRole('button', { name: 'Back' }).click();
  await guest.page.waitForTimeout(500); // Until the menu has slid in.
  if (!deployed) await askForSong(guest, staff);
  await guest.tap('tavern_order_ask_bill_button');
  await guest.sees('The bill is on the way');
  await guest.page.screenshot({ path: join(outDir, 'guest_called.png') });
  await staff.sees('Asks for the bill', 5000);
  await staff.page.screenshot({ path: join(outDir, 'staff_called.png') });

  // The floor shows the call and the bill, and the waiter finishes the call there.
  await staff.tap('tavern_staff_nav_floor');
  await staff.tap(`tavern_floor_table_${tables[0].id}`);
  await staff.sees('Left to pay: €7.60');
  await staff.page.screenshot({ path: join(outDir, 'floor.png') });
  await staff.tap('tavern_floor_done_bill');
  await guest.sees('Ask for the bill', 20000); // It asks every 15 seconds.

  await staff.tap('tavern_staff_nav_bills');
  await staff.tap('tavern_bills_open_12');
  await staff.tap('tavern_bills_move_button');
  await staff.tap('tavern_bills_move_to_40');
  await staff.sees('Table 40');
  await staff.tap('tavern_bills_open_40');
  await staff.sees('Not served yet');
  await staff.page.screenshot({ path: join(outDir, 'bill.png') });
  // Two people share it: one pays by card, the other one the rest in cash.
  await staff.tap('tavern_bills_part_split');
  await staff.tap('tavern_bills_card_button');
  await staff.tap('tavern_bills_confirm_button');
  await staff.sees('−€3.80');
  await staff.tap('tavern_bills_part_all');
  await staff.tap('tavern_bills_cash_button');
  await staff.page.screenshot({ path: join(outDir, 'confirm.png') });
  await staff.tap('tavern_bills_confirm_button');
  await staff.sees('No open bills');
  const { bills } = await staff.page.evaluate(() => fetch('/api/v1/bills/open').then((r) => r.json()));
  if (bills.length) throw new Error(`the bill is still open: ${JSON.stringify(bills)}`);
  await staff.page.screenshot({ path: join(outDir, 'paid.png') });

  // The cash was a wrong tap, so the bill opens again and is paid once more.
  const lastPaid = () =>
    staff.page.evaluate(() =>
      fetch('/api/v1/bills/paid', { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' })
        .then((r) => r.json())
        .then(({ bills }) => bills[0]?.payments ?? []),
    );
  const [, cash] = await lastPaid();
  await staff.tap('tavern_bills_paid_button');
  await staff.sees('Undo');
  await staff.page.screenshot({ path: join(outDir, 'paid_bills.png') });
  await staff.tap(`tavern_bills_undo_${cash.id}`);
  await staff.page.screenshot({ path: join(outDir, 'undo.png') });
  await staff.tap('tavern_bills_confirm_button');
  await staff.sees('The bill is open again.');
  await staff.tap('tavern_bills_paid_close_button');
  await staff.tap('tavern_bills_open_40');
  await staff.sees('−€3.80');
  await staff.page.screenshot({ path: join(outDir, 'reopened.png') });
  await staff.tap('tavern_bills_cash_button');
  await staff.tap('tavern_bills_confirm_button');
  await staff.sees('No open bills');
  // The other guest gets some of the money back.
  const [card] = await lastPaid();
  await staff.tap('tavern_bills_paid_button');
  await staff.tap(`tavern_bills_refund_${card.id}`);
  await staff.type('tavern_bills_refund_amount_field', '1');
  await staff.type('tavern_bills_refund_reason_field', 'Warm beer');
  await staff.page.screenshot({ path: join(outDir, 'refund.png') });
  await staff.tap('tavern_bills_refund_save_button');
  await staff.sees('Refund recorded: €1.00, Card.');
  await staff.sees('Given back: €1.00');
  await staff.page.screenshot({ path: join(outDir, 'refunded.png') });
  await staff.tap('tavern_bills_paid_close_button');

  // The shift ends: count the cash, and look at the report on paper.
  await staff.tap('tavern_staff_nav_cash');
  await staff.sees('Cash taken');
  await staff.sees('Given back by card');
  await staff.page.screenshot({ path: join(outDir, 'cash_open.png') });
  await staff.tap('tavern_cash_count_button');
  await staff.type('tavern_cash_float_field', '100');
  await staff.type('tavern_cash_counted_field', '103.30');
  await staff.sees('-€0.50');
  await staff.page.screenshot({ path: join(outDir, 'cash_count.png') });
  await staff.tap('tavern_cash_save_button');
  await staff.sees('Cash report 1');
  await staff.page.screenshot({ path: join(outDir, 'cash_report.png') });
  const paper = staff.page.waitForEvent('popup');
  await staff.tap('tavern_cash_print_button');
  await (await paper).getByText('Cash report 1').waitFor({ timeout: 10000 });
  await (await paper).screenshot({ path: join(outDir, 'cash_paper.png') });
  await (await paper).close();
  await staff.tap('tavern_cash_close_button');
  await staff.sees('There is nothing to count');

  await staff.tap('tavern_staff_nav_shifts');
  await staff.tap('tavern_shifts_types_button');
  await staff.tap('tavern_shifts_add_type_button');
  await staff.type('tavern_shifts_starts_field', '18');
  await staff.type('tavern_shifts_ends_field', '2:00');
  await staff.type('tavern_shifts_name_field', 'Evening');
  await staff.tap('tavern_shifts_save_button');
  await staff.sees('18:00–02:00');
  await staff.tap('tavern_shifts_close_types_button');
  await staff.tap('tavern_shifts_add_button');
  await staff.tap('tavern_shifts_person_field');
  const { accountId } = await staff.page.evaluate(() => fetch('/api/v1/staff/me').then((r) => r.json()));
  await staff.tap(`tavern_shifts_person_${accountId}`);
  const { types: kinds } = await staff.page.evaluate(() =>
    fetch('/api/v1/shifts/week', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: '{"firstDay":"2026-01-05"}',
    }).then((r) => r.json()),
  );
  await staff.tap(`tavern_shifts_use_${kinds[0].id}`);
  await staff.sees('8 h, ends the next day');
  await staff.page.screenshot({ path: join(outDir, 'shift_form.png') });
  await staff.tap('tavern_shifts_save_button');
  await staff.sees('Admin without a name (you)');
  await staff.sees('Hours this week');
  await staff.page.screenshot({ path: join(outDir, 'shifts.png') });

  await staff.tap('tavern_staff_nav_recipes');
  await staff.tap('tavern_recipes_add_button');
  await staff.tap('tavern_recipes_item_field');
  await staff.page.getByRole('menuitem', { name: 'House lager' }).click();
  await staff.type('tavern_recipes_name_field', 'Shandy');
  await staff.type('tavern_recipes_ingredients_field', '250 ml lager\n250 ml lemonade');
  await staff.type('tavern_recipes_steps_field', 'Pour the lemonade.\nAdd the lager slowly.');
  await staff.page.screenshot({ path: join(outDir, 'recipe_form.png') });
  await staff.tap('tavern_recipes_save_button');
  await staff.sees('Shandy');
  const { recipes } = await staff.page.evaluate(() => fetch('/api/v1/recipes').then((r) => r.json()));
  await staff.tap(`tavern_recipes_open_${recipes[0].id}`);
  await staff.sees('Add the lager slowly.');
  await staff.page.screenshot({ path: join(outDir, 'recipe.png') });
  await staff.tap('tavern_recipes_close_button');

  await tickOff(staff);

  // One paid order with two beers.
  await staff.tap('tavern_staff_nav_statistics');
  await staff.sees('€7.60');
  await staff.sees('Card €3.80');
  await staff.page.screenshot({ path: join(outDir, 'statistics.png') });
  // The accountant gets the same numbers: two beers, the refund, and the count
  // with 50 cents missing.
  await staff.tap('tavern_statistics_export_button');
  for (const [kind, name, numbers] of [
    ['days', 'sales-by-day', ',EUR,1,7.60,3.80,3.80,0.00,7.60,0.00,1.00,0.00,1.00,6.60'],
    ['items', 'items-sold', 'House lager,2,7.60,EUR'],
    ['cashReports', 'cash-reports', ',-0.50,'],
  ]) {
    const download = staff.page.waitForEvent('download', { timeout: 10000 });
    await staff.tap(`tavern_statistics_export_${kind}`);
    const file = await download;
    const text = readFileSync(await file.path(), 'utf8');
    if (!file.suggestedFilename().startsWith(name) || !text.includes(numbers)) {
      throw new Error(`${file.suggestedFilename()} has no ${numbers}: ${text}`);
    }
    writeFileSync(join(outDir, `${name}.csv`), text);
    await staff.sees('Downloaded:');
  }
  await staff.page.screenshot({ path: join(outDir, 'accountant.png') });
  await staff.tap('tavern_statistics_export_close_button');
  // Further down, where the page only builds it once it is near.
  await staff.page.mouse.move(700, 500);
  await staff.page.mouse.wheel(0, 3000);
  await staff.sees('2 × House lager');

  const photos = await publishEvents(staff);
  loaded.clear(); // The staff may have the same addresses as the guests.
  await guest.page.reload();
  await guest.start();
  await guest.tap('tavern_events_button');
  await guest.sees('Today, 23:59');
  await guest.sees('Teams of up to six.');
  await showsPhoto(guest.page, `${guestUrl}/api/v1/photos/${photos[1]}/small`);
  await guest.page.screenshot({ path: join(outDir, 'guest_events.png') });
  await guest.tap(`tavern_events_photo_${photos[1]}`);
  await guest.sees('1 / 2');
  await guest.tap('tavern_events_next_button');
  await guest.sees('2 / 2');
  await showsPhoto(guest.page, `${guestUrl}/api/v1/photos/${photos[2]}`);
  await guest.page.screenshot({ path: join(outDir, 'guest_photo.png') });
  await guest.tap('tavern_events_close_button');
  await guest.tap('tavern_events_back_button');

  await playQuiz(browser, staff, guest, guestUrl);

  await staff.tap('tavern_staff_nav_settings');
  await staff.tap('tavern_staff_api_keys');
  await staff.type('auth_password_field', 'kava ob petih');
  await staff.tap('auth_submit_button');
  await staff.tap('tavern_integrations_edit_payments');
  await staff.type('tavern_integrations_client_id_field', '42');
  await staff.type('tavern_integrations_payment_key_field', 'example-key-9876543210');
  await staff.type('tavern_integrations_api_key_field', 'example-key-0123456789');
  await staff.tap('tavern_integrations_confirm_button');
  await staff.sees('Ends in 6789');
  await staff.tap('tavern_integrations_edit_aiLlm');
  await staff.tap('tavern_integrations_service_openai');
  await staff.type('tavern_integrations_server_field', 'api.example.com/v1');
  await staff.type('tavern_integrations_model_field', 'example-model');
  await staff.type('tavern_integrations_api_key_field', 'example-key-0123454321');
  await staff.page.screenshot({ path: join(outDir, 'ai_key.png') });
  await staff.tap('tavern_integrations_confirm_button');
  await staff.sees('Ends in 4321');
  if (!deployed) {
    await staff.tap('tavern_integrations_edit_email');
    await staff.tap('tavern_integrations_service_resend');
    await staff.type('tavern_integrations_sender_field', 'tables@example.com');
    await staff.type('tavern_integrations_api_key_field', 'example-key-5656787890');
    await staff.page.screenshot({ path: join(outDir, 'email_key.png') });
    await staff.tap('tavern_integrations_confirm_button');
    await staff.sees('Ends in 7890');
  }
  await staff.page.screenshot({ path: join(outDir, 'api_keys.png') });
  await staff.tap('tavern_staff_settings_back');

  if (!deployed) {
    await staff.tap('tavern_staff_nav_bills');
    await guest.page.reload(); // Only now can guests pay online.
    await guest.start();
    await guest.tap('tavern_order_add_lager');
    await guest.tap('tavern_order_cart_button');
    await guest.tap('tavern_order_place_button');
    await guest.sees('Order 2: Sent');

    // The bar reads how to make it, right from the order.
    await staff.tap('tavern_staff_nav_orders');
    await staff.tap('tavern_staff_open_bar');
    await staff.sees('Bar (1)');
    await staff.page.screenshot({ path: join(outDir, 'bar_with_recipe.png') });
    await staff.tap('tavern_tickets_recipe_2_0');
    await staff.sees('Add the lager slowly.');
    await staff.page.screenshot({ path: join(outDir, 'bar_recipe.png') });
    await staff.tap('tavern_recipes_close_button');
    await staff.tap('tavern_staff_back_button');
    await staff.tap('tavern_staff_nav_bills');
    await guest.page.getByRole('button', { name: 'Back' }).click();
    await guest.sees('Pay online: €3.80');
    await guest.page.screenshot({ path: join(outDir, 'guest_can_pay.png') });
    for (const [button, result] of [
      ['Cancel', 'The payment did not go through'],
      ['Pay', 'Your bill is paid'],
    ]) {
      await guest.page.waitForTimeout(500); // Until the menu has slid in.
      await guest.tap('tavern_order_bill_button');
      await guest.sees('This is the bill for your whole table');
      await guest.type('tavern_order_email_field', 'guest@example.com');
      await guest.page.screenshot({ path: join(outDir, 'guest_pays.png') });
      await guest.tap('tavern_order_pay_button');
      await guest.page.getByText('3.80 EUR').waitFor();
      await staff.sees('A guest is paying online now', 5000);
      await staff.page.screenshot({ path: join(outDir, 'staff_paying_online.png') });
      await guest.page.getByRole('link', { name: button, exact: true }).click();
      await guest.start();
      await guest.sees(result);
      await staff.seesNo('A guest is paying online now', 5000);
    }
    await guest.page.screenshot({ path: join(outDir, 'guest_paid.png') });
    await staff.sees('No open bills', 5000);
    await staff.tap('tavern_staff_nav_settings');
  }

  // Last, because the server would send later orders to that browser's service.
  await getNotified('staff', staff, 'tavern_notifications_switch', '/push/subscribe', staffMessages);
  await staff.page.screenshot({ path: join(outDir, 'notifications.png') });

  if (!deployed) {
    const till = await startTill();
    await staff.tap('tavern_staff_api_keys');
    await staff.tap('tavern_integrations_edit_posFiscal');
    await staff.type('tavern_integrations_server_field', till.address);
    await staff.type('tavern_integrations_business_id_field', 'venue-1');
    await staff.type('tavern_integrations_client_id_field', 'example-client');
    await staff.type('tavern_integrations_client_secret_field', 'example-secret-1234567');
    await staff.page.screenshot({ path: join(outDir, 'till_key.png') });
    await staff.tap('tavern_integrations_confirm_button');
    await staff.sees('Ends in 4567');
    await staff.tap('tavern_staff_settings_back');
    await staff.tap('tavern_staff_till');
    await staff.tap('tavern_fiscal_cash');
    await staff.tap('tavern_fiscal_cash_1');
    await staff.tap('tavern_fiscal_card');
    await staff.tap('tavern_fiscal_card_2');
    await staff.tap('tavern_fiscal_online');
    await staff.tap('tavern_fiscal_online_2');
    await staff.tap('tavern_fiscal_match');
    await staff.sees('Found 1');
    await staff.tap('tavern_fiscal_on');
    await staff.page.screenshot({ path: join(outDir, 'till_setup.png') });
    await staff.tap('tavern_fiscal_save');
    await staff.sees('Send real sales from now on?');
    await staff.page.screenshot({ path: join(outDir, 'till_warning.png') });
    await staff.tap('tavern_fiscal_confirm');
    await staff.sees('Saved');

    await guest.tap('tavern_order_add_lager');
    await guest.tap('tavern_order_cart_button');
    // The guest has been away to pay, but the app still knows the code.
    await guest.tap('tavern_order_place_button');
    await guest.sees('Order 3: Sent');
    await staff.tap('tavern_staff_nav_bills');
    await staff.tap('tavern_bills_open_12');
    await staff.tap('tavern_bills_cash_button');
    await staff.tap('tavern_bills_confirm_button');
    await staff.sees('Fiscal receipts that need you: 1');
    await staff.page.screenshot({ path: join(outDir, 'receipt_notice.png') });
    await staff.tap('tavern_staff_fiscal_notice');
    await staff.sees('The till refused this bill.');
    await staff.page.screenshot({ path: join(outDir, 'receipt_refused.png') });
    await staff.page.locator('[flt-semantics-identifier^="tavern_fiscal_retry_"]').click();
    await staff.sees('Issued');
    await staff.page.screenshot({ path: join(outDir, 'receipt_issued.png') });
    const [{ payments, articles }] = till.sales.slice(-1);
    if (till.sales.length !== 2 || payments[0].payment_id !== 1 || articles[0].article_id !== 42) {
      throw new Error(`the till got ${JSON.stringify(till.sales)}`);
    }

    // The till also makes the receipt when the guest pays online.
    await guest.page.getByRole('button', { name: 'Back' }).click();
    await guest.tap('tavern_order_add_lager');
    await guest.tap('tavern_order_cart_button');
    await guest.tap('tavern_order_place_button');
    await guest.sees('Order 4: Sent');
    await guest.page.getByRole('button', { name: 'Back' }).click();
    await guest.page.waitForTimeout(500); // Until the menu has slid in.
    await guest.tap('tavern_order_bill_button');
    await guest.type('tavern_order_email_field', 'guest@example.com');
    await guest.tap('tavern_order_pay_button');
    await guest.page.getByRole('link', { name: 'Pay', exact: true }).click();
    await guest.start();
    await guest.sees('Your bill is paid');
    for (let i = 0; i < 20 && till.sales.length < 3; i++) await staff.page.waitForTimeout(500);
    if (till.sales[2]?.payments[0].payment_id !== 2) throw new Error(`the till got ${JSON.stringify(till.sales)}`);

    // The server has read the till's last month since it got the key. Two days
    // ago are over in every time zone.
    await staff.tap('tavern_staff_nav_statistics');
    await staff.tap('tavern_statistics_from_till');
    await staff.tap('tavern_statistics_day');
    await staff.tap('tavern_statistics_previous_button');
    await staff.tap('tavern_statistics_previous_button');
    await staff.sees('Only in the till €12.00');
    await staff.sees('Tavern has read all of these days that are over.');
    await staff.sees('3 × House lager');
    await staff.tap('tavern_statistics_month'); // The one of that day.
    await staff.sees('Sales by day');
    await staff.page.screenshot({ path: join(outDir, 'till_statistics.png') });

    // The assistant only suggests. The stock changes when the admin confirms.
    const model = await startModel();
    await staff.tap('tavern_staff_nav_settings');
    await staff.tap('tavern_staff_api_keys');
    await staff.tap('tavern_integrations_edit_aiLlm');
    await staff.tap('tavern_integrations_service_openai');
    await staff.type('tavern_integrations_server_field', model.address);
    await staff.type('tavern_integrations_model_field', 'example-model');
    await staff.type('tavern_integrations_api_key_field', 'example-key-1212343456');
    await staff.tap('tavern_integrations_confirm_button');
    await staff.sees('Ends in 3456');
    const count = () =>
      staff.page.evaluate(() => fetch('/api/v1/stock').then((r) => r.json())).then(({ items }) => items[0].inStock);
    const before = await count();
    await staff.page.reload();
    await staff.start();
    await staff.tap('tavern_staff_nav_assistant');
    await staff.sees('What is sold out?');
    await staff.page.screenshot({ path: join(outDir, 'assistant.png') });
    await staff.type('tavern_assistant_question_field', '2 kegs of lager came. Add them.');
    await staff.tap('tavern_assistant_send_button');
    await staff.sees('I can add 2 kegs of lager');
    await staff.page.screenshot({ path: join(outDir, 'assistant_suggests.png') });
    if ((await count()) !== before) throw new Error('the assistant changed the stock by itself');
    await staff.tap('tavern_assistant_confirm_0_0');
    await staff.sees('Done');
    await staff.page.screenshot({ path: join(outDir, 'assistant_done.png') });
    if ((await count()) !== before + 2) throw new Error(`there are ${await count()} kegs, not ${before + 2}`);
    if (model.problems.length) throw new Error(`the model: ${model.problems.join(', ')}`);
  }

  await orderWithOptions(staff, guest, deployed ? 2 : 5);
  if (!deployed) await takeAway(browser, guestUrl, staff, 6);
  await takeOrder(staff, tables[0].id, deployed ? 3 : 7);
  await removeItem(staff, deployed ? 3 : 7);
  await takeOrderByName(staff);
  await discountBill(staff);
  await lookAtActivity(staff);
  await importMenu(staff);

  // The server has seen how the calls to the other services went.
  await staff.tap('tavern_staff_nav_settings');
  await staff.tap('tavern_staff_health');
  await staff.sees('Running for');
  if (!deployed) {
    await staff.sees('1 thing needs attention.'); // Nobody makes backups here.
    await staff.sees('There is no backup that the server knows of.');
    await staff.sees('Online payments\nWorked');
    await staff.sees('AI assistant\nWorked');
  }
  await staff.page.screenshot({ path: join(outDir, 'health.png') });
  await changeBranding(browser, guestUrl, staff);
  await changeHours(browser, guestUrl, staff);
  await switchFeatures(browser, guestUrl, staff);
  await reserveTable(browser, guestUrl, staff, messages.emails);
  await haveHappyHour(browser, guestUrl, staff);
  await serveOnlySometimes(browser, guestUrl, staff);
  await lookAtMenuChanges(staff);
  await lookAtOtherChanges(staff);

  // On a phone, the sections that do not fit are behind a button.
  // A tooltip that is open while the window changes trips an assertion in Flutter.
  await staff.page.mouse.move(640, 700);
  await staff.page.waitForTimeout(1000);
  await staff.page.setViewportSize({ width: 390, height: 844 });
  await staff.tap('tavern_staff_nav_more');
  await staff.page.waitForTimeout(500); // Until the menu is open.
  await staff.page.screenshot({ path: join(outDir, 'more.png') });
  await staff.tap('tavern_staff_nav_tables');
  await staff.sees('Add table');
  if (problems.length) throw new Error(problems.join('\n'));

  const [online, till] = deployed ? ['', ''] : [', also online', ', the till made receipts and said what it sold, and the assistant added a delivery'];
  console.log(`ORDER_E2E_OK: a guest ordered, called, moved, paid${online}, and chose extras, and the admin counted the cash, planned a shift, wrote a recipe, hosted a quiz, saved API keys, and got notifications${till}`);
} catch (e) {
  for (const [who, page] of Object.entries(pages)) {
    await page.screenshot({ path: join(outDir, `failed_${who}.png`) }).catch(() => {});
  }
  console.error(`ORDER_E2E_FAILED: ${[e.message, ...problems].join('\n')}`);
  process.exitCode = 1;
} finally {
  await browser?.close();
  for (const step of cleanUp.reverse()) step();
  process.exit(); // The servers here would keep Node alive.
}
