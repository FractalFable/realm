# Deploying Corsair

One server runs a self-hosted Corsair instance: Caddy (HTTPS, the Flutter Web app from `apps/corsair` at `/`, and the reverse proxy for `/api/` including WebSockets), `corsair_server` (`apps/corsair_server`), Postgres 16, and a daily backup. Run every command in this folder, `deploy/corsair`.

## Install

You need a Linux server with Docker 27 or newer, about 4 GB of memory for the build (2 GB is enough to run it), ports 80 and 443 open, and a domain whose DNS points at the server.

1. Clone the repository and run `./init.sh`. It creates `.env` (from [`.env.example`](.env.example)), `branding/`, and random passwords and keys in `secrets/`. Neither `.env` nor `secrets/` is ever committed. Copy `secrets/realm_master_key` to a safe place that is not where the backups go: it encrypts server-side secrets (see [Config, Branding & BYOK Secrets](../../docs/CONFIG_AND_SECRETS.md)), and without it a restored backup cannot read them.
2. Set `DOMAIN` in `.env`, and optionally adjust `CORSAIR_REGISTRATION_MODE` or `CORSAIR_CARD_PACK_URL`.
3. `docker compose up --detach --build --wait`. The first build takes several minutes. Caddy obtains the HTTPS certificate automatically.
4. `docker compose exec backup sh /backup.sh now`, because the first daily backup runs before players have created accounts, decks, or matches.

Players open `https://<DOMAIN>/`. All REST API calls and real-time match WebSockets (`/api/v1/ws` and `/api/v1/matches/*/ws`) go through `https://<DOMAIN>/api/` and `wss://<DOMAIN>/api/`.

## Configuration

Settings live in `.env` (non-secret) and `secrets/` (mounted into containers under `/run/secrets/` via [`compose.yaml`](compose.yaml)):

- **`CORSAIR_REGISTRATION_MODE`**: `open` (default) allows public player sign-ups; `inviteOnly` restricts registration to operator-issued invite codes.
- **`CORSAIR_CARD_PACK_URL`**: optional HTTPS URL to an operator-configured external card catalog manifest JSON. Leave empty to serve the built-in neutral starter card pack.
- **External card artwork CDN & CSP**: by default, [`Caddyfile`](Caddyfile) enforces a strict `Content-Security-Policy` that allows only same-origin resources (`'self'`) and same-origin WebSockets (`wss://{$DOMAIN}`). You have two ways to serve custom card artwork or branding:
  1. **Self-hosted (recommended, no CSP change)**: place files in `branding/`, run `chmod -R a+rX branding`, and point your pack's `imageBaseUrl` or logo at `https://<DOMAIN>/branding/`.
  2. **External artwork host**: if `CORSAIR_CARD_PACK_URL` references card images on a separate HTTPS CDN (for example `https://cards.example.com`), append that exact origin to `img-src` in [`Caddyfile`](Caddyfile):
     ```caddyfile
     img-src 'self' data: blob: https://cards.example.com;
     ```
     Never use `*` in `img-src`. Rebuild and reload Caddy after editing [`Caddyfile`](Caddyfile):
     ```bash
     docker compose up --detach --build caddy
     ```

## Update

```bash
docker compose exec backup sh /backup.sh now
git pull
docker compose build --pull
docker compose pull postgres
docker compose up --detach --wait --force-recreate
```

The server applies database migrations automatically on startup. To roll back to an older version after a migration, also restore the backup taken before the update.

## Backups

- Every day a custom-format dump goes to `BACKUP_DIR`. Files older than `BACKUP_KEEP_DAYS` are deleted only after a new backup succeeds. `docker compose ps` marks `backup` as unhealthy when the newest daily backup is more than 26 hours old.
- **Copy the backup folder to another machine every day**, for example with `rclone` or `restic`. A backup on the same disk does not survive losing the server.
- Backup dumps hold user accounts, password hashes, decks, and match replays unencrypted. Keep off-host copies private.
- `.env`, `secrets/`, and `branding/` are not included in database dumps. On a new server, run `./init.sh`, then restore your copies of `secrets/realm_master_key` and `branding/`.

Restore a backup on this server or a new one (copy the dump into `BACKUP_DIR` first):

```bash
docker compose stop corsair_server
docker compose run --rm backup restore corsair-2026-01-31T040000Z.dump
docker compose start corsair_server
```

This replaces everything in the database. Existing data is saved first as `before-restore-….dump`. If the database is too damaged for that, pass `--discard` after the file name.

## Problems

- **"Cannot read IPv6 setup"**: set `IPV6=false` in `.env`.
- **Card artwork fails to load**: the browser's console will report a CSP `img-src` violation if your card pack uses an external host not listed in [`Caddyfile`](Caddyfile). Add the host as described under Configuration and rebuild `caddy`.
- **Match WebSockets fail to connect**: verify that any upstream CDN or firewall passes HTTP/1.1 `Upgrade: websocket` headers to `/api/v1/ws` and `/api/v1/matches/*/ws`, and that `DOMAIN` in `.env` matches the hostname players open in the browser.
- **Logs**: `docker compose logs --tail 100 <service>`.
- `docker compose down` keeps database data. **`docker compose down --volumes` deletes the database**, but not `BACKUP_DIR`.

## Changing this folder

Everything under `deploy/` is Tier 4 (see [Code Review Policy](../../docs/REVIEW_POLICY.md)). Validate changes with `docker compose config` and `caddy validate` before shipping.
