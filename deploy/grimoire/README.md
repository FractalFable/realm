# Deploying Grimoire

One server runs Grimoire for a person, a family, or a small team: Caddy (HTTPS, the web app from `apps/grimoire` at `/`, and `/api/`), `grimoire_server`, Postgres 16, and a daily backup. Run every `docker compose` command in the folder of the installation: `~/grimoire`, or `deploy/grimoire` of a clone.

Notes are encrypted in the browser before they are sent. The server, its owner, and its backups never see a title, a text, or a passphrase. So **nobody can open the notes of someone who lost both the passphrase and the recovery key**.

## Install

You need a Linux server with Docker 27 or newer, 2 GB of memory, ports 80 and 443 open, and a domain whose DNS points at the server.

1. Download the newest release and install it. The script asks for the domain, puts everything in `~/grimoire`, creates random passwords in `secrets/`, and starts it. Caddy gets the HTTPS certificate by itself.
   ```bash
   app=grimoire
   url="$(curl -fsS 'https://api.github.com/repos/FractalFable/realm/releases?per_page=100' \
     | grep -o "https://[^\"]*/$app-v[^\"]*/install.sh" | head -n 1)"
   curl -fsSL "${url:?there is no release of $app yet}" -o install-$app.sh && sh install-$app.sh
   ```
   If there is no release yet, [build it yourself](#build-it-yourself). The first lines of the script list its options, such as `--domain` and `--folder`.
2. Open the link that the script ends with, and create the first account. It works once, within an hour, and whoever opens it gets that account, so do not share it. Each start of the server makes a new one and ends the one before. To see the newest:
   ```bash
   docker compose logs grimoire_server | grep -o 'https://.*/setup/.*' | tail -1
   docker compose restart grimoire_server   # if it has expired; then look again
   ```
   The app then asks for a passphrase and shows a recovery key. Keep that key on paper or in a password manager.
3. If you like, set `GRIMOIRE_NAME` and `GRIMOIRE_COLOR` in `.env`, then run `docker compose up --detach --wait`.
4. `docker compose exec backup sh /backup.sh now`, because the first daily backup ran before there was anything to keep.

## Accounts

Everybody has their own notes, which no other account can see. There is no page for this, only these commands:

| Job | `docker compose exec grimoire_server /app/bin/grimoire_server …` |
| :--- | :--- |
| Add someone | `invite ana@example.com` prints a link that works once, for 24 hours. Send it only to them. |
| Their link was lost or is too old | `reset-password ana@example.com` prints a new one, also for someone who never used the first. |
| They forgot the **sign-in password** | `reset-password ana@example.com` signs them out everywhere, and prints a link for a new one. Their notes stay. |
| You forgot yours, of the first account | `reset-admin` ends that password and prints a link that works once, within an hour, and makes whoever opens it the owner of the first account. Enter the same email address again, or the notes stay with the old one. |
| They forgot the **passphrase** | **I forgot my passphrase** in the app, with the recovery key. |
| They lost the passphrase **and** the recovery key | `delete-vault ana@example.com` deletes all their notes for good, so that they can start again. |

## Questions to an AI

People can ask questions about their own notes. Each person chooses who answers, and gives their own key: Anthropic, OpenAI, another service with the same API, or a model on their own device. **Their browser asks that service itself.** This server sees no question, no note, and no key, and it pays for nothing. A note goes to a service in the cloud only after its owner has allowed that for the note.

`AI_ORIGINS` in `.env` lists the addresses that the pages may reach, with spaces between them. After a change, run `docker compose up --detach --wait`.

- **To turn it off**, set `AI_ORIGINS=` with nothing behind it.
- **To allow another service**, write the whole list with its address: `AI_ORIGINS=https://api.anthropic.com https://api.openai.com http://localhost:* http://127.0.0.1:* https://ai.example.com`. The service also has to allow requests from pages of your domain (CORS). Never add `*` alone or `https://*`: injected code could then send notes anywhere.
- **A model on somebody's own device** has to allow the page. For [Ollama](https://ollama.com), set `OLLAMA_ORIGINS=https://<your domain>` there and start it again. The browser may ask whether the page may reach the device. Safari may refuse such an address on a page with HTTPS ([bug 171934](https://bugs.webkit.org/show_bug.cgi?id=171934)); use Chrome, Edge, or Firefox then.

## Update

Run the commands of step 1 under [Install](#install) again. The script finds the installation, makes a backup, replaces the files that come with a release, and restarts. Passwords, settings, data and backups stay. It changes nothing if the backup fails, if you changed one of those files, or if what runs is newer.

**This also moves a clone to the ready-made version.** It stays in its folder, `deploy/grimoire`, and is updated with the script from then on, not with `git pull`.

An older version may not work with the database after an update. So to go back, run the commands in the file `GO_BACK.txt` that the script names at the end, in `.previous/`. They also restore the backup from before the update, and what was entered since is then missing. See [After a restore](#after-a-restore).

## Build it yourself

For code of your own, or a version that has no release yet. The build needs about 4 GB of memory and 15 GB of disk, and takes several minutes the first time.

```bash
git clone https://github.com/FractalFable/realm.git && cd realm/deploy/grimoire
./init.sh                                       # creates .env and secrets/
# set DOMAIN in .env, then:
docker compose up --detach --build --wait
```

Then go on with step 2 under [Install](#install). The command there shows the link.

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
docker compose stop grimoire_server
docker compose run --rm backup restore grimoire-2026-01-31T040000Z.dump
git checkout <the commit from before, which git reflog lists>
docker compose up --detach --build --wait
```

Then see [After a restore](#after-a-restore), and run `git switch develop` before the next update.

## Backups

- Every day a dump goes to `BACKUP_DIR`. Files older than `BACKUP_KEEP_DAYS` are deleted, but only after a new backup succeeds, and never the newest ones, as many as that number. `docker compose ps` marks `backup` as unhealthy when the newest daily backup is more than 26 hours old.
- **Copy the backup folder to another machine every day**, for example with `rclone` or `restic`. A backup on the same disk does not survive losing the server.
- Notes are encrypted in them, but email addresses and password hashes are not, so keep the copies private.
- They hold the whole database. Keep a copy of `.env` too, and of `compose.override.yaml` if you made one. `secrets/` needs none.

## Restore on the same server

Use the name of a file in `BACKUP_DIR`:

```bash
docker compose stop grimoire_server
docker compose run --rm backup restore grimoire-2026-01-31T040000Z.dump
docker compose up --detach --wait
```

This replaces everything in the database. What is there now is saved first as `before-restore-….dump`. If the database is too damaged for that, add `--discard` after the file name. Then see [After a restore](#after-a-restore).

## Restore on a new server

You need the backup file, and `.env` and `compose.override.yaml` if you have them. A backup from an older version is fine, but the new server must not get an older version than the one that made the backup. If you built it yourself from code that is newer than the newest release, build it again here.

1. Install Docker, and point the domain's DNS at the new server. Download `grimoire-<version>.tar.gz` of the newest release from the [releases](https://github.com/FractalFable/realm/releases), and unpack it: `mkdir ~/grimoire && tar -xzf grimoire-*.tar.gz -C ~/grimoire --strip-components 1`. (Or clone the repository, as under [Build it yourself](#build-it-yourself), and add `--build` in step 4.)
2. Put `.env` and `compose.override.yaml` in that folder, go on there, and run `./init.sh`. Without your old `.env`, set `DOMAIN` and the rest again now.
3. Put the backup file in `BACKUP_DIR`: `mkdir -p backups`, then copy it there.
4. Restore it, and start everything.
   ```bash
   docker compose run --rm backup restore grimoire-2026-01-31T040000Z.dump
   docker compose up --detach --wait
   ```

## After a restore

- Everybody signs in with the email, the password, and the passphrase from the time of the backup. Passwords, passphrases, and recovery keys that were changed later are the old ones again.
- What was written after the backup is missing, and notes that were deleted since then are back.
- Accounts that were added since then are gone: `invite` them again. If the backup is from before the first account, the server's log has a new link for it, as under [Install](#install).
- **Links that were unused at the time of the backup work again** until they are too old, even if somebody has used them since. If the backup is less than a day old, run `reset-password` for everybody who had such a link: it ends the old one.
- A device that has the notes open may still show newer text. Copy that out before you load the page again.

## Problems

- **"Cannot read IPv6 setup"**: set `IPV6=false` in `.env`.
- **Boxes instead of emoji or non-European letters**: they turn into the right characters once their font has loaded, from your server and never from Google. If they stay, look for `/fonts/` in the browser's network list. The text itself is kept.
- **Reading and writing without a connection**: a browser that has opened the notes once keeps the app and an encrypted copy of the notes. Offline, they open with the passphrase, and changes are sent later. Deleting a note, a new passphrase, and signing out need the server. **On a device that is not yours, sign out**: that deletes the copy.
- **Logs**: `docker compose logs --tail 100 <service> | grep -v /setup/`.
- `docker compose down` keeps the database. **`docker compose down --volumes` deletes it**, but not `BACKUP_DIR`.

## Changing this folder

Everything under `deploy/` is Tier 4 (see [Code Review Policy](../../docs/REVIEW_POLICY.md)). [`./scripts/test_deploy_grimoire.sh`](../../scripts/test_deploy_grimoire.sh) installs everything, writes notes in a real browser, and restores a backup on the same server and on a new one; CI runs it when this folder or the code that keeps the notes changes. It uses ports 80 and 443 and refuses to run where Grimoire is installed.
