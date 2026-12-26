// Shows a notification for each message of the server (PushService), also while
// the app is closed. The browser runs this file on its own, without the app.

const texts = {
  en: {
    order: 'New order',
    takeaway: 'New takeaway order',
    reservation: 'A guest asks for a table',
    waiter: 'A guest calls',
    bill: 'A guest asks for the bill',
    checklist: 'A checklist is late',
    other: 'Something new',
    table: 'Table',
  },
  sl: {
    order: 'Novo naročilo',
    takeaway: 'Novo naročilo za s seboj',
    reservation: 'Gost želi rezervirati mizo',
    waiter: 'Gost kliče',
    bill: 'Gost prosi za račun',
    checklist: 'Opravila zamujajo',
    other: 'Nekaj novega',
    table: 'Miza',
  },
};

// A new version of this file is used at once.
self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('push', (event) => {
  let message = {};
  try {
    message = event.data?.json() ?? {};
  } catch {
    // Safari takes the permission away if a message shows nothing.
  }
  const lang = navigator.language.startsWith('sl') ? 'sl' : 'en';
  const { [message.notice]: title = texts[lang].other, table } = texts[lang];
  const place = [message.table && `${table} ${message.table}`, message.zone, message.checklists];
  event.waitUntil(
    self.registration.showNotification(title, { body: place.filter(Boolean).join(', '), lang }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil(
    (async () => {
      const open = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      const app = open.find((page) => page.url.startsWith(self.registration.scope));
      await (app ? app.focus() : self.clients.openWindow(self.registration.scope));
    })(),
  );
});
