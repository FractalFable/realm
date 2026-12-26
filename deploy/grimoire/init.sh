#!/bin/sh
# Prepares a new server: creates .env and random passwords.
#
#   ./init.sh
set -eu
cd "$(dirname "$0")"

if [ -e secrets ]; then
  echo "secrets/ is already there. A database keeps the passwords it was created with, so nothing was changed." >&2
  exit 1
fi

# It goes into a container that runs as another user.
chmod a+r create-database.sh

random() { head -c 32 /dev/urandom | od -An -v -tx1 | tr -d ' \n'; }

# Only the owner can open the folder. The files in it are readable, because the
# server runs as another user inside its container.
mkdir -m 700 secrets
password="$(random)"
random > secrets/postgres_password
printf '%s' "$password" > secrets/grimoire_password
printf 'postgres://grimoire:%s@postgres/grimoire?sslmode=disable' "$password" > secrets/database_url
chmod 644 secrets/*

[ -e .env ] || cp .env.example .env
echo "secrets/ and .env are ready. Check DOMAIN in .env."
