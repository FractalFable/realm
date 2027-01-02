#!/usr/bin/env node
// Plays on a new Corsair installation, and looks later whether it is all still
// there. For test_deploy_corsair.sh. The requests come from the real page in a
// real browser, so they go through Caddy, its rules for pages, and the cookies.
//
//   node scripts/play_corsair_match.mjs play <address>    Prints what `check` needs.
//   node scripts/play_corsair_match.mjs check <address> <what `play` printed>
//   node scripts/play_corsair_match.mjs offline <address>  A solo match without the server.
//   node scripts/play_corsair_match.mjs version <address>  After `offline`: prints the version in the settings.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const { chromium } = createRequire(import.meta.url)('playwright');
const [mode, address, printed] = process.argv.slice(2);
assert(['play', 'check', 'offline', 'version'].includes(mode) && address, 'see the top of this file');

const password = 'seven calm harbors';
const players = [
  // The leader's number, and the 50 cards after it, as in starter_pack.dart.
  { email: 'red@example.com', handle: 'RedCaptain', leader: 1 },
  { email: 'blue@example.com', handle: 'BlueCaptain', leader: 29 },
];
const soloEmail = 'solo@example.com'; // `offline` makes this account, and `version` needs it.
const card = (number) => `EX01-${String(number).padStart(3, '0')}`;

const browser = await chromium.launch({
  channel: process.env.PREVIEW_CHANNEL ?? 'chromium',
  args: ['--ignore-certificate-errors'], // Caddy's own, for localhost.
});

/** A browser of its own for a player, with the app open. */
async function open() {
  const page = await (await browser.newContext()).newPage();
  await page.goto(address);
  await page.waitForSelector('flutter-view', { state: 'attached', timeout: 60_000 });
  const call = async (method, path, body) => {
    const [status, answer] = await page.evaluate(
      async ([method, path, body]) => {
        const response = await fetch(`/api/v1/${path}`, {
          method,
          headers: body && { 'Content-Type': 'application/json' },
          body: body && JSON.stringify(body),
        });
        return [response.status, await response.text()];
      },
      [method, path, body],
    );
    assert(status < 300, `${method} ${path}: ${status} ${answer}`);
    return answer ? JSON.parse(answer) : null;
  };
  return { page, get: (path) => call('GET', path), post: (path, body) => call('POST', path, body) };
}

/** Opens a match, makes a move if there is an `action`, and returns the state after it. */
const move = ({ page }, matchId, action) =>
  page.evaluate(
    ([matchId, action]) =>
      new Promise((done, failed) => {
        const socket = new WebSocket(`wss://${location.host}/api/v1/matches/${matchId}/ws`);
        setTimeout(() => failed(new Error('the match did not answer')), 20_000);
        socket.onclose = () => failed(new Error('the match closed the connection'));
        let wanted = action ? null : 0;
        socket.onmessage = ({ data }) => {
          const message = JSON.parse(data);
          if (message.type === 'rejected') failed(new Error(data));
          if (message.type !== 'snapshot') return;
          const { sequence } = message.state;
          if (wanted === null) {
            wanted = sequence + 1;
            socket.send(JSON.stringify({ type: 'submitAction', expectedSequence: sequence, action }));
          } else if (sequence >= wanted) {
            done(message.state);
            socket.close();
          }
        };
      }),
    [matchId, action],
  );

/** What a player can see of their own, to compare it before and after. */
const seen = async (player) => ({
  profile: await player.get('players/me'),
  decks: await player.get('decks'),
  replays: await player.get('replays'),
});

async function play() {
  const [red, blue] = await Promise.all(
    players.map(async ({ email, handle, leader }) => {
      const player = await open();
      await player.post('players/register', { email, handle, password });
      const mainDeck = Array.from({ length: 13 }, (_, i) => ({ cardId: card(leader + 1 + i), count: i < 12 ? 4 : 2 }));
      const deck = await player.post('decks', { name: `${handle}'s čolni ⚓`, leaderId: card(leader), mainDeck });
      return { ...player, deckId: deck.id };
    }),
  );
  const start = async () => {
    for (const player of [red, blue]) {
      const status = await player.post('matchmaking/enqueue', { mode: 'ranked', deckId: player.deckId });
      if (status.matchedMatchId) return status.matchedMatchId;
    }
    throw new Error('nobody was matched');
  };
  // One match is over, so there is a replay, and one is still being played.
  const finished = await start();
  await move(red, finished, { kind: 'concede' });
  const active = await start();
  const { pendingPrompt } = await move(red, active);
  const chooser = (await red.get('matches/active')).match.seat === pendingPrompt.player ? red : blue;
  await move(chooser, active, { kind: 'chooseTurnOrder', goFirst: true });
  return {
    finished,
    active,
    state: await move(red, active),
    replay: await red.post('replays/get', { matchId: finished }),
    red: await seen(red),
    blue: await seen(blue),
  };
}

async function check(before) {
  const [red, blue] = await Promise.all(
    players.map(async ({ email }) => {
      const player = await open();
      await player.post('auth/sign-in', { email, password });
      return player;
    }),
  );
  assert.deepEqual(await seen(red), before.red);
  assert.deepEqual(await seen(blue), before.blue);
  assert.deepEqual(await red.post('replays/get', { matchId: before.finished }), before.replay);
  assert.deepEqual(await move(red, before.active), before.state);
  // They can go on with it, and then play again.
  await move(blue, before.active, { kind: 'concede' });
  assert.equal((await red.get('matches/active')).match, undefined);
  assert.equal((await red.get('players/me')).wins, before.red.profile.wins + 1);
}

/** Whether the page keeps cards of the server with [card] among them (`LongTexts`). */
async function keptCards(card) {
  const name = 'corsair-texts';
  // Opening it would make an empty one, which the app could not use.
  if (!(await indexedDB.databases()).some((one) => one.name === name)) return false;
  const answer = (request) =>
    new Promise((done, fail) => {
      request.onsuccess = () => done(request.result);
      request.onerror = () => fail(request.error);
    });
  const database = await answer(indexedDB.open(name));
  const text = await answer(database.transaction('texts').objectStore('texts').get('card_pack'));
  database.close();
  return text?.includes(card) ?? false;
}

/** Signs in for the owner's cards, loses the connection, and starts a solo match and goes on with it. */
async function offline() {
  const { page, post } = await open();
  await post('players/register', { email: soloEmail, handle: 'SoloCaptain', password });
  // A page that is loading while the worker starts does not get it.
  await page.evaluate(() => navigator.serviceWorker.ready);
  // The page shows the sign-in form to guests, and loads the cards after it.
  await page.reload();
  await page.waitForFunction(keptCards, 'OWN-002');
  await page.waitForFunction(() => navigator.serviceWorker.controller);
  await page.context().setOffline(true);
  const kept = () => page.evaluate(() => localStorage.getItem('corsair.local_match.soloBot'));
  const start = async () => {
    // By way of another page, since a new #/ alone does not load the app again.
    await page.goto('about:blank');
    await page.goto(new URL('#/play/solo', address).href);
    await page.waitForFunction(() => localStorage.getItem('corsair.local_match.soloBot'), null, { timeout: 30_000 });
    await page.locator('flt-semantics-placeholder').evaluate((button) => button.click());
    await page.locator('[flt-semantics-identifier="corsair_table_menu"]').first().waitFor({ state: 'attached', timeout: 30_000 });
    return kept();
  };
  const match = await start();
  assert.equal(await start(), match, 'the solo match did not go on');
  assert.equal(await page.evaluate(() => fetch('/api/v1/health').then(() => 'there', () => 'gone')), 'gone');
}

/** The build that a player reads under Settings > More > Patch notes. */
async function version() {
  const { page, post } = await open();
  // Not one of `players`: their match is still going on, so the app would open that.
  await post('auth/sign-in', { email: soloEmail, password });
  await page.setViewportSize({ width: 1280, height: 2400 }); // All settings at once.
  await page.reload();
  await page.locator('flt-semantics-placeholder').evaluate((button) => button.click());
  await page.locator('[flt-semantics-identifier="corsair_settings_button"]').first().click({ timeout: 30_000 });
  await page.locator('[flt-semantics-identifier="corsair_settings_patch_notes"]').first().click({ timeout: 30_000 });
  // Flutter puts the words of a text in its label or in its text.
  const words = () => {
    for (const node of document.querySelectorAll('flt-semantics')) {
      const found = /\(build (\S+(?: \(\w+\))?)\)\./.exec(node.getAttribute('aria-label') ?? node.textContent);
      if (found) return found[1];
    }
    return null;
  };
  return (await page.waitForFunction(words, null, { timeout: 10_000 })).jsonValue();
}

try {
  if (mode === 'offline') await offline();
  else if (mode === 'version') console.log(await version());
  else if (mode === 'play') console.log(JSON.stringify(await play()));
  else await check(JSON.parse(printed));
} finally {
  await browser.close();
}
