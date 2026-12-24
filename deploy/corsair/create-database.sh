#!/bin/sh
# Postgres runs this once, when it has no data yet. Corsair gets its own user, so
# that a flaw in the server never gives anyone the rights of the superuser.
set -eu
psql -v ON_ERROR_STOP=1 --username postgres <<'SQL'
\set password `cat /run/secrets/corsair_password`
CREATE ROLE corsair LOGIN PASSWORD :'password';
CREATE DATABASE corsair OWNER corsair;
SQL
