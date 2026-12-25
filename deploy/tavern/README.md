# Deploying Tavern

One server runs one venue: Caddy (HTTPS and the web apps), `tavern_server`, Postgres 16, and a daily backup. Run every command in this folder, `deploy/tavern`. What the owner does after that, from the menu to the till, is in the [setup guide](../../docs/apps/TAVERN_SETUP_GUIDE.md).

## Install

You need a Linux server with Docker 27 or newer, about 4 GB of memory for the build (2 GB is enough to run it), ports 80 and 443 open, and a domain whose DNS points at the server.

1. Clone the repository and run `./init.sh`. It creates `.env`, and random passwords and keys in `secrets/`. Neither is ever committed. Copy `secrets/realm_master_key` to a safe place that is not where the backups go: it encrypts the API keys that admins save, and without it a restored backup cannot read them.
2. Set `DOMAIN` in `.env`. The other settings are explained there.
3. `docker compose up --detach --build --wait`. The first build takes several minutes. Caddy gets the HTTPS certificate by itself.
4. `docker compose logs tavern_server` shows a link that works once, for an hour. Open it to create the admin account. If it has expired, `docker compose restart tavern_server` prints a new one.
5. Admins set the venue's name, color and logo in the staff app, under Settings, Branding, best after the next step: importing a venue replaces its name, color and opening hours. To bring a logo with the file of the next step instead, put it in `branding/`, run `chmod -R a+rX branding`, and use `https://<DOMAIN>/branding/logo.png` as its `logoUrl`. The security policy blocks pictures from other websites.
6. Load the venue and its menu from a folder with your own `venue.json` and `menu.json` ([examples](../../apps/tavern_server/example) to copy), or enter the menu in the staff app. The server runs as another user, so it must be able to read the folder (`chmod -R a+rX /path/to/files`):
   ```bash
   docker compose run --rm --volume /path/to/files:/import:ro tavern_server import-venue /import/venue.json
   docker compose run --rm --volume /path/to/files:/import:ro tavern_server import-menu /import/menu.json
   ```
7. `docker compose exec backup sh /backup.sh now`, because the first daily backup was made before there was anything in the database.

Guests open `https://<DOMAIN>/`, and staff open `https://<DOMAIN>/staff/`.

## Change a setting

Edit `.env`, then run `docker compose up --detach --wait`. It restarts only what the change affects, and orders and sign-ins stay. A wrong value keeps the server from starting: `docker compose logs --tail 5 tavern_server` says which one.

## Update

```bash
docker compose exec backup sh /backup.sh now
git pull
docker compose build --pull
docker compose pull postgres
docker compose up --detach --wait --force-recreate
```

The server changes the database by itself when it starts. To go back to an older version after that, also restore the backup from before the update.

If `.env` still says `ONLINE_ORDERING=false` from an older installation, set it to `true` to let guests order.

## Backups

- Every day a file goes to `BACKUP_DIR`. Files older than `BACKUP_KEEP_DAYS` are deleted, but only after a new backup has worked. `docker compose ps` shows `backup` as unhealthy when the newest daily backup is more than 26 hours old, and admins see the time of the last one in the staff app.
- **Copy the folder to another machine every day**, for example with `rclone` or `restic`. A backup on the same disk does not survive losing the server.
- The files hold staff emails, password hashes, and orders, unencrypted. Keep the copies private.
- `.env`, `secrets/` and `branding/` are not in them. For a new server, run `init.sh`, then put back your copies of `secrets/realm_master_key` and `branding/`.

Restore one, on this server or a new one (copy the file into `BACKUP_DIR` first):

```bash
docker compose stop tavern_server
docker compose run --rm backup restore tavern-2026-01-31T040000Z.dump
docker compose start tavern_server
```

This replaces everything in the database. What was there is saved first, as `before-restore-….dump`. If the database is too damaged for that, add `--discard` after the file name.

## Problems

- **Every admin is locked out**: `docker compose exec tavern_server /app/bin/tavern_server reset-admin` prints a new link.
- **"Cannot read IPv6 setup"**: set `IPV6=false` in `.env`.
- **Boxes instead of emoji or non-European letters**: the apps bring only the font Roboto and load nothing from Google.
- **No notifications on staff phones**: each person turns them on under Settings, on each device. iPhones and iPads need the app on the Home Screen first. The server has to reach `fcm.googleapis.com`, `*.push.services.mozilla.com`, `*.push.apple.com` and `*.notify.windows.com` over HTTPS; its log says when one refuses.
- **Logs**: `docker compose logs --tail 100 <service>`.
- `docker compose down` keeps the data. **`down --volumes` deletes the database**, but not the backups.

## Changing this folder

It is Tier 4. `./scripts/test_deploy.sh` installs everything, orders in a real browser, and restores a backup; CI runs it when this folder changes. It uses ports 80 and 443 and refuses to run where Tavern is installed.
