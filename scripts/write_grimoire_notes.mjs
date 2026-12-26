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
    page, context, sent, fonts, find, see, seeIn, tap, type,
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
  await phone.context.setOffline(true);
  await phone.type('grimoire_text_todo-2', 'Buy soil, gloves and seeds');
  await phone.see('No connection');
  await phone.shoot('8-offline');
  await phone.context.setOffline(false);
  await phone.reload();
  await phone.see('Unlock your notes');
  await phone.unlock();
  await phone.see('Secret garden');

  await desk.reload();
  await desk.see('Unlock your notes');
  await desk.unlock();
  await desk.seeIn('grimoire_text_todo-2', 'Buy soil, gloves and seeds');

  // The server never gets anything that it could read.
  for (const text of [...desk.sent, ...phone.sent]) {
    for (const secret of ['Secret garden', 'čebulice', 'soil', passphrase, recoveryKey]) {
      assert(!text.includes(secret), `the page sent "${secret}"`);
    }
  }
  await desk.tap('grimoire_account_menu');
  await desk.shoot('9-menu');
  await desk.tap('grimoire_sign_out');
  await desk.see('Password');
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
  await tablet.seeIn('grimoire_text_b1', 'Plant čebulice in autumn');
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
