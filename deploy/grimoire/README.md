# Deploying Grimoire

One server runs Grimoire for a person, a family, or a small team: Caddy (HTTPS, the web app from `apps/grimoire` at `/`, and `/api/`), `grimoire_server`, Postgres 16, and a daily backup. Run every command in this folder, `deploy/grimoire`.

Notes are encrypted in the browser before they are sent. The server, its owner, and its backups never see a title, a text, or a passphrase. So **nobody can open the notes of someone who lost both the passphrase and the recovery key**.

## Install

You need a Linux server with Docker 27 or newer, about 4 GB of memory for the build (2 GB is enough to run it), ports 80 and 443 open, and a domain whose DNS points at the server.

1. Clone the repository and run `./init.sh`. It creates `.env` (from [`.env.example`](.env.example)) and random passwords in `secrets/`. Neither is ever committed.
2. Set `DOMAIN` in `.env`, and `GRIMOIRE_NAME` and `GRIMOIRE_COLOR` if you like.
3. `docker compose up --detach --build --wait`. The first build takes several minutes. Caddy gets the HTTPS certificate by itself.
4. Create the first account. The link works once, within an hour, and whoever opens it gets that account, so do not share it:
   ```bash
   docker compose logs grimoire_server | grep -o 'https://.*/setup/.*' | tail -1
   docker compose restart grimoire_server   # if it has expired; then look again
   ```
   The app then asks for a passphrase and shows a recovery key. Keep that key on paper or in a password manager.
5. `docker compose exec backup sh /backup.sh now`, because the first daily backup ran before there was anything to keep.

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

## Update

```bash
docker compose exec backup sh /backup.sh now
git pull
docker compose build --pull
docker compose pull postgres
docker compose up --detach --wait --force-recreate
```

The server changes its database by itself when it starts. An older version may not work with the database any more, so to go back, also restore the backup from before the update:

```bash
docker compose stop grimoire_server
docker compose run --rm backup restore grimoire-2026-01-31T040000Z.dump
git checkout <the commit from before, which git reflog lists>
docker compose up --detach --build --wait
```

Then see [After a restore](#after-a-restore). Run `git switch develop` before the next update.

## Backups

- Every day a dump goes to `BACKUP_DIR`. Files older than `BACKUP_KEEP_DAYS` are deleted, but only after a new backup succeeds, and never the newest ones, as many as that number. `docker compose ps` marks `backup` as unhealthy when the newest daily backup is more than 26 hours old.
- **Copy the backup folder to another machine every day**, for example with `rclone` or `restic`. A backup on the same disk does not survive losing the server.
- Notes are encrypted in them, but email addresses and password hashes are not, so keep the copies private.
- They hold the whole database. Keep a copy of `.env` too. `secrets/` needs none.

## Restore on the same server

Use the name of a file in `BACKUP_DIR`:

```bash
docker compose stop grimoire_server
docker compose run --rm backup restore grimoire-2026-01-31T040000Z.dump
docker compose up --detach --wait
```

This replaces everything in the database. What is there now is saved first as `before-restore-….dump`. If the database is too damaged for that, add `--discard` after the file name. Then see [After a restore](#after-a-restore).

## Restore on a new server

You need the backup file, and `.env` if you have it. A backup from an older version is fine.

1. Install Docker, point the domain's DNS at the new server, and clone the repository, as under [Install](#install).
2. Put `.env` in this folder, `deploy/grimoire`, and run `./init.sh`. Without your old `.env`, set `DOMAIN` and the rest again now.
3. Put the backup file in `BACKUP_DIR`: `mkdir -p backups`, then copy it there.
4. Restore it, and start everything. The first build takes several minutes.
   ```bash
   docker compose run --rm backup restore grimoire-2026-01-31T040000Z.dump
   docker compose up --detach --build --wait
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
- **Logs**: `docker compose logs --tail 100 <service> | grep -v /setup/`.
- `docker compose down` keeps the database. **`docker compose down --volumes` deletes it**, but not `BACKUP_DIR`.

## Changing this folder

Everything under `deploy/` is Tier 4 (see [Code Review Policy](../../docs/REVIEW_POLICY.md)). [`./scripts/test_deploy_grimoire.sh`](../../scripts/test_deploy_grimoire.sh) installs everything, writes notes in a real browser, and restores a backup on the same server and on a new one; CI runs it when this folder or the code that keeps the notes changes. It uses ports 80 and 443 and refuses to run where Grimoire is installed.
