#!/bin/sh
# Gets the app for Windows, for Caddy to give to players. Runs in the `windows_app`
# service of compose.yaml.
#
# SOURCE has index.txt, with a line for each version, the newest first: its number,
# its file, and the SHA-256 of that. The number is when its commit was made, and
# /windows_app_newest has that of this server. Newer apps could need a newer server.
#
# /srv/windows/current leads to the version that players get. It changes at once,
# and only to a complete one. The apps check the signature by themselves.
set -eu
cd /srv/windows

is_number() { case "$1" in '' | *[!0-9]*) return 1 ;; esac; }

# Prints the file and the SHA-256 of the newest version that fits.
choose() {
  while read -r number file sum; do
    is_number "$number" || continue
    if [ -z "$newest" ] || [ "$number" -le "$newest" ]; then
      echo "$file $sum"
      return
    fi
  done < .index
}

# One chain, because `set -e` does nothing in a function whose result is checked.
update() {
  wget -q -T 30 -O .index "$SOURCE/index.txt" || return 1
  chosen="$(choose)"
  file="${chosen% *}"
  sum="${chosen#* }"
  # A name, and not a path to somewhere else.
  case "$file" in
    '') echo "$SOURCE has no app for Windows that fits this server: they are all newer. Update the server."; return ;;
    *[!a-z0-9.-]* | .*) echo "This is no file name: $file" >&2; return 1 ;;
  esac
  # Another domain makes another file.
  name="$(echo "$sum $DOMAIN" | sha256sum | cut -d' ' -f1)"
  [ "$(readlink current || true)" != "$name" ] || return 0
  rm -rf .next .file
  wget -q -T 30 -O .file "$SOURCE/$file" \
    && echo "$sum  .file" | sha256sum -c -s \
    && mkdir .next && tar -xzf .file -C .next && rm .file \
    && [ -s .next/update.json ] && [ -s .next/Corsair.exe ] \
    && echo "server=https://$DOMAIN" >> .next/Corsair.exe \
    && chmod -R a+rX .next && touch .next && rm -rf "./$name" && mv .next "$name" \
    && ln -sfn "$name" .link && mv -fT .link current || return 1
  # Not the one before: somebody may be getting it.
  ls -t | grep -E '^[0-9a-f]{64}$' | grep -v "$name" | tail -n +2 | while read -r old; do rm -rf "./$old"; done
  echo "Players get $file."
}

if [ -z "$SOURCE" ]; then
  echo "CORSAIR_WINDOWS_APP_URL is empty, so there is no app for Windows."
  rm -f current
  exec sleep infinity
fi
newest="$(cat /windows_app_newest)"
is_number "$newest" || newest=
while true; do
  update || echo "The app for Windows could not be updated. The next try is in 10 minutes." >&2
  sleep 600
done
