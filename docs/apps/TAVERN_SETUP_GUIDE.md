# Tavern: Setup Guide for Owners

From nothing to guests ordering at their tables. Section 1 happens on the server and needs somebody who is at ease with a terminal, as do the first sign-in link and the backups. The rest happens in the staff app, in a browser.

Have these ready: a server and a domain ([what they need](../../deploy/tavern/README.md#install)), your menu with prices and **allergens**, your opening hours, and the list of your tables. Keys for payments, the till, and the AI assistant can wait, but until the till is connected, Tavern makes no fiscal receipts: make them in your till as you do now.

To try Tavern first, install it on your own computer with `DOMAIN=localhost`. The browser warns about the certificate, which is fine there, and phones cannot open it.

## 1. Install

Settle on the domain first: it is in the QR code of every table card, so changing it later means printing them all again. Then follow [Install](../../deploy/tavern/README.md#install).

In install step 6, you can leave out both imports: the next two sections add the same things in the staff app. If you do load a `venue.json`, do it only now. It replaces the name, color, tagline, and all opening hours, so importing it again later would undo what you changed in the app.

## 2. Sign in for the first time

1. Open the link from the server's log (install step 4). It works once, within an hour. Enter your email and a password of at least 12 characters. You are now the admin.
2. From then on, sign in at `https://<DOMAIN>/staff/`.
3. Open **Settings → Server health**. **Backup** should show a recent time. If it says that there is none, do the last install step.
4. Open **Settings → Branding**, enter the venue's name, pick its color, and choose your logo. The preview shows it in light and dark. A square logo, at least 192 pixels wide, is also the icon of the staff app when somebody adds it to a phone's home screen. Others see a change when they open the app again.
5. Open **Settings → Opening hours**, and tap each day of the normal week to set its hours. A day can have several, and **Same hours on** copies them to other days. Closing at `02:00` means the next morning, and days that you leave out count as closed. Use **Add special day** for holidays, for one day or several in a row. Guests see changes when they open or reload the menu.

On a phone, the sections that do not fit at the bottom are under **More**.

## 3. Add your menu, tables, and staff

**Menu**: use **Add category**, then **Add item** in the menu button of that category. For each category, **Made by** decides whether its orders go to the bar's or the kitchen's display. **Add hours** in the same form is for what guests can order only at some times, such as lunch from Monday to Friday, 11:00 to 15:00. Outside these hours they still see it, and staff can still order it. This needs your time zone, which you set under **Settings → Features** when you turn on something that needs a clock, such as **Happy hour**. For a long menu, [import a spreadsheet](TAVERN_MENU_SPREADSHEET.md) instead. Check the allergens of every item, because guests rely on them. **Choices and extras**, at the bottom of the page, holds things like the kind of milk.

**Tables**: use **Add table** for each one, with an area such as Terrace if you like. **Print all cards** opens the QR cards in a new tab, so allow pop-ups. The venue's name is on the cards, so print them only once it is right. **Floor plan** is optional: drag the tables to where they stand.

**Staff**: confirm your password, then **Add someone**. Let them scan the invite's QR code, or send them the link. The link works once, for 24 hours, and is shown only then; **New invite link** makes another. Turn **Admin** on only for people who may change the menu, prices, accounts, and keys. A second admin helps if you forget your password.

**Devices**: on each phone or tablet that should ring for new orders, calls, and late checklists, turn on **Settings → Notifications on this device**. On an iPhone or iPad, add the app to the Home Screen first. Notifications stop at sign-out, and at the latest 12 hours after signing in. At the bar and in the kitchen, open **Orders → Bar display** or **Kitchen display**.

**Try it**: scan a card with your own phone, order something, and take the order through **Orders** to **Served**. Then close its bill under **Bills**. For guests who don't use a phone, staff order with **Take an order** under **Orders** or at a table under **Floor**. Do this before you connect the till, because every sale sent to the till is real.

## 4. Add your own keys

All of this is optional. The contracts and their costs are between you and each service. Open **Settings → API keys** and confirm your password. The server encrypts the keys, and nobody can read them there again.

Saving does not check a key. **Settings → Server health** shows how the last use of a key went.

| Key | Copy from your account | Then |
| :--- | :--- | :--- |
| Online payments (Besteron) | Client ID (CID), payment key, API key | Guests see **Pay online** on their bill. To try it first, see below |
| Till and fiscal receipts (eBlagajna) | Server address, business ID, client ID, client secret | Set the till up as below |
| AI assistant (Anthropic, OpenAI, or a service with OpenAI's API) | Model name, as the service writes it, and API key. For OpenAI, or a service with its API, also the server address | Staff see **Assistant** when they open the app again. Their questions go to that service, and so does what it looks up, such as sales, stock, and open tables |
| Email (Resend or Brevo) | The address that sends, which the service has to know, and API key | Guests who ask for a table and give an address get your answer by email |
| Text messages (Twilio or Brevo) | The name or number that sends, and for Twilio account SID and auth token, or for Brevo the API key. Also your country code, such as `386`, for phone numbers without one | All other guests who ask for a table get your answer as a text message. Each one costs you money |

A guest's address or phone number, and when they come, then go to that service. If a message did not go out, **Reservations** says so.

**A Besteron test account**: turn on **This is a test account** when you add its key. Tavern then marks bills as paid although no money arrives, and a connected till would report them as real sales. So use it only before you open, and replace the key with the real one before you connect the till.

**The till**, under **Settings → Till**:

1. Choose what the till calls **Cash** and **Card**, and **Paid online** if guests can pay online. Ask your accountant what to choose for **Paid online**.
2. Give every item on the menu an article, which decides its tax. **Match by name** finds those that have the same name in the till.
3. Turn on **Send paid bills to the till**, and save. From then on, every paid bill goes to the tax office. There is no test mode, and a receipt can only be cancelled in the till, so compare the first one with the till. Bills that were paid before are not sent later.

With the key alone, even before step 3, **Statistics → Till** shows everything that the till has sold, also what did not go through Tavern. It starts with the last 31 days, and each new day appears once it is over. Tavern's own sales are part of it, so do not add the two up.

A bill that the till does not accept waits under **Receipts**, which says what to do.

## 5. Turn features on or off

Open **Settings → Features**. A change counts at once, but pages that are already open may need a moment, or have to be opened again.

| Feature | At first | What it does, and what to do first |
| :--- | :--- | :--- |
| **Ordering at the table** | on | Guests order and call the staff from their table, at any hour. Without it, they only read the menu |
| **Takeaway** | off | Anybody with the address can order and collect, but only while you are open. Enter your opening hours first: without any, you count as always open. It asks for your time zone, such as `Europe/Ljubljana`, and needs ordering at the table. Staff can **Pause** it above the orders |
| **Reservations** | off | Anybody with the address can ask for a table, up to 60 days ahead, with a name and a phone number. Somebody has to answer them under **Reservations**. Needs your opening hours and your time zone, as takeaway does. A guest's details are deleted a day after the visit. If you turn it off, you still see those that you have |
| **Venue code** | off | Guests at a table type four characters, so that nobody orders from home. As soon as it is on, write the code from **Orders** on a board, or nobody can order |
| **Song requests** | off | Guests at a table ask for songs, which staff see under **Songs**. Somebody has to play them |
| **Choices and extras** | on | Items on the menu can have choices and paid extras |
| **Events and photos** | on | Admins publish events and photos under **Events**, next to the guests' menu |
| **Quiz** | on | Staff host a pub quiz under **Quiz**, once an admin has written questions. It can also run on a television |
| **Weather forecast** | off | Staff see the forecast next to their shifts. It asks for the latitude and longitude of your venue, such as `51.4779, -0.0015`, and for who makes the forecast |
| **Late checklists** | on, once it knows your time zone | Everybody with notifications hears when the time for a checklist is over and something on it is not done. One that repeats is told once each time. If you use neither takeaway nor reservations, turn it on here and enter your time zone |
| **Happy hour** | on, once it knows your time zone | Things on the menu cost less at hours that an admin has chosen |

The same features are in `.env` on the server, which you can leave as it is. It counts only for features that no admin has changed in the app.

**Stock**, **Recipes**, **Shifts**, **Checklists**, **Cash up**, and, for admins, **Statistics** are always there. You can start with them whenever you like.

### Shopping lists

For everything that you count under **Stock**, an admin can enter who delivers it, and how many there should be after a delivery. **Shopping list** then shows what is running low and how many to get, as one list for each supplier, to copy into a message or to print.

### Numbers for the accountant

An admin opens **Statistics**, picks a day, a week, or a month, and presses the download button next to **Refresh**. There are three spreadsheets (CSV):

- **Sales by day**: orders, sales, and what was paid and given back, by cash, card, and online.
- **Items sold**: every item, how many, and for how much.
- **Cash reports**: every count that was handed in during these days, with the difference.

A day goes from 5:00 to 5:00, as in the statistics. Sales count when guests order, and payments when they pay, so the two can differ. The files do not split off VAT, and they do not have what only your till sold: take both from the till. Money that a guest paid online too late, and that you still have to give back, is not in them either.

## 6. Before you open

- [ ] The name, hours, prices, and allergens are right in the guests' app, in each language that you use.
- [ ] Every table has its card, and one from each area opens the right table.
- [ ] Everybody has signed in once, and the devices at the bar ring for a new order.
- [ ] The key for online payments, if there is one, is the real one and not that of a test account.
- [ ] Every sale gets a fiscal receipt, from Tavern once the till is connected, or made by hand in your till.
- [ ] **Server health** has no problems, and [the backups are copied to another machine](../../deploy/tavern/README.md#backups).
- [ ] You have your own copies of `secrets/realm_master_key`, `.env`, and the `branding/` folder, because no backup has them. Keep the key apart from the backups.

## Later on

- [Update Tavern](../../deploy/tavern/README.md#update), or go back to an older version.
- Restore a backup [on the same server](../../deploy/tavern/README.md#restore-on-the-same-server) or [on a new one](../../deploy/tavern/README.md#restore-on-a-new-server). Then read [After a restore](../../deploy/tavern/README.md#after-a-restore) before you take money again.
- [Solve problems](../../deploy/tavern/README.md#problems), such as when every admin is locked out.
