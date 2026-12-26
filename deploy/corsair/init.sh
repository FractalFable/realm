#!/bin/sh
# Prepares a new server: creates .env and random passwords and keys.
#
#   ./init.sh [<copy of realm_master_key>]
#
# With the key of an earlier server, a backup from there can be restored here.
set -eu
master_key=
if [ $# -gt 0 ]; then
  master_key="$(cat "$1")"
  if [ "${#master_key}" -lt 44 ]; then
    echo "There is no master key in $1." >&2
    exit 1
  fi
fi
cd "$(dirname "$0")"

if [ -e secrets ]; then
  echo "secrets/ is already there. A database keeps the passwords it was created with, so nothing was changed." >&2
  exit 1
fi

# Its folder goes into a container that runs as another user, as does the script.
mkdir -p branding
chmod -R a+rX branding
chmod a+r create-database.sh

random() { head -c 32 /dev/urandom | od -An -v -tx1 | tr -d ' \n'; }

# Only the owner can open the folder. The files in it are readable, because the
# server runs as another user inside its container.
mkdir -m 700 secrets
password="$(random)"
random > secrets/postgres_password
[ -n "$master_key" ] || master_key="$(head -c 32 /dev/urandom | base64)"
printf '%s\n' "$master_key" > secrets/realm_master_key
printf '%s' "$password" > secrets/corsair_password
printf 'postgres://corsair:%s@postgres/corsair?sslmode=disable' "$password" > secrets/database_url
chmod 644 secrets/*

[ -e .env ] || cp .env.example .env
echo "secrets/ and .env are ready. Check DOMAIN in .env."
