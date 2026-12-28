#!/usr/bin/env node
// Writes notes on a new Grimoire installation, and looks later whether they are
// all still there. For test_deploy_grimoire.sh. It uses the real page in a real
// browser, so everything goes through Caddy, its rules for pages, and the cookies.
//
//   node scripts/write_grimoire_notes.mjs write <address> <setup token>    Prints what `check` needs.
//   node scripts/write_grimoire_notes.mjs check <address> <what `write` printed>
//
// Saves screenshots in build/preview/grimoire_notes.
import assert from 'node:assert/strict';
import { mkdirSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const { chromium } = createRequire(import.meta.url)('playwright');
const [mode, address, printed] = process.argv.slice(2);
assert(['write', 'check'].includes(mode) && address && printed, 'see the top of this file');

const pictures = resolve(fileURLToPath(import.meta.url), '../../build/preview/grimoire_notes');
mkdirSync(pictures, { recursive: true });
const email = 'ana@example.com';
const password = 'seven calm harbors';
const passphrase = 'quiet lanterns over moss';
const emoji = 'Tomatoes 🍅 and 🌻, 👩‍🌾 ✓ 日本 Привет';
const problems = [];

const browser = await chromium.launch({
  channel: process.env.PREVIEW_CHANNEL,
  args: ['--ignore-certificate-errors'], // Caddy's own, for localhost.
});

/** Opens the app as on a new device, with helpers that find things as a screen reader does. */
async function open(who, path = '', viewport = { width: 1280, height: 800 }) {
  const context = await browser.newContext({ viewport, deviceScaleFactor: 2, locale: 'en-GB', ignoreHTTPSErrors: true });
  const page = await context.newPage();
  const sent = [];
  const fonts = [];
  page.on('request', (request) => sent.push(request.postData() ?? ''));
  page.on('response', (response) => {
    const [, folder, font] = new URL(response.url()).pathname.split('/');
    if (folder === 'fonts') fonts.push(`${response.status()} ${font}`);
  });
  page.on('pageerror', (e) => problems.push(`${who}: ${e.message}`));
  page.on('console', (m) => {
    // Without a connection the browser says so, which is what that part tests.
    if ((m.type() === 'error' || m.text().includes('Noto fonts')) && !m.text().includes('ERR_INTERNET_DISCONNECTED')) problems.push(`${who}: ${m.text().slice(0, 600)}`);
  });
  const start = async () => {
    const enable = page.locator('flt-semantics-placeholder');
    await enable.waitFor({ state: 'attached', timeout: 60_000 });
    await enable.evaluate((node) => node.click());
  };
  await page.goto(`${address}/${path}`);
  await start();
  const find = (id) => page.locator(`[flt-semantics-identifier="${id}"]`).first();
  const see = (text) =>
    page
      .waitForFunction(
        (text) => {
          const host = document.querySelector('flt-semantics-host');
          const labels = [...host.querySelectorAll('[aria-label]')].map((n) => n.getAttribute('aria-label'));
          const values = [...document.querySelectorAll('input, textarea')].map((n) => n.value);
          return [host.textContent, ...labels, ...values].join('\n').includes(text);
        },
        text,
        { timeout: 20_000 },
      )
      .catch(() => {
        throw new Error(`${who} does not see "${text}"`);
      });
  const gone = async (text) => {
    for (let i = 0; i < 100; i++) {
      if (!(await page.locator('flt-semantics-host').textContent()).includes(text)) return;
      await page.waitForTimeout(200);
    }
    throw new Error(`${who} still sees "${text}"`);
  };
  /** Flutter tells the browser only the text of the field that has the focus. */
  const seeIn = async (id, text) => {
    await tap(id);
    await see(text);
  };
  const tap = async (id) => {
    await find(id).click({ timeout: 20_000 });
    await page.waitForTimeout(300);
  };
  const type = async (id, text) => {
    await tap(id);
    await page.keyboard.press('ControlOrMeta+A');
    await page.keyboard.insertText(text);
    await page.waitForTimeout(100);
  };
  return {
    page, context, sent, fonts, find, see, gone, seeIn, tap, type,
    reload: async () => {
      await page.reload();
      await start();
    },
    shoot: (name) => page.screenshot({ path: join(pictures, `${name}.png`) }),
    signIn: async () => {
      await type('auth_email_field', email);
      await type('auth_password_field', password);
      await tap('auth_submit_button');
    },
    unlock: async () => {
      await type('grimoire_vault_passphrase_field', passphrase);
      await tap('grimoire_vault_submit_button');
    },
  };
}

/** All that the app keeps in the browser, as text. */
async function readDevice() {
  const texts = Object.entries(localStorage).flat();
  for (const { name } of await indexedDB.databases()) {
    const ask = (request) => new Promise((done, fail) => ((request.onsuccess = () => done(request.result)), (request.onerror = fail)));
    const database = await ask(indexedDB.open(name));
    for (const store of database.objectStoreNames) {
      texts.push(...(await ask(database.transaction(store).objectStore(store).getAll())));
    }
    database.close();
  }
  return texts.join('\n');
}

async function write() {
  const desk = await open('desk', `#/setup/${printed}`);
  await desk.type('auth_email_field', email);
  await desk.type('auth_newPassword_field', password);
  await desk.tap('auth_submit_button');
  await desk.see('Choose a passphrase');
  await desk.shoot('1-passphrase');
  await desk.type('grimoire_vault_newPassphrase_field', passphrase);
  await desk.tap('grimoire_vault_submit_button');
  await desk.see('Write down your recovery key');
  await desk.shoot('2-recovery-key');
  const shown = await desk.find('grimoire_vault_recovery_key').evaluate((node) => node.textContent || node.ariaLabel);
  const recoveryKey = shown.replace(/\s/g, '');
  assert.match(recoveryKey, /^([0-9A-Z]{4}-){7}[0-9A-Z]{4}$/, `not a recovery key: ${shown}`);
  await desk.tap('grimoire_vault_written_down');
  await desk.tap('grimoire_vault_confirm_button');
  await desk.see('There are no notes yet');
  await desk.shoot('3-empty');

  await desk.tap('grimoire_new_note_button');
  await desk.type('grimoire_new_note_title', 'Secret garden');
  await desk.tap('grimoire_new_note_submit');
  await desk.type('grimoire_text_b1', 'Plant čebulice in autumn');
  await desk.tap('grimoire_add_checklist_block');
  await desk.type('grimoire_text_todo-2', 'Buy soil');
  await desk.tap('grimoire_add_text_block');
  const font = desk.page.waitForResponse((r) => r.url().includes('/fonts/notocoloremoji/'), { timeout: 20_000 });
  await desk.type('grimoire_text_note-3', emoji);
  await font;
  await desk.see('Saved');
  // Their fonts come from this server, and only those that the text needs.
  await desk.page.waitForTimeout(1000); // For the picture: the first font is here, the others follow.
  await desk.shoot('4-note');
  assert(desk.fonts.includes('200 notocoloremoji'), `no font for emoji: ${desk.fonts}`);
  assert(desk.fonts.every((font) => font.startsWith('200 ')) && desk.fonts.length < 10, `fonts: ${desk.fonts}`);

  // Another device sees it, and what it changes is there on this one.
  const phone = await open('phone', '', { width: 390, height: 844 });
  await phone.signIn();
  await phone.see('Unlock your notes');
  await phone.type('grimoire_vault_passphrase_field', 'not the passphrase');
  await phone.tap('grimoire_vault_submit_button');
  await phone.see('This passphrase does not open your notes');
  await phone.shoot('5-unlock');
  await phone.unlock();
  await phone.see('Secret garden');
  await phone.shoot('6-list');
  await phone.page.getByText('Secret garden').first().click();
  await phone.type('grimoire_text_todo-2', 'Buy soil and gloves');
  await phone.see('Saved');
  await phone.shoot('7-phone-note');

  // Written without a connection, and the page is closed before it comes back.
  // Not waitForFunction, which takes the promise of an async check for a yes.
  const isKept = () => phone.page.evaluate(async () => Boolean(await (await caches.open('realm-app')).match('current')));
  for (const end = Date.now() + 60_000; !(await isKept()); await phone.page.waitForTimeout(100)) {
    if (Date.now() > end) throw new Error('the app is not kept on the device');
  }
  await phone.context.setOffline(true);
  await phone.type('grimoire_text_todo-2', 'Buy soil, gloves and seeds');
  await phone.see('No connection');
  await phone.shoot('8-offline');

  // The page opens again without a connection, with what was not sent yet.
  await phone.reload();
  await phone.see('No connection. Enter the passphrase');
  await phone.shoot('8-offline-locked');
  await phone.unlock();
  await phone.see('No connection. You see the notes');
  await phone.see('Secret garden');
  await phone.shoot('8-offline-list');

  // The search needs no connection either. It finds a word without its accent.
  await phone.type('grimoire_search_field', 'CEBULICE');
  await phone.see('1 note found');
  await phone.see('Plant čebulice in autumn');
  await phone.shoot('8-offline-search');
  await phone.type('grimoire_search_field', 'narwhal');
  await phone.see('No notes match');
  await phone.tap('grimoire_search_clear');
  await phone.page.getByText('Secret garden').first().click();
  await phone.seeIn('grimoire_text_todo-2', 'Buy soil, gloves and seeds');
  await phone.seeIn('grimoire_text_note-3', emoji);
  await phone.type('grimoire_text_b1', 'Plant čebulice in autumn, not in spring');
  await phone.see('No connection. Kept on this device');
  await phone.page.waitForTimeout(1000); // For the picture: the fonts are here too.
  await phone.shoot('8-offline-note');

  // What this device keeps says nothing to whoever finds it.
  const kept = await phone.page.evaluate(readDevice);
  assert(kept.includes('"ciphertextBase64"'), 'the device has kept no notes');
  for (const secret of ['Secret garden', 'čebulice', 'CEBULICE', 'narwhal', 'soil', 'Tomatoes', passphrase, email]) {
    assert(!kept.includes(secret), `the device keeps "${secret}"`);
  }

  // Everything is sent by itself, without another look at the page.
  await phone.context.setOffline(false);
  await phone.see('Saved');
  await phone.gone('No connection');

  await desk.reload();
  await desk.see('Unlock your notes');
  await desk.unlock();
  await desk.seeIn('grimoire_text_todo-2', 'Buy soil, gloves and seeds');
  await desk.seeIn('grimoire_text_b1', 'Plant čebulice in autumn, not in spring');
  await desk.type('grimoire_search_field', 'narwhal');
  await desk.see('No notes match');

  // What the note was before comes back from the server, and a deleted note from the trash.
  await desk.tap('grimoire_search_clear');
  await desk.page.getByText('Secret garden').first().click();
  await desk.tap('grimoire_versions_button');
  await desk.tap('grimoire_version_row'); // The first of the list.
  await desk.see('Restore this version');
  await desk.shoot('9-version');
  await desk.tap('grimoire_restore_version');
  await desk.see('This version is back');
  await desk.gone('Restore this version');
  await desk.tap('grimoire_versions_button');
  await desk.tap('grimoire_version_row'); // Now that is what was there a moment ago.
  await desk.see('Buy soil, gloves and seeds');
  await desk.tap('grimoire_restore_version');
  await desk.seeIn('grimoire_text_todo-2', 'Buy soil, gloves and seeds');
  await desk.see('Saved');
  await desk.tap('grimoire_delete_note_button');
  await desk.tap('grimoire_trash_button');
  await desk.tap('grimoire_trashed_row');
  await desk.see('Buy soil, gloves and seeds');
  await desk.shoot('9-trash');
  await desk.tap('grimoire_restore_note');
  await desk.see('The trash is empty');
  await desk.page.getByText('Secret garden').first().click();
  await desk.see('Saved');

  // The export is made here, and never sent. Its files are not compressed.
  await desk.tap('grimoire_export_button');
  await desk.see('The file is not encrypted');
  await desk.shoot('9-export');
  const download = desk.page.waitForEvent('download', { timeout: 20_000 });
  await desk.tap('grimoire_export_confirm');
  const file = await download;
  assert(/^grimoire-notes-\d{4}-\d\d-\d\d\.zip$/.test(file.suggestedFilename()), `saved as ${file.suggestedFilename()}`);
  const zip = await readFile(await file.path());
  assert(zip.subarray(0, 2).toString() === 'PK', 'the export is no ZIP file');
  for (const text of ['Secret garden.md', '- [ ] Buy soil, gloves and seeds', 'Plant čebulice in autumn', emoji, 'grimoire-notes.json']) {
    assert(zip.includes(text), `the export lacks "${text}"`);
  }

  // The server never gets anything that it could read.
  for (const text of [...desk.sent, ...phone.sent]) {
    for (const secret of ['Secret garden', 'čebulice', 'CEBULICE', 'narwhal', 'soil', passphrase, recoveryKey]) {
      assert(!text.includes(secret), `the page sent "${secret}"`);
    }
  }
  await desk.tap('grimoire_account_menu');
  await desk.shoot('9-menu');
  await desk.tap('grimoire_sign_out');
  await desk.see('Password');
  const left = await desk.page.evaluate(readDevice);
  assert(!left.includes('ciphertextBase64') && !left.includes('accountId'), `kept after the sign-out: ${left}`);
  return recoveryKey;
}

async function check() {
  const tablet = await open('tablet', '', { width: 820, height: 1180 });
  await tablet.signIn();
  await tablet.see('Unlock your notes');
  await tablet.tap('grimoire_vault_recover_button');
  await tablet.type('grimoire_vault_recoveryKey_field', printed);
  await tablet.type('grimoire_vault_newPassphrase_field', `${passphrase} again`);
  await tablet.shoot('10-recover');
  await tablet.tap('grimoire_vault_submit_button');
  await tablet.see('Secret garden');
  await tablet.page.getByText('Secret garden').first().click();
  await tablet.seeIn('grimoire_text_todo-2', 'Buy soil, gloves and seeds');
  await tablet.seeIn('grimoire_text_b1', 'Plant čebulice in autumn, not in spring');
  return 'NOTES_OK: everything is still there';
}

try {
  const result = await (mode === 'write' ? write() : check());
  assert.deepEqual(problems, []);
  console.log(result);
} catch (error) {
  for (const context of browser.contexts()) {
    for (const page of context.pages()) await page.screenshot({ path: join(pictures, `failed-${page.viewportSize().width}.png`) }).catch(() => {});
  }
  console.error(`NOTES_FAILED: ${error.message}\n${problems.join('\n')}`);
  process.exitCode = 1;
} finally {
  await browser.close();
}
