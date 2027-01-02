# Deploying Corsair

One server runs a self-hosted Corsair instance: Caddy (HTTPS, the Flutter Web app from `apps/corsair` at `/`, and the reverse proxy for `/api/` including WebSockets), `corsair_server` (`apps/corsair_server`), Postgres 16, and a daily backup. Run every `docker compose` command in the folder of the installation: `~/corsair`, or `deploy/corsair` of a clone.

## Install

You need a Linux server with Docker 27 or newer, 2 GB of memory, ports 80 and 443 open, and a domain whose DNS points at the server.

To move here from another server, follow [Restore on a new server](#restore-on-a-new-server) instead.

1. Download the newest release and install it. The script asks for the domain, puts everything in `~/corsair`, creates random passwords and keys in `secrets/`, and starts it. Caddy gets the HTTPS certificate by itself.
   ```bash
   app=corsair
   url="$(curl -fsS 'https://api.github.com/repos/FractalFable/realm/releases?per_page=100' \
     | grep -o "https://[^\"]*/$app-v[^\"]*/install.sh" | head -n 1)"
   curl -fsSL "${url:?there is no release of $app yet}" -o install-$app.sh && sh install-$app.sh
   ```
   If there is no release yet, [build it yourself](#build-it-yourself). The first lines of the script list its options, such as `--domain` and `--folder`.
2. Copy `secrets/realm_master_key` to a safe place that is not where the backups go: it is for encrypting server-side secrets (see [Config, Branding & BYOK Secrets](../../docs/CONFIG_AND_SECRETS.md)). Corsair stores none yet, but once it does, a restored backup needs this key.
3. Optionally change the settings in `.env`, such as `CORSAIR_REGISTRATION_MODE` or `CORSAIR_CARD_PACK_URL`, then run `docker compose up --detach --wait`.
4. `docker compose exec backup sh /backup.sh now`, because the first daily backup runs before players have created accounts, decks, or matches.

Players open `https://<DOMAIN>/`. All REST API calls and real-time match WebSockets (`/api/v1/ws` and `/api/v1/matches/*/ws`) go through `https://<DOMAIN>/api/` and `wss://<DOMAIN>/api/`.

**Without a connection**, a browser that has opened the page once still opens it, with your name and your cards, but without their pictures, for solo matches and building decks. Playing against others needs the server. Players stay signed in for 180 days, so on a shared device they should sign out: that also removes the account's decks and unfinished matches from it. After a lost device, a new password signs it out. Decks that have not reached the server yet stay, but only show for that account.

## Configuration

Settings live in `.env` (non-secret) and `secrets/` (mounted into containers under `/run/secrets/` via [`compose.yaml`](compose.yaml)):

- **`CORSAIR_NAME`** and **`CORSAIR_COLOR`**: what players see as the name of the game, also on a phone's home screen, and its main color, such as `E8261C`.
- **`CORSAIR_REGISTRATION_MODE`**: `open` (default) lets anyone create an account; with `inviteOnly`, each new player needs an invite link. Players who have an account do not notice the difference.
- **`CORSAIR_TURN_MINUTES`**: how many minutes each player has to think in a turn of an online match, from 1 to 60 (default 4). Who takes longer loses, so nobody can keep an opponent waiting. With `0`, there is no limit.
- **Invite links**: `docker compose exec corsair_server /app/bin/corsair_server invite` prints a link that lets one new player create an account, once, within 7 days. `invite 5` prints five. Send each link only to the person it is for.
  - `invite list`, in place of `invite`, shows the links that nobody has used yet: the ID that was printed in front of the link, when it was made, and until when it works. The links themselves are not kept, so they cannot be shown again.
  - `invite cancel <ID>` stops a link from working. The whole link does in place of the ID, and `invite cancel all` stops every one. Accounts that were made with a link stay.
- **Remove a player**: `docker compose exec corsair_server /app/bin/corsair_server players remove mara@example.com` signs that player out everywhere and refuses them from then on. Their player name does in place of the email address.
  - `players list` shows everyone who has an account, and who was removed. `players restore mara@example.com` lets a player in again, with the same password, decks, and results. If you had made a link for a new password for them, make another one.
  - A match that the player is in ends within a few minutes, and the opponent wins. With `CORSAIR_TURN_MINUTES=0`, the opponent may have to concede it if the player was not connected.
  - They could make a new account with an unused invite link, so cancel those they may have. With `CORSAIR_REGISTRATION_MODE=open`, they could do that at any time.
  - Cards that their device has already downloaded stay on it.
- **Forgotten password**: `docker compose exec corsair_server /app/bin/corsair_server reset-password mara@example.com` prints a link that lets that player choose a new password, once, within 24 hours. Their player name does in place of the email address.
  - The old password stops working at once, and the player is signed out everywhere. Decks, lists, and results stay.
  - Whoever has the link gets the account. So be sure who is asking, and send it only to them. The server sends no emails.
  - Players who know their password change it themselves, under **Account**.
- **Match logs**: `docker compose exec -T corsair_server /app/bin/corsair_server matches export <match id> > match.json` saves everything that happened in an online match, for a bug report. `all` in place of the ID saves every match. The file names the hidden cards of both players, so do not give it to anyone who is still playing. Solo matches are logged on the player's device, and **Report a problem** at the table saves them.
- **`CORSAIR_CARD_PACK_URL`**: optional address of a JSON file with your own cards. See [Your own cards](#your-own-cards).
- **External card artwork CDN & CSP**: by default, [`Caddyfile`](Caddyfile) enforces a strict `Content-Security-Policy` that allows only same-origin resources (`'self'`) and same-origin WebSockets (`wss://{$DOMAIN}`). You have two ways to serve custom card artwork:
  1. **Self-hosted (recommended, no CSP change)**: place files in `branding/`, run `chmod -R a+rX branding`, and point your pack's `imageBaseUrl` at `https://<DOMAIN>/branding/`. Only players who are signed in can open what is in there.
  2. **External artwork host**: if `CORSAIR_CARD_PACK_URL` references card images on a separate HTTPS CDN (for example `https://cards.example.com`), use a `Caddyfile` of your own. Updates leave it alone, so after each update, run the first command again and compare the two.
     ```bash
     docker run --rm "$(docker compose config --images | grep caddy | head -n 1)" cat /etc/caddy/Caddyfile > Caddyfile.new \
       && cp -n Caddyfile.new Caddyfile
     ```
     A `Caddyfile` that was there already, such as the one of a clone, is kept: compare the two, and replace it with the new one if you never changed it. Append that exact origin to `img-src` in it. Never use `*`.
     ```caddyfile
     img-src 'self' data: blob: https://cards.example.com;
     ```
     Then put this in `compose.override.yaml`, and run `docker compose up --detach --wait --force-recreate caddy`:
     ```yaml
     services:
       caddy:
         volumes: ["./Caddyfile:/etc/caddy/Caddyfile:ro"]
     ```

### The app for Windows

Players on Windows can have Corsair in a window of its own: **Settings → More → Get the app for Windows**, or `https://<DOMAIN>/windows/Corsair.exe`. They open that file once. It installs itself without an administrator, knows this server, and from then on gets each new version from here.

- The service `windows_app` looks for a new version every 10 minutes and takes the newest that is not newer than this server. So nobody has to do anything for it, and after an update of the server the app follows by itself, about half an hour later if the server was built right after a change. `docker compose logs windows_app` says which version players get.
- The source keeps the last 30 versions. A server that is older than all of them offers none until its next update. One that has an app already keeps it.
- `CORSAIR_WINDOWS_APP_URL` in `.env` says where it comes from. Leave it empty to offer none. The files are signed there, and an app refuses what is not, even from this server ([Git Workflow](../../docs/GIT_WORKFLOW.md#windows-app)). An app with changes of your own needs a fork with its own key.
- Windows warns about a program that it does not know: **More info → Run anyway**. A certificate that costs money would only show a name there. The warning goes once Windows has seen the file on many computers.
- If you use a `Caddyfile` of your own, add the part for `/windows/` from the new one.

### Who can get in

With `CORSAIR_REGISTRATION_MODE=inviteOnly`, only the people you send an invite link. Set it before the first start, because accounts that were made while it was `open` stay.

These parts answer everyone, because the app needs them before anybody is signed in:

- the files of the web app and of the app for Windows, without your cards and pictures,
- the name, the color, and the public settings of the server (`/api/v1/bootstrap`, `/api/v1/manifest.json`, `/api/v1/corsair/config`),
- signing in, and the forms behind the links for an invite, a new password, and the first admin. Without a valid link, the forms do nothing.

Everything else needs an account: cards, pictures, decks, rooms, matches, replays, the leaderboard, and both live connections.

## Your own cards

Your cards join the built-in ones. They can also replace them, with a game of your own: see [below](#a-game-of-your-own). The server reads the file when it starts, and gives it to every player.

**Who can see them**: only players who are signed in. That goes for the cards, their pictures, and everything else in `branding/`, so with cards of your own the app asks everyone to sign in first. But by default anyone can create an account: set `CORSAIR_REGISTRATION_MODE=inviteOnly` in `.env` to keep your cards among the people you invite. If you use a `Caddyfile` of your own, compare it with the new one after an update, because the rules for `branding/` are in it. Files on another server are as open as that server leaves them.

1. Write the file, for example `branding/cards.json`, and run `chmod -R a+rX branding`:
   ```json
   {
     "packId": "example-pack",
     "name": "Example Pack",
     "version": "1",
     "imageBaseUrl": "https://corsair.example.com/branding/cards/",
     "cards": [
       {"id": "OWN-001", "name": "Example Leader", "type": "leader", "colors": ["green"], "power": 5000, "life": 5},
       {"id": "OWN-002", "name": "Example Scout", "type": "character", "colors": ["green"], "cost": 1, "power": 2000,
        "counter": 1000, "keywords": ["rush"], "imagePath": "002.png"}
     ]
   }
   ```
   `imageBaseUrl` and `imagePath` are optional. No card may have the `id` of a built-in card, which start with `EX01-` and `EX02-`. [`card_catalog.dart`](../../packages/corsair_core/lib/src/card_catalog.dart) and [`ability.dart`](../../packages/corsair_core/lib/src/ability.dart), with the folders of the same names beside them, have all the fields and abilities.
2. Set `CORSAIR_CARD_PACK_URL=https://<DOMAIN>/branding/cards.json` in `.env`. A file on another server works too, if this server can reach it.
3. `docker compose up --detach --wait`, and after a later change of the file `docker compose restart corsair_server`. `docker compose logs corsair_server` says how many cards were added.

If the file is missing or has a mistake, the server does not start, and its log says why. When a card changes or goes, matches that can no longer continue end without a winner, and decks with a missing card can no longer be played. Players who have the page open need to reload it.

### A game of your own

The same file can change the rules and hide the built-in cards. Add these parts to it:

```json
"rules": {"format": 1, "id": "example", "name": "Example Duel"},
"starterDecks": [
  {"id": "scouts", "name": "Example Scouts", "leaderId": "OWN-001",
   "mainDeck": [{"cardId": "OWN-002", "count": 4}]}
]
```

- `rules` says how a match goes: deck size, hand, Life, the phases of a turn, the words on screen, and so on. The lines above are only its start. [Rules File](../../docs/apps/CORSAIR_RULES.md) explains all parts, and has a complete one to copy. With `rules`, players get only your cards.
- `"replacesBuiltIn": true`, without `rules`, hides the built-in cards and keeps the built-in rules.
- `starterDecks` are the decks for new players and the solo opponent. You need at least one when the built-in cards are hidden, and each must be allowed by the rules. In a pack that only adds cards, they replace the built-in starter decks.

When you change the game, all decks that players have saved stay in their list, but they cannot play those that the new rules or cards do not allow.

## Update

Run the commands of step 1 under [Install](#install) again. The script finds the installation, makes a backup, replaces the files that come with a release, and restarts. Passwords, settings, data and backups stay. It changes nothing if the backup fails, if you changed one of those files, or if what runs is newer.

**This also moves a clone to the ready-made version.** It stays in its folder, `deploy/corsair`, and is updated with the script from then on, not with `git pull`.

An older version may not work with the database after an update. So to go back, run the commands in the file `GO_BACK.txt` that the script names at the end, in `.previous/`. They also restore the backup from before the update, and what was entered since is then missing. See [After a restore](#after-a-restore).

## Build it yourself

For code of your own, or a version that has no release yet. The build needs about 4 GB of memory and 15 GB of disk, and takes several minutes the first time.

```bash
git clone https://github.com/FractalFable/realm.git && cd realm/deploy/corsair
./init.sh                                       # creates .env and secrets/
# set DOMAIN in .env, then:
docker compose up --detach --build --wait
```

Then go on with step 2 under [Install](#install).

**Settings → More → Patch notes** in the app shows, above the notes, the commit that it was built from, such as `1a2b3c4d5e6f_2026-12-27`, with `+changed` if you changed files of the app and did not commit that. It needs a clone: a downloaded archive of the code or a Git worktree has no version, unless you add `--build-arg CORSAIR_BUILD=<version>` to `docker compose build`.

To update:

```bash
docker compose exec backup sh /backup.sh now
git pull
docker compose build --pull
docker compose pull postgres
docker compose up --detach --wait --force-recreate
```

To go back, restore the backup from before the update first, because an older version may restore less carefully:

```bash
docker compose stop corsair_server
docker compose run --rm backup restore corsair-2026-01-31T040000Z.dump
git checkout <the commit from before, which git reflog lists>
docker compose up --detach --build --wait
```

Then see [After a restore](#after-a-restore), and run `git switch develop` before the next update.

### Update by itself

A server that was built from a clone can do this alone. It is off until you turn it on:

```bash
./auto_update.sh on       # from now on
./auto_update.sh status   # what runs, what waits, and whether somebody is using Corsair
./auto_update.sh now      # once, and at once
./auto_update.sh off
```

- **What it does**: every 5 minutes, it looks for changes on `develop` that concern Corsair, and builds them, which takes some minutes of all processor cores. It puts them live when there is no online match, room, waiting player, or running tournament (one in which nothing has happened for an hour does not count), and either nobody has Corsair open and nobody has used it for 5 minutes, or nobody has used it for 30 minutes. The restart takes about 20 seconds, right after a backup.
- **New cards**: put them next to the old ones as `branding/cards.json.new`. A minute later they count as complete, and go live in the same way. The old ones stay as `cards.json.old`.
- **If the new version does not start**, the one from before comes back, with its cards. The refused cards stay as `cards.json.refused`, and the reason is in `.auto_update/failed.log`. A restart that was cut off, for example by a power failure, is finished a minute later.
- **What waits for you**: a change of the database or of `compose.yaml`, because the images from before may not work after it. New cards then wait, too. So does everything if it cannot tell which version runs. `status` says so, and `now` puts it live. If that version does not start, go back as above, with the backup.
- **`now`** also restarts while somebody has Corsair open, but never during an online match. It can interrupt a match against the bot.
- **Trust**: it runs whatever is merged into `develop`, without asking. It needs `cron`, `git`, and 10 GB of free disk. It stops if you have changed files of the clone. A server from a release does not need it.
- While it is on, build and restart nothing by hand: use `now`.

## Backups

- Every day a custom-format dump goes to `BACKUP_DIR`. Files older than `BACKUP_KEEP_DAYS` are deleted, but only while the newest backup is less than a day old, and never the newest ones, as many as that number. `docker compose ps` marks `backup` as unhealthy when the newest daily backup is more than 26 hours old.
- **Copy the backup folder to another machine every day**, for example with `rclone` or `restic`. A backup on the same disk does not survive losing the server.
- Backup dumps hold user accounts, password hashes, decks, and match replays unencrypted. Keep off-host copies private.
- They hold the whole database. **Not in them, so keep your own copies**: `secrets/realm_master_key` (apart from the backups), `.env`, `branding/`, and `compose.override.yaml` and `Caddyfile` if you made them.

## Restore on the same server

Use the name of a file in `BACKUP_DIR`:

```bash
docker compose stop corsair_server
docker compose run --rm backup restore corsair-2026-01-31T040000Z.dump
docker compose up --detach --wait
```

This replaces everything in the database. Existing data is saved first as `before-restore-….dump`. If the database is too damaged for that, pass `--discard` after the file name. Then see [After a restore](#after-a-restore).

## Restore on a new server

You need the backup file and your copies of `realm_master_key`, `.env`, `branding/`, and `compose.override.yaml` and `Caddyfile` if you made them. A backup from an older version is fine, but the new server must not get an older version than the one that made the backup. If you built it yourself from code that is newer than the newest release, build it again here.

1. Install Docker, and point the domain's DNS at the new server. Download `corsair-<version>.tar.gz` of the newest release from the [releases](https://github.com/FractalFable/realm/releases), and unpack it: `mkdir ~/corsair && tar -xzf corsair-*.tar.gz -C ~/corsair --strip-components 1`. (Or clone the repository, as under [Build it yourself](#build-it-yourself), and add `--build` in step 5.)
2. Put `.env` and `branding/` in that folder, and go on there. If you had a `compose.override.yaml` or a `Caddyfile` of your own, put them there too. Without your old `.env`, set `DOMAIN` and the rest again after the next step.
3. `./init.sh /path/to/realm_master_key`. If the key is lost, run `./init.sh` alone: players, decks, and matches do not need it.
4. Put the backup file in `BACKUP_DIR`: `mkdir -p backups`, then copy it there.
5. Restore it, and start everything.
   ```bash
   docker compose run --rm backup restore corsair-2026-01-31T040000Z.dump
   docker compose up --detach --wait
   ```

## After a restore

- Sign in at `https://<DOMAIN>/` with the same email and password as before, and look at your decks and replays.
- Everything after the backup is missing: accounts, decks, and matches, and what those matches did to the ratings. Passwords changed since then are the old ones again. An invite link that was used or cancelled since then works again until its 7 days are over, so list them and cancel those that should not.
- Matches that were being played at the time of the backup are open again, at the move they had reached. Until such a match ends, its players cannot start another one. Either of them can open it and concede. Who opens it and then leaves for 90 seconds loses it, but nobody loses it by never opening it.
- The queue for casual and ranked matches is empty, so players who waited in it have to look for a match again. Rooms that waited for a guest are open again, and close 30 minutes after they were created.

## Problems

- **"Cannot read IPv6 setup"**: set `IPV6=false` in `.env`.
- **Card artwork fails to load**: the browser's console will report a CSP `img-src` violation if your card pack uses an external host not listed in the `Caddyfile`. Add the host as described under Configuration.
- **`corsair_server` keeps restarting after you set `CORSAIR_CARD_PACK_URL`**: `docker compose logs --tail 20 corsair_server` says what is wrong with the file. Leave the setting empty to start without it, but matches that use your cards then end.
- **Match WebSockets fail to connect**: verify that any upstream CDN or firewall passes HTTP/1.1 `Upgrade: websocket` headers to `/api/v1/ws` and `/api/v1/matches/*/ws`, and that `DOMAIN` in `.env` matches the hostname players open in the browser.
- **Logs**: `docker compose logs --tail 100 <service>`.
- `docker compose down` keeps database data. **`docker compose down --volumes` deletes the database**, but not `BACKUP_DIR`.

## Changing this folder

Everything under `deploy/` is Tier 4 (see [Code Review Policy](../../docs/REVIEW_POLICY.md)). [`./scripts/test_deploy_corsair.sh`](../../scripts/test_deploy_corsair.sh) installs everything, plays a match in a real browser, and restores a backup on the same server and on a new one; CI runs it when this folder changes. It uses ports 80 and 443 and refuses to run where Corsair is installed.
