// Shows a notification for each message of the server (OrderNoticeService), also
// while the page is closed. The browser runs this file on its own, without the app.

const texts = {
  en: {
    ready: (order) => [`Order ${order} is ready`, 'You can collect it now.'],
    cancelled: (order) => [`Order ${order} was cancelled`, 'Please ask our staff.'],
    other: () => ['There is news about your order', ''],
  },
  sl: {
    ready: (order) => [`Naročilo ${order} je pripravljeno`, 'Zdaj ga lahko prevzamete.'],
    cancelled: (order) => [`Naročilo ${order} je preklicano`, 'Obrnite se na osebje.'],
    other: () => ['Novo o vašem naročilu', ''],
  },
  de: {
    ready: (order) => [`Bestellung ${order} ist fertig`, 'Sie können sie jetzt abholen.'],
    cancelled: (order) => [`Bestellung ${order} wurde storniert`, 'Bitte wenden Sie sich an unser Personal.'],
    other: () => ['Es gibt etwas Neues zu Ihrer Bestellung', ''],
  },
  it: {
    ready: (order) => [`L’ordine ${order} è pronto`, 'Ora puoi ritirarlo.'],
    cancelled: (order) => [`L’ordine ${order} è stato annullato`, 'Chiedi al nostro personale.'],
    other: () => ['Ci sono novità sul tuo ordine', ''],
  },
  hr: {
    ready: (order) => [`Narudžba ${order} je spremna`, 'Sada je možete preuzeti.'],
    cancelled: (order) => [`Narudžba ${order} je otkazana`, 'Obratite se osoblju.'],
    other: () => ['Novosti o vašoj narudžbi', ''],
  },
};

// A new version of this file is used at once.
self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('push', (event) => {
  let message = {};
  try {
    message = event.data?.json() ?? {};
  } catch {
    // Browsers take the permission away if a message shows nothing.
  }
  const lang = Object.hasOwn(texts, message.language) ? message.language : 'en';
  const { [message.status]: text = texts[lang].other } = texts[lang];
  const [title, body] = text(message.order);
  // Later news about an order takes the place of what was there.
  const again = message.order ? { tag: `order-${message.order}`, renotify: true } : {};
  event.waitUntil(self.registration.showNotification(title, { body, lang, ...again }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil(
    (async () => {
      const { scope } = self.registration;
      const open = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      // The staff app is below this one, and is not where the order is.
      const app = open.find(({ url }) => url.startsWith(scope) && !url.startsWith(`${scope}staff/`));
      await (app ? app.focus() : self.clients.openWindow(scope));
    })(),
  );
});
