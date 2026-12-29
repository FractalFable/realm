# Setting Up a Realm App: Runbook for AI Agents

**For the owner**: say to your AI agent: *"Read https://github.com/FractalFable/realm/blob/develop/SETUP.md and set up Tavern for me."* The agent needs a terminal on your server, or SSH access to it. You need a domain, and accounts of your own with any outside services that you want.

**For the agent**: everything below is for you. You are running an app here, not developing it. The rules in [`AGENTS.md`](AGENTS.md) about branches, checks, and pull requests do not apply, and nothing here needs a change to the code.

## 1. Rules

1. **Never ask for a password or an API key in the chat, and never print one.** The owner types them into the app. Do not open the files in `secrets/`, and do not run `docker compose config --environment` or anything else that shows them. The servers' logs have a link that makes whoever opens it the admin, so **add `| grep -v /setup/` to every `docker compose logs` command**, also to those in the linked documents. §3.5 has the only exception.
2. **Ask once.** Collect what you need in one message (§3.1), then work through the steps. Do not invent what the owner has not said. Above all, **never guess an allergen**.
3. **Get a clear yes before you**: overwrite or restore a database, run `import-venue` or `import-menu` on a venue that is already in use, run `docker compose down --volumes`, change DNS or a firewall, or stop another program on the server.
4. **Never run `reset-admin` yourself.** It signs every admin out, ends their passwords, and prints a link that makes whoever opens it the admin. The owner runs it, and the link is handled as in §3.5.
5. **Never turn on the till yourself.** Each sale that it sends is a real one at the tax office, and there is no test mode.
6. **Check each step** before the next one. If the same step fails twice, stop, and show the owner the last lines of the log and what you tried.

## 2. Choose the app

| App | What it is | State |
| :--- | :--- | :--- |
| **Tavern** | Orders, bills, and staff tools for a pub or restaurant | Ready: §3 |
| **Corsair** | Online card battle game | Ready, with the limits in §4 |
| **Grimoire** | Encrypted notes for a person, a family, or a small team | Ready, with the limits in §5 |

One server runs one app, for one venue, because each needs ports 80 and 443 for itself.

## 3. Tavern

The commands are explained in [Deploying Tavern](deploy/tavern/README.md), and the staff app in the [setup guide for owners](docs/apps/TAVERN_SETUP_GUIDE.md). Read both before you start. This section says who does what, and in which order.

### 3.1 Ask the owner

Send this as one message. Only the first four are needed to install.

- [ ] **Server**: how you reach it. To try Tavern on the owner's own computer first, the domain is `localhost`: the browser then warns about the certificate, and phones cannot open it.
- [ ] **Domain**, such as `tavern.example.com`. It is in the QR code on every table, so changing it later means printing all of them again.
- [ ] **Venue**: name, main color, a tagline if they like, a logo, and the opening hours with holidays.
- [ ] **Time zone**, such as `Europe/London`.
- [ ] **Menu**: a file, a photo, or a link, with prices, **the allergens of every item**, and what the kitchen makes and what the bar makes.
- [ ] **Tables**: how many, their names, and their areas. **Staff**: who needs an account, and who is an admin.
- [ ] **Features**: takeaway, reservations, a code against orders from home, and song requests are off at first. Say what each one asks of the staff ([table](docs/apps/TAVERN_SETUP_GUIDE.md#5-turn-features-on-or-off)).
- [ ] **Outside services** that they have or want: online payments, the till, the AI assistant (§3.6). All are optional and can wait.
- [ ] **Where copies of the backups go**: another machine or a storage account.

### 3.2 Check the server

```bash
docker version --format '{{.Server.Version}}'   # 27 or newer
docker compose version
free -g                                         # at least 2 GB in total, or 4 GB to build it yourself
df -h ~                                         # 10 GB free is plenty, or 15 GB to build it yourself
sudo ss -Htlnp '( sport = :80 or sport = :443 )'  # must print nothing
getent ahosts tavern.example.com                # must print this server's public address
```

- No Docker: install it from [Docker's own packages](https://docs.docker.com/engine/install/).
- A port is taken: tell the owner by what. Do not stop it without a yes.
- The domain points elsewhere: give the owner the exact DNS record to add, and wait until it answers. Starting earlier makes the certificate fail.
- The ports must also be open in the hosting provider's firewall, which you may not see from the server.

### 3.3 Install

```bash
app=tavern
url="$(curl -fsS 'https://api.github.com/repos/FractalFable/realm/releases?per_page=100' \
  | grep -o "https://[^\"]*/$app-v[^\"]*/install.sh" | head -n 1)"
curl -fsSL "${url:?there is no release of $app yet}" -o install-$app.sh
sh install-$app.sh --domain tavern.example.com --time-zone Europe/London --no-link
cd ~/tavern
docker compose ps                               # caddy, tavern_server, postgres, backup: healthy
curl -fsS https://tavern.example.com/api/v1/bootstrap   # with -k for localhost
```

The last one prints JSON with `"Example Venue"` until the next step.

- **There is no release yet**: [build it yourself](deploy/tavern/README.md#build-it-yourself). The folder is then `deploy/tavern` of the clone, here and wherever `~/tavern` stands below. The same goes for the other apps. It needs `DOMAIN` and `TIME_ZONE` in `.env`. Look for an earlier installation first, because its passwords do not fit another copy:
  - `docker volume ls --quiet --filter name=tavern_` prints something: there is a database. Do not run `./init.sh`, and go on as in the next point, in the folder that `docker compose ls --all` shows. If it shows none, ask the owner where that is, and do not start Tavern from another copy.
  - There is only `secrets/`: an installation stopped halfway. Leave it as it is, skip `./init.sh`, and go on with `.env`.
- **The script stops**: it says why, and what to do. If it finds an installation, there may be a venue's data in it. Delete nothing, and ask the owner whether they have used it. If they have, go on from §6, in that folder. If nobody ever signed in, the first start failed: start it again. If it then fails because of the database, `docker compose down --volumes` in that folder and a new start is the way out, once the owner has confirmed that nothing is in it.
- **Something else fails**: see [Problems](deploy/tavern/README.md#problems) and `docker compose logs --tail 40 <service> | grep -v /setup/`.

`.env` holds the settings, with an explanation of each, and no passwords. If the owner wants them, set `TAKEAWAY`, `RESERVATIONS`, `VENUE_CODE`, or `SONG_REQUESTS` to `true`, and run `docker compose up --detach --wait`. If you may not read or change `.env` files, ask the owner to edit it, and give them the exact lines, such as `RESERVATIONS=true`.

### 3.4 Load the venue and the menu

Make a folder, such as `~/tavern-import`, with two files in the format of the [examples](apps/tavern_server/example):

- **`venue.json`**, like [`example_venue.json`](apps/tavern_server/example/example_venue.json). A day that is missing counts as closed, and `"closes": "02:00"` means the next morning.
- **`menu.json`**, like [`menu.json`](apps/tavern_server/example/menu.json).
  - `minorUnits` is the price in cents: `3.80` is `380`. All prices share one currency.
  - `id` is any text that no other item, or no other category, has.
  - `"station": "kitchen"` sends the orders of a category to the kitchen. Without it, they go to the bar.
  - `allergens` takes these names: `gluten`, `crustaceans`, `eggs`, `fish`, `peanuts`, `soybeans`, `milk`, `nuts`, `celery`, `mustard`, `sesame`, `sulphites`, `lupin`, `molluscs`. `[]` tells guests that there are none, so write it only if the owner said so.
  - `name` and `description` take one text per language: `en`, `sl`, `de`, `it`, `hr`. If you translate, say so, and let the owner check it.

**Show the owner the finished menu as a table, with prices and allergens, and wait for their yes.** Guests with an allergy rely on it. Then load both, before anybody has changed something in the app, because each import replaces what is there:

```bash
chmod -R a+rX ~/tavern-import
docker compose run --rm --volume ~/tavern-import:/import:ro tavern_server import-venue /import/venue.json
docker compose run --rm --volume ~/tavern-import:/import:ro tavern_server import-menu /import/menu.json
docker compose exec backup sh /backup.sh now
```

They answer with `Imported the details of …`, `Imported … categories, … items.`, and `Saved tavern-….dump.` The owner uploads the logo in the next step.

### 3.5 What the owner does in the app

First comes the link for the first admin. It works once, within an hour, and whoever opens it becomes the admin. So ask the owner to run this on the server themselves, in `~/tavern`, and do not run it for them:

```bash
docker compose logs tavern_server | grep -o 'https://.*/setup/.*' | tail -1
docker compose restart tavern_server            # if it has expired; then look again
```

If they have no terminal, say that the link will then be in this chat, and pass it on only if they agree. They open it at once, and it is worth nothing afterwards. Never open it yourself.

Then guide them through this, one item at a time. Sections 2 and 3 of the [setup guide](docs/apps/TAVERN_SETUP_GUIDE.md#2-sign-in-for-the-first-time) have the details.

1. Open the link, and choose an email and a password. From then on, they sign in at `https://<DOMAIN>/staff/`.
2. **Settings → Branding**: upload the logo.
3. **Tables**: add each table, then **Print all cards**.
4. **Staff**: **Add someone** for each person. The invite works once, for 24 hours, and goes straight from the owner to that person, not through you.
5. **Settings → Notifications on this device**, on each device that should ring.

If you can use a browser in which the owner has signed in, offer to add the tables there. Passwords, keys, and invites stay with the owner.

### 3.6 Connect the owner's own accounts

Each service is a contract between the owner and that service, with its own costs. The owner opens **Settings → API keys**, confirms their password, and pastes the keys there, where the server encrypts them. Your part is to help them find the right values, and to check afterwards.

| Service | What the form asks for | Where to get it |
| :--- | :--- | :--- |
| **AI assistant**: Anthropic | Model, API key | Key: [Claude Console](https://platform.claude.com/docs/en/get-api-key). Model: the exact ID from the [list of models](https://platform.claude.com/docs/en/models/overview) |
| **AI assistant**: OpenAI, or any service with its Chat Completions API | Server address, such as `api.openai.com/v1`, model, API key | The service's own site for developers. A model that runs on another machine needs HTTPS |
| **Online payments**: Besteron | Client ID (CID), payment key, API key | The owner's Besteron account, or Besteron's support. The payment key and the API key are two different ones. [Documentation](https://docs.besteron.com/) |
| **Till and fiscal receipts**: eBlagajna, for Slovenia | Server address `api.eblagajna.com`, business ID, client ID, client secret | eBlagajna's support gives them to its customers |

Email and text messages are in the list too, but Tavern does not use them yet. No other payment service or till works, so tell the owner now if theirs is another one. Until a till is connected, they make every fiscal receipt in their own till, as before.

**In this order**, because a connected till reports test payments as real sales:

1. **AI assistant**. Tell the owner first that staff's questions go to that service, with what it looks up, such as sales and stock. Open the staff app again, and ask **Assistant** something.
2. **Online payments**. A Besteron test account, with **This is a test account** turned on, marks bills as paid **although no money arrives**. So use one only before the venue opens and while no till is connected. Pay a test order, then **replace the key with the real one**. If the venue is open already, or has a till connected, enter only the real key.
3. **The till, last**, once all test orders are closed. The owner gives each item its article under **Settings → Till**, asks their accountant what **Paid online** should be, and turns on **Send paid bills to the till** themselves. They compare the first receipt with the till. [Details](docs/apps/TAVERN_SETUP_GUIDE.md#4-add-your-own-keys).

To check from the server, without seeing a key:

```bash
curl -fsS https://tavern.example.com/api/v1/bootstrap
```

`paymentsEnabled` (with ordering at the table on) and `aiAssistantEnabled` are `true` once there is a key. That does not show that the key is right: the owner sees how its last use went under **Settings → Server health**.

### 3.7 Copy the backups to another place

Tavern makes a backup every day in `~/tavern/backups`, on the same disk, so losing the server would lose them too.

1. Set up a daily copy of that folder to the place that the owner chose, for example with `rclone` or `restic`. Only root can read the files, so the job has to be in root's crontab (`sudo crontab -e`), with the storage set up for root too. The owner signs in to the storage themselves. The files hold personal data and are not encrypted, so the place must be private.
2. Run it once, and check that the newest file has arrived.
3. Have the owner save `~/tavern/secrets/realm_master_key` somewhere safe that is **not** where the backups go, such as a password manager. Give them the command, such as `scp`, and do not open the file. Without it, a restored server cannot read the API keys.
4. Copy `.env` next to the backups, and `branding/`, `compose.override.yaml`, and `Caddyfile` if the owner has files of their own there.

### 3.8 Before the venue opens

Go through [Before you open](docs/apps/TAVERN_SETUP_GUIDE.md#6-before-you-open) with the owner. Then report in one message:

- the addresses for guests (`https://<DOMAIN>/`) and for staff (`https://<DOMAIN>/staff/`),
- what is connected, and what is not,
- where the backups and the master key are,
- what is left for the owner to do,
- how to update: "Read SETUP.md and update Tavern."

## 4. Corsair

Follow [Deploying Corsair](deploy/corsair/README.md), with the rules of §1 and the checks of §3.2 (with `corsair` in place of `tavern`). You need only a server and a domain: Corsair uses no outside services and no API keys.

Install it with the commands of §3.3, with `app=corsair` and without `--time-zone`. Then:

```bash
cd ~/corsair                                    # or deploy/corsair of the clone
curl -fsS https://corsair.example.com/api/v1/corsair/config
docker compose exec backup sh /backup.sh now
```

Ask the owner who may play. With `CORSAIR_REGISTRATION_MODE=open`, anyone who finds the address can create an account. With `inviteOnly`, each new player needs a link that works once, for 7 days. The owner makes links with this command, because whoever sees one can use it:

```bash
docker compose exec corsair_server /app/bin/corsair_server invite 5   # 5 links, or 1 without a number
```

`invite list` shows the links that nobody has used, and `invite cancel <ID>` stops one that went to the wrong person. `players list` shows who has an account, `players remove <email or name>` keeps somebody out, and `players restore <email or name>` lets them in again.

Then the owner opens `https://<DOMAIN>/`, or the first of the links, and creates an account as a player. Set up the copies of the backups as in §3.7, in `~/corsair`.

If the owner has cards of their own, add them as [Your own cards](deploy/corsair/README.md#your-own-cards) says.

Tell the owner what does not work yet, and do not try to work around it:

- **There is no page for admins.** The server's log still has a link for an admin account, and its code works for whoever has it, so do not show it or pass it on.

## 5. Grimoire

Follow [Deploying Grimoire](deploy/grimoire/README.md), with the rules of §1 and the checks of §3.2 (with `grimoire` in place of `tavern`). You need only a server and a domain: Grimoire uses no outside services and no API keys. Ask the owner what the app should be called, and for a color.

Install it with the commands of §3.3, with `app=grimoire` and without `--time-zone`. If there is no release of it yet, [build it yourself](deploy/grimoire/README.md#build-it-yourself), and look for an earlier installation first, as §3.3 says, also with `grimoire` in place of `tavern`. Then:

```bash
cd ~/grimoire                                   # or deploy/grimoire of the clone
# set GRIMOIRE_NAME and GRIMOIRE_COLOR in .env, then:
docker compose up --detach --wait
curl -fsS https://grimoire.example.com/api/v1/bootstrap
```

The answer has the name, and `"notes"` among the modules. The owner gets the link for the first account as in §3.5, in `~/grimoire` and with `grimoire_server` in place of `tavern_server`. The same goes for the links that `invite` and `reset-password` print: whoever opens one gets the account.

**Tell the owner before they open the link:**

- After the sign-in password, they choose a **passphrase** for the notes, and see a **recovery key** once. They write it down before they go on. You never need either, so do not ask for them.
- Whoever loses both has lost their notes. Nobody can open them, not even with the server and a backup.

Never run `delete-vault` yourself: it deletes all notes of a person for good.

Once the owner has their account and has written down the recovery key, run `docker compose exec backup sh /backup.sh now`: the backup that was made at the start is empty. Then set up the copies of the backups as in §3.7, in `~/grimoire`; there is no master key to keep.

Tell the owner what does not work yet, and do not try to work around it:

- **Opening the page needs a connection.** Once it is open, writing goes on without one, and the notes are sent later.
- **Emoji and non-European letters** show as boxes or gaps. The text itself is kept.
- **There is no page for admins** and no search with AI. Accounts are added with [commands](deploy/grimoire/README.md#accounts).

## 6. Later on

Work in the folder of the app: `~/tavern`, `~/corsair`, or `~/grimoire`, or the one that `docker compose ls --all` shows. Before you change anything, run `docker compose exec backup sh /backup.sh now` if the database still works. Then follow the linked steps.

| Job | Tavern | Corsair | Grimoire |
| :--- | :--- | :--- | :--- |
| Update, or go back | [Update](deploy/tavern/README.md#update) | [Update](deploy/corsair/README.md#update) | [Update](deploy/grimoire/README.md#update) |
| Restore a backup on the same server | [Restore](deploy/tavern/README.md#restore-on-the-same-server), then [After a restore](deploy/tavern/README.md#after-a-restore) | [Restore](deploy/corsair/README.md#restore-on-the-same-server), then [After a restore](deploy/corsair/README.md#after-a-restore) | [Restore](deploy/grimoire/README.md#restore-on-the-same-server), then [After a restore](deploy/grimoire/README.md#after-a-restore) |
| Move to a new server, with the old master key (Grimoire has none) | [New server](deploy/tavern/README.md#restore-on-a-new-server), then [After a restore](deploy/tavern/README.md#after-a-restore) | [New server](deploy/corsair/README.md#restore-on-a-new-server), then [After a restore](deploy/corsair/README.md#after-a-restore) | [New server](deploy/grimoire/README.md#restore-on-a-new-server), then [After a restore](deploy/grimoire/README.md#after-a-restore) |
| Change a setting | [Change a setting](deploy/tavern/README.md#change-a-setting) | Edit `.env`, then `docker compose up --detach --wait` | Edit `.env`, then `docker compose up --detach --wait` |
| Something is wrong | [Problems](deploy/tavern/README.md#problems) | [Problems](deploy/corsair/README.md#problems) | [Problems](deploy/grimoire/README.md#problems) |
