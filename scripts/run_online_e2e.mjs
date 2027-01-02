#!/usr/bin/env node
// Two people play Corsair online, each in a browser of their own: new accounts
// with a ready deck, a private room, a host who reloads the page and looks at
// their decks until the friend joins with the code, the first moves, advice for
// one of them, a connection that says nothing any more, one that breaks,
// leaving the table and coming back, the end, another match, and one in the
// arena. Each sees the playmat and sleeves that the other one has chosen, also a
// picture from the device of the other, and finds the other in the list of those
// who are online. Somebody else watches one of the matches,
// and then the voyage of one of the two, who goes on with it on another device.
// At last, all three play a tournament.
// Real app, real server, and an empty
// Postgres that is gone afterwards.
//
// Usage: node scripts/run_online_e2e.mjs [--no-build] [--part meet|tournament]
// `--part` runs only the tournament, or only all before it, so that CI can use two machines.
// `--no-build` uses the web build that is there, such as that of run_flows.mjs.
// Needs the Postgres programs, as the server tests do. Saves screenshots in
// build/preview/online_e2e.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createReadStream, existsSync, mkdirSync, mkdtempSync, readdirSync, rmSync, statSync } from 'node:fs';
import { createServer, request as httpRequest } from 'node:http';
import { createRequire } from 'node:module';
import { connect, createServer as createNetServer } from 'node:net';
import { tmpdir } from 'node:os';
import { extname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(fileURLToPath(import.meta.url), '../..');
const serverDir = join(root, 'apps/corsair_server');
const webDir = join(root, 'apps/corsair/build/web');
const outDir = join(root, 'build/preview/online_e2e');
const { chromium } = createRequire(import.meta.url)('playwright');
const cleanUp = [];
const part = process.argv.includes('--part') ? process.argv[process.argv.indexOf('--part') + 1] : 'all';
assert(['all', 'meet', 'tournament'].includes(part), `there is no part ${part}`);
const pause = (ms) => new Promise((done) => setTimeout(done, ms));

const freePort = () =>
  new Promise((done) => {
    const probe = createNetServer().listen(0, '127.0.0.1', () => {
      const { port } = probe.address();
      probe.close(() => done(port));
    });
  });

/** Starts an empty Postgres and returns its address. As in run_order_e2e.mjs. */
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

/** Starts Corsair's server and returns its port. */
async function startCorsair(databaseUrl) {
  mkdirSync(join(root, 'build'), { recursive: true });
  const exe = join(root, 'build/corsair_server_e2e');
  execFileSync('dart', ['compile', 'exe', 'bin/corsair_server.dart', '-o', exe], { cwd: serverDir, stdio: 'ignore' });
  const port = await freePort();
  const server = spawn(exe, [], {
    cwd: serverDir,
    stdio: ['ignore', 'ignore', 'inherit'],
    env: {
      ...process.env,
      HOST: '127.0.0.1',
      PORT: `${port}`,
      DATABASE_URL: databaseUrl,
      MIGRATIONS_DIR: join(serverDir, 'migrations'),
      AUTH_MIGRATIONS_DIR: join(root, 'packages/realm_auth/migrations'),
    },
  });
  cleanUp.push(() => server.kill());
  for (let tries = 0; tries < 150; tries++) {
    if (await fetch(`http://127.0.0.1:${port}/health`).then((answer) => answer.ok, () => false)) return port;
    await pause(100);
  }
  throw new Error('the server did not start');
}

const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.css': 'text/css',
};

/**
 * An address with the app and the server for one player, whose connection can
 * be cut (`cut`), or say nothing any more without closing (`hush`), as when the
 * Wi-Fi is gone, until it is `back`.
 */
async function startLine(serverPort) {
  let mode = 'up';
  const pairs = new Set();
  const server = createServer((req, res) => {
    if (mode === 'cut') return req.socket.destroy();
    if (mode === 'silent') return undefined;
    if (req.url.startsWith('/api/')) {
      const { url: path, method, headers } = req;
      const onward = httpRequest({ host: '127.0.0.1', port: serverPort, path, method, headers }, (answer) => {
        res.writeHead(answer.statusCode, answer.headers);
        answer.pipe(res);
      });
      onward.on('error', () => res.writeHead(502).end());
      return req.pipe(onward);
    }
    let file = resolve(join(webDir, decodeURIComponent(new URL(req.url, 'http://x').pathname)));
    if (!file.startsWith(webDir + sep) || !existsSync(file) || statSync(file).isDirectory()) {
      file = join(webDir, 'index.html');
    }
    res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' });
    return createReadStream(file).pipe(res);
  });
  server.on('upgrade', (req, page, head) => {
    page.on('error', () => {});
    if (mode === 'cut') return page.destroy();
    if (mode === 'silent') return undefined; // It hears nothing, not even a refusal.
    const onward = connect(serverPort, '127.0.0.1');
    const pair = { ends: [page, onward], isSilent: false };
    pairs.add(pair);
    const headers = Object.entries(req.headers).map(([name, value]) => `${name}: ${value}\r\n`);
    onward.write(`GET ${req.url} HTTP/1.1\r\n${headers.join('')}\r\n`);
    onward.write(head);
    for (const [from, to] of [[page, onward], [onward, page]]) {
      from.on('error', () => {});
      from.on('data', (data) => pair.isSilent || to.write(data));
      from.on('close', () => {
        pairs.delete(pair);
        if (!pair.isSilent) to.destroy();
      });
    }
    return undefined;
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  cleanUp.push(() => server.close());
  return {
    url: `http://localhost:${server.address().port}/`,
    cut() {
      mode = 'cut';
      for (const { ends } of pairs) for (const end of ends) end.destroy();
    },
    hush() {
      mode = 'silent';
      for (const pair of pairs) pair.isSilent = true;
    },
    back() {
      mode = 'up';
    },
  };
}

/** Somebody who plays, with a browser of their own. */
class Player {
  constructor(name, page, line) {
    Object.assign(this, { name, page, line, problems: [], looks: {}, pictures: 0 });
    page.on('response', (response) => {
      if (response.url().endsWith('/matches/pictures/get') && response.ok()) this.pictures++;
    });
    // Nothing on the page says in words what the other side looks like.
    page.on('websocket', (socket) => {
      if (socket.url().includes('/matches/')) this.looks = {};
      socket.on('framereceived', ({ payload }) => {
        const message = String(payload).startsWith('{"type":"looks"') && JSON.parse(payload);
        if (message) this.looks = message.looks;
      });
    });
    page.on('pageerror', (error) => this.problems.push(error.message));
    page.on('console', (message) => {
      const text = message.text();
      // A browser reports each connection that breaks, and here they do.
      const isLost = /^WebSocket connection to |^Failed to load resource: net::/.test(text);
      if ((message.type() === 'error' && !isLost) || text.includes('EXCEPTION CAUGHT')) this.problems.push(text);
    });
  }

  async open(path) {
    // By way of another page, since a new #/ alone does not load the app again.
    await this.page.goto('about:blank');
    await this.page.goto(`${this.line.url}#${path}`);
    const button = this.page.locator('flt-semantics-placeholder');
    await button.waitFor({ state: 'attached', timeout: 60_000 });
    await button.evaluate((node) => node.click());
  }

  /** Everything that a screen reader finds. */
  things() {
    return this.page.evaluate(() =>
      [...document.querySelectorAll('flt-semantics-host *')].map((node) => {
        const { x, y, width, height } = node.getBoundingClientRect();
        return {
          id: node.getAttribute('flt-semantics-identifier'),
          label: node.getAttribute('aria-label') ?? node.innerText ?? '',
          isButton: node.matches('[role=button], [flt-tappable], input'),
          isOff: node.getAttribute('aria-disabled') === 'true' || !!node.querySelector('[aria-disabled=true]'),
          x: x + width / 2,
          y: y + height / 2,
        };
      }),
    );
  }

  async until(what, test, seconds = 20) {
    const end = Date.now() + seconds * 1000;
    do {
      const found = test(await this.things());
      if (found) return found;
      await pause(150);
    } while (Date.now() < end);
    const seen = (await this.things()).map(({ id, label }) => id ?? label.slice(0, 60)).filter(Boolean);
    throw new Error(`${this.name} waited ${seconds} seconds for ${what}, and sees ${[...new Set(seen)].join(' | ')}`);
  }

  sees(text, seconds) {
    return this.until(`"${text}"`, (things) => things.some(({ label }) => label.includes(text)), seconds);
  }

  seesNot(text, seconds) {
    return this.until(`"${text}" to go`, (things) => !things.some(({ label }) => label.includes(text)), seconds);
  }

  /** By place, because the preview of a card covers what is below it. */
  async click({ x, y }) {
    await this.page.mouse.move(x, y);
    await pause(50);
    await this.page.mouse.down();
    await this.page.mouse.up();
    await pause(400);
  }

  /** Taps what has this identifier or label, which can be below the fold. */
  async tap(name, seconds) {
    await this.until(name, (things) => things.some((thing) => thing.id === name || thing.label === name), seconds);
    const node = this.page
      .locator(`[flt-semantics-identifier="${name}"], flt-semantics[role=button]:text-is("${name}"), [aria-label="${name}"]`)
      .last();
    // The preview of a card below the pointer could cover it.
    await this.page.mouse.move(0, 0);
    // For half a second after the mouse moves, Flutter hides the overflow of a
    // list and does not follow when it scrolls, so the click would miss.
    await node.evaluate(async (element) => {
      const isDeaf = (node) =>
        node && ((node.scrollHeight > node.clientHeight + 1 && getComputedStyle(node).overflowY === 'hidden') ||
          isDeaf(node.parentElement));
      for (let tries = 0; isDeaf(element) && tries < 20; tries++) await new Promise((done) => setTimeout(done, 100));
      element.scrollIntoView({ block: 'center' });
    });
    await pause(300);
    await node.click({ timeout: 10_000 });
    await pause(400);
  }

  async type(name, text) {
    await this.tap(name);
    await this.page.keyboard.insertText(text);
    await pause(200);
  }

  async post(path, body) {
    const status = await this.page.evaluate(
      async ([path, body]) =>
        (await fetch(`/api/v1/${path}`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(body),
        })).status,
      [path, body],
    );
    assert(status < 300, `${path}: ${status}`);
  }

  /** Drafts the first card of each offer, until the deck in the arena is ready. */
  async draft() {
    await this.page.evaluate(async () => {
      const post = async (path, body) => {
        const answer = await fetch(`/api/v1/arena/${path}`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(body),
        });
        if (!answer.ok) throw new Error(`${path}: ${answer.status} ${await answer.text()}`);
        return (await answer.json()).run;
      };
      let run = await post('start', {});
      while (run.leaderIds.length || run.cardIds.length) {
        const step = run.leaderIds.length
          ? { kind: 'leader', leaderId: run.leaderIds[0] }
          : { kind: 'pick', cardId: run.cardIds[0] };
        run = await post('step', { runId: run.id, seen: run.run.steps, step });
      }
    });
  }

  shot(name) {
    return this.page.screenshot({ path: join(outDir, `${name}_${this.name}.png`) });
  }

  /** Answers what the match asks, or ends the turn. Whether there was anything. */
  async move() {
    const things = (await this.things()).filter(({ isOff }) => !isOff);
    const answer = [
      'go_first', 'keep_hand', 'arrange_done', 'arrange_top', 'no_block', 'pass_counter', 'take_none', 'skip_targets', 'skip_ability', 'end_turn',
    ].map((name) => things.find(({ id }) => id === `corsair_${name}`)).find(Boolean);
    if (answer) await this.click(answer);
    return Boolean(answer);
  }
}

const isInMatch = (things) => things.some(({ id }) => id === 'corsair_table_menu');
const roundOf = (things) => Number(things.map(({ label }) => label.match(/\bTurn (\d+)/)?.[1]).find(Boolean) ?? 0);

/** Both go on until the match is in `turn`. */
async function playUntil(players, turn) {
  for (let tries = 0; tries < 60; tries++) {
    if (roundOf(await players[0].things()) >= turn) return;
    let moved = false;
    for (const player of players) moved = (await player.move()) || moved;
    if (!moved) await pause(300);
  }
  throw new Error(`the match did not get to turn ${turn}`);
}

/** Somebody watches the voyage of `ana`, who loses the connection and leaves. */
async function watchVoyage(cleo, ana) {
  await ana.open('/lobby');
  for (const step of ['corsair_mode_voyage_button', 'corsair_voyage_start_0', 'corsair_voyage_place_0_0', 'corsair_voyage_fight']) {
    await ana.tap(step);
  }
  await ana.until('the fight', isInMatch);
  await cleo.until('Ana on the voyage', (things) =>
    things.some(({ label }) => label.includes('Ana') && label.includes('On a Voyage')));
  await cleo.until('the voyage in the list', (things) => things.some(({ label }) => /Spectate Ana vs /.test(label)));
  await cleo.page.mouse.move(960, 540);
  await cleo.page.mouse.wheel(0, 3000);
  await pause(800);
  await cleo.shot('lobby');
  await cleo.tap('Spectate');
  await cleo.until('the fight of Ana', isInMatch);
  await ana.sees('1 person is watching this match');
  await ana.shot('watched');
  // What Ana does is there at once, and nothing that Cleo could do.
  for (let tries = 0; roundOf(await cleo.things()) < 2; tries++) {
    assert(tries < 120, 'Cleo does not see the voyage go on');
    if (!(await ana.move())) await pause(200);
  }
  assert(!(await cleo.things()).some(({ id }) => id === 'corsair_end_turn'), 'Cleo could end the turn of Ana');
  await pause(2000); // The words of the new turn go.
  await cleo.shot('watches_voyage');
  await ana.shot('voyage');

  // A connection that is gone comes back by itself.
  ana.line.cut();
  await pause(2000);
  ana.line.back();
  await cleo.seesNot('Reconnecting', 30);
  await ana.tap('corsair_table_menu');
  await ana.sees('1 person is watching this match', 30);
  await ana.shot('menu');
  await ana.page.keyboard.press('Escape');
  await ana.tap('corsair_back');
  await cleo.sees('Ana has left the table');
  await cleo.shot('watches_left');
}

/**
 * `ana`, who has left a fight of her voyage, signs in on `other`, a device on
 * which she has begun another voyage before. She goes on there, and then here.
 */
async function changeDevice(ana, other) {
  await other.open('/voyage');
  await other.tap('corsair_voyage_start_1');
  await other.until('the map', (things) => things.some(({ id }) => id === 'corsair_voyage_place_0_0'));
  await other.post('auth/sign-in', { email: 'Ana@example.com', password: 'seven calm harbors' });
  await other.open('/voyage');
  await other.sees('Another voyage of yours waits');
  await other.shot('device_waiting');
  await other.tap('corsair_waiting_voyage_0_switch');
  await other.sees('Continue Fight');
  await other.shot('device_switched');
  await other.tap('corsair_voyage_fight');
  await other.until('the fight', isInMatch);
  const turn = roundOf(await other.things());
  assert(turn >= 2, `the fight begins again in turn ${turn}`);
  await other.shot('device_fight');
  await concede(other);
  await other.tap('Return to Voyage');
  await other.sees('You have lost to them 1 time');
  await other.open('/lobby');
  await other.tap('corsair_settings_button');
  await other.sees('Saved in your account');
  await other.shot('device_settings');

  await ana.open('/voyage');
  await ana.sees('You have lost to them 1 time');
  await ana.sees('Another voyage of yours waits');
  await ana.shot('device_back');
}

/**
 * A tournament of three, so that each has a bye, and then the final of the best
 * two. Whoever comes later in `players` gives up each match, so the first wins.
 */
async function playTournament(players) {
  const [host, ...guests] = players;
  await host.open('/tournaments');
  await host.tap('corsair_tournaments_create');
  await host.type('corsair_tournament_name', 'Friday Cup');
  await host.tap('corsair_tournament_bracket_2');
  await host.shot('tournament_create');
  await host.tap('corsair_tournament_create_confirm');
  await host.tap('corsair_lobby_deck_starter-red');
  await host.sees('You are signed up');
  for (const guest of guests) {
    await guest.open('/lobby');
    await guest.tap('corsair_lobby_tournaments_button');
    await guest.tap('corsair_tournament_open');
    await guest.tap('corsair_tournament_join');
    await guest.tap('corsair_lobby_deck_starter-blue');
    await guest.sees('You are signed up');
  }
  await host.sees('3 players');
  await host.shot('tournament_sign_up');
  await guests[0].tap('corsair_nav_decks');
  await host.tap('corsair_tournament_start');

  const has = (things, id) => things.some((thing) => thing.id === id);
  const shots = new Set();
  const shoot = async (name) => {
    if (shots.has(name)) return;
    shots.add(name);
    for (const player of players) await player.shot(name);
  };
  const isOver = (things) => things.some(({ label }) => label.includes('won the tournament'));
  const back = new Set(); // Who started the app again and is not at a table since.
  let asked = 0; // How often in a row one of them was asked to go back.
  for (let tries = 0; !isOver(await host.things()); tries++) {
    if (tries === 150) {
      const seen = await Promise.all(players.map(async (player) =>
        `${player.name} sees ${(await player.things()).map(({ id }) => id).filter(Boolean).join(', ')}`));
      throw new Error(`the tournament does not end\n${seen.join('\n')}`);
    }
    const playing = [];
    for (const player of players) {
      const things = await player.things();
      if (isInMatch(things) && !has(things, 'corsair_match_end_exit')) playing.push(player);
      if (has(things, 'corsair_match_end_exit')) {
        assert(!has(things, 'corsair_match_end_rematch'), 'a tournament has a rematch');
        await player.tap('Return to Tournament');
        await player.sees('Friday Cup');
      } else if (has(things, 'corsair_tournament_ready')) {
        await shoot('tournament_ready');
        // It can go in the meantime, and whoever it waits for only gets ready if
        // this goes on. If the tournament needs it after all, it is there again.
        await player.tap('corsair_tournament_ready', 2).catch(async (error) => {
          if (has(await player.things(), 'corsair_tournament_ready')) throw error;
          console.log(error.message);
        });
      } else if (!isInMatch(things) && has(things, 'corsair_tournament_notice_ready')) {
        await player.shot('tournament_notice');
        await player.tap('corsair_tournament_notice_ready');
        // The game opens for whoever starts the app again, too. If it began before
        // that, they are asked first.
        await player.open('/tournaments');
        back.add(player);
      }
      // For all others, it has to open by itself.
      if (isInMatch(things)) back.delete(player);
      if (back.has(player)) {
        // Not at once: a match that opens by itself also shows the button for a moment.
        asked = has(things, 'corsair_lobby_rejoin_match_button') ? asked + 1 : 0;
        if (asked > 3) await player.tap('corsair_lobby_rejoin_match_button');
      }
    }
    if (playing.length === 2) {
      await playUntil(playing, 2);
      await shoot('tournament_match');
      await concede(playing[1]);
      for (const player of playing) await player.until('the end', (things) => has(things, 'corsair_match_end_exit'));
    }
    if ((await host.things()).some(({ label }) => label.includes('Final'))) await shoot('tournament_final');
    await pause(300);
  }
  await host.sees('You won the tournament!');
  for (const player of guests) {
    await player.open('/tournaments');
    await player.tap('corsair_tournament_open');
    await player.sees(`${host.name} won the tournament`);
  }
  await shoot('tournament_end');
}

async function concede(player) {
  await player.tap('corsair_table_menu');
  await player.tap('corsair_concede');
  await player.tap('corsair_concede_confirm');
}

if (!process.argv.includes('--no-build') || !existsSync(webDir)) {
  execFileSync('flutter', ['build', 'web', '--debug', '--no-web-resources-cdn', '--no-wasm-dry-run'], {
    cwd: join(root, 'apps/corsair'),
    stdio: ['ignore', 'ignore', 'inherit'],
  });
}
rmSync(outDir, { recursive: true, force: true });
mkdirSync(outDir, { recursive: true });

const players = [];
let browser;

/** All before the tournament. Returns the three. */
async function meet(enterAna, enterBen, enterCleo, port) {
  const ana = await enterAna();
  const ben = await enterBen();

  // Each has a look of their own, and another one for the bot.
  for (const [player, mat, sleeve] of [[ana, 'waves', 'stars'], [ben, 'rays', 'scales']]) {
    await player.tap('corsair_settings_button');
    await player.tap('corsair_settings_looks');
    await player.tap(`corsair_look_mat_${mat}`);
    await player.tap(`corsair_look_mat_color_${mat === 'waves' ? 'teal' : 'crimson'}`);
    await player.tap(`corsair_look_sleeve_${sleeve}`);
    if (player === ben) {
      // A picture of his own, which only the server can bring to Ana.
      const chooser = ben.page.waitForEvent('filechooser');
      await ben.tap('corsair_look_sleeve_add');
      await (await chooser).setFiles({ name: 'mine.png', mimeType: 'image/png', buffer: await ben.page.screenshot() });
      await ben.tap('corsair_crop_done');
    }
    await player.tap('corsair_look_theirs');
    await player.tap('corsair_look_mat_planks');
    await player.open('/lobby');
  }

  // Each finds the other among those who are online, and where they are.
  const isDoing = (name, what) => (things) => things.some(({ label }) => label.includes(name) && label.includes(what));
  await ana.until('Ben in the lobby', isDoing('Ben', 'In the lobby'));
  await ben.until('Ana in the lobby', isDoing('Ana', 'In the lobby'));
  await ben.tap('corsair_nav_decks');
  await ana.until('Ben at his decks', isDoing('Ben', 'Working on a deck'));
  await ben.tap('corsair_nav_lobby');

  // A new account has made no deck yet.
  await ana.tap('Create Room');
  await ana.type('corsair_lobby_room_title_field', 'Friday');
  await ana.tap('Private');
  await ana.tap('corsair_lobby_create_confirm_button');
  await ana.sees('Your friend joins with this code:');
  await ana.shot('code');
  // Read letter by letter.
  const code = (await ana.until('the code', (things) =>
    things.map(({ label }) => label.match(/with this code:\s+((?:[A-Z0-9] ){5}[A-Z0-9])/)?.[1]).find(Boolean))).replaceAll(' ', '');
  await ana.open('/lobby');
  await ana.sees('Your friend joins with this code:');
  await ana.tap('corsair_nav_decks');

  await ben.type('Join by 6-char code', code);
  await ben.tap('Join');
  for (const player of players) await player.until('the match', isInMatch);
  await playUntil(players, 3);
  const seesLooks = async () => {
    for (const player of players) {
      await player.until('the looks of both', () =>
        ['rays', 'waves'].every((mat) => Object.values(player.looks).some((look) => look.mat?.pattern === mat)) &&
        Object.values(player.looks).some((look) => look.sleevePicture));
    }
  };
  await seesLooks();
  await pause(1000); // The picture itself comes after its name.
  assert(ana.pictures > 0, 'Ana did not get the picture of Ben');
  for (const player of players) await player.shot('match');

  // The one who asks gets the advice, and both see that there was some.
  await ben.tap('corsair_table_menu');
  await ben.tap('corsair_coach');
  const hasAdvice = (things) => things.some(({ label }) => /\d+% to win/.test(label));
  for (let tries = 0; !hasAdvice(await ben.things()); tries++) {
    assert(tries < 40, 'the coach had no advice for Ben');
    await ana.move();
    await pause(300);
  }
  await ana.sees('Ben plays with the coach');
  assert(!hasAdvice(await ana.things()), 'Ana got the advice too');
  for (const player of players) await player.shot('coach');

  // Nobody tells the browser that this connection is gone.
  ana.line.hush();
  await ana.sees('Reconnecting', 30);
  await pause(3000); // Meanwhile it tries, which must not be in the way later.
  ana.line.back();
  await ana.seesNot('Reconnecting', 25);
  await playUntil(players, 5);

  ben.line.cut();
  await ana.sees('Opponent offline');
  await ben.sees('Reconnecting');
  await ben.shot('away');
  await pause(5000);
  ben.line.back();
  await ben.seesNot('Reconnecting');
  await ana.seesNot('Opponent offline');
  await seesLooks();
  await ben.shot('back');
  await playUntil(players, 7);

  // Whoever leaves the table finds the way back, in the lobby and elsewhere.
  await ben.tap('corsair_back');
  await ana.sees('Opponent offline');
  await ben.sees('Active Match in Progress');
  await ben.shot('left');
  await ben.tap('corsair_nav_decks');
  await ben.sees('Active Match in Progress');
  await ben.shot('left_decks');
  await ben.tap('corsair_lobby_rejoin_match_button');
  await ben.until('the match again', isInMatch);
  await ana.seesNot('Opponent offline');
  // So does one who starts the app again, and the host is there at once.
  await ben.open('/meta');
  await ben.sees('Active Match in Progress');
  await ben.tap('corsair_lobby_rejoin_match_button');
  await ben.until('the match again', isInMatch);
  await ana.tap('corsair_back');
  await ana.sees('Active Match in Progress');
  await ana.shot('left');
  await ana.open('/meta');
  await ana.until('the match again', isInMatch);
  await seesLooks();
  await playUntil(players, 9);

  await concede(ben);
  for (const player of players) {
    await player.until('the end', (things) => things.some(({ id }) => id === 'corsair_match_end_rematch'));
    await player.shot('end');
  }
  for (const player of players) await player.tap('corsair_match_end_rematch');
  for (const player of players) await player.seesNot('Rematch');
  await playUntil(players, 1);
  await seesLooks();

  const cleo = await enterCleo();
  await cleo.until('who plays whom', (things) =>
    isDoing('Ana', 'Playing Ben')(things) && isDoing('Ben', 'Playing Ana')(things));
  await cleo.shot('online_players');
  await cleo.tap('Spectate');
  await cleo.until('the match of both', isInMatch);
  for (const { name } of players.slice(0, 2)) await cleo.sees(name);
  await cleo.shot('watches_online');

  // Whoever has left can end the match for good, and is asked first.
  await ana.tap('corsair_back');
  await ana.tap('corsair_lobby_close_match_button');
  await ana.sees('Close this match?');
  await ana.shot('close');
  await ana.tap('corsair_close_match_confirm');
  await ana.seesNot('Active Match in Progress');
  await ana.shot('closed');
  await ben.until('the end', (things) => things.some(({ id }) => id === 'corsair_match_end_exit'));
  await ben.tap('corsair_match_end_exit');
  await ben.sees('Lobby');
  await ben.seesNot('Active Match in Progress');
  await cleo.sees('Ben won');
  await cleo.shot('watches_online_end');
  await cleo.open('/lobby');

  // Nobody is in a match any more, so both can go to the arena.
  for (const player of [ana, ben]) {
    await player.tap('corsair_nav_lobby');
    await player.tap('corsair_mode_arena_button');
    await player.tap('corsair_arena_people');
    await player.tap('corsair_arena_start');
    await player.until('three Leaders', (things) => things.some(({ id }) => id === 'corsair_arena_leader_2'));
    await player.shot('arena_leaders');
    await player.draft();
    await player.open('/arena/online');
    await player.sees('Your deck is ready');
  }
  await ana.tap('corsair_arena_find');
  await ana.sees('We look for somebody who has won 0 matches, like you');
  await ana.shot('arena_waiting');
  await ana.tap('corsair_nav_decks'); // The match finds her there, too.
  await ben.tap('corsair_arena_find');
  for (const player of [ana, ben]) await player.until('the arena match', isInMatch);
  await playUntil([ana, ben], 1);
  for (const player of [ana, ben]) await player.shot('arena_match');
  // Whoever closes the match loses it, and both runs go on.
  await ben.tap('corsair_back');
  await ben.sees('Your match goes on');
  await ben.shot('arena_left');
  await ben.tap('corsair_lobby_close_match_button');
  await ben.tap('corsair_close_match_confirm');
  await ana.until('the end', (things) => things.some(({ label }) => label === 'Return to Arena'));
  assert(!(await ana.things()).some(({ id }) => id === 'corsair_match_end_rematch'), 'the arena has a rematch');
  await ana.tap('Return to Arena');
  await ana.sees('You won! Improve your deck');
  await ben.sees('You lost. Improve your deck');
  for (const player of [ana, ben]) await player.shot('arena_after');

  await watchVoyage(cleo, ana);
  const other = new Player('AnaToo', await (await browser.newContext({ viewport: { width: 1920, height: 1080 } })).newPage(), await startLine(port));
  await changeDevice(ana, other);
  players.push(other);
  return [ana, ben, cleo];
}

try {
  const port = await startCorsair(await startPostgres());
  browser = await chromium.launch({ channel: process.env.PREVIEW_CHANNEL ?? 'chromium' });
  const enter = async (name, options) => {
    const page = await (await browser.newContext(options)).newPage();
    const player = new Player(name, page, await startLine(port));
    players.push(player);
    await player.open('/');
    await player.post('players/register', { email: `${name}@example.com`, handle: name, password: 'seven calm harbors' });
    await player.open('/lobby');
    return player;
  };
  const enterAna = () => enter('Ana', { viewport: { width: 1280, height: 800 } });
  const enterBen = () => enter('Ben', { viewport: { width: 390, height: 844 }, colorScheme: 'dark' });
  const enterCleo = () => enter('Cleo', { viewport: { width: 1920, height: 1080 } });
  if (part === 'tournament') {
    await playTournament([await enterAna(), await enterBen(), await enterCleo()]);
  } else {
    const friends = await meet(enterAna, enterBen, enterCleo, port);
    if (part === 'all') await playTournament(friends);
  }

  const problems = players.flatMap(({ name, problems }) => problems.map((text) => `${name}: ${text}`));
  assert.equal(problems.length, 0, problems.join('\n'));
  const did = [
    part !== 'tournament' && 'two new players met with a code, played, lost their connections and came back, played again, and met in the arena while a third watched',
    part !== 'meet' && 'three played a tournament',
  ];
  console.log(`ONLINE_E2E_OK: ${did.filter(Boolean).join(', and ')}`);
} catch (error) {
  for (const player of players) await player.shot('failed').catch(() => {});
  console.error(`ONLINE_E2E_FAILED: ${[error.message, ...players.flatMap(({ problems }) => problems)].join('\n')}`);
  process.exitCode = 1;
} finally {
  await browser?.close();
  for (const step of cleanUp.reverse()) step();
  process.exit(); // The servers here would keep Node alive.
}
