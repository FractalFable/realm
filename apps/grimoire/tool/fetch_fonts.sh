#!/usr/bin/env bash
# Puts the fonts for emoji, symbols, and other scripts into web/fonts, so that
# the app loads them from its own server and never from Google. The installed
# Flutter lists which files it asks for, so they always fit together. About
# 40 MB; a browser loads only those that a note needs. Without them, the app
# works, but shows boxes for such text.
#
#   apps/grimoire/tool/fetch_fonts.sh    Run it before `flutter build web`.
set -euo pipefail
cd "$(dirname "$0")/../web/fonts"

flutter="$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")"
list="$flutter/bin/cache/flutter_web_sdk/lib/_engine/engine/font_fallback_data.dart"
[[ -e "$list" ]] || { echo "FONTS_FAILED: no $list; run 'flutter precache --web' first" >&2; exit 1; }
fonts="$(grep -oE "'[a-z0-9]+/v[0-9]+/[A-Za-z0-9_.-]+\.(woff2|ttf|otf)'" "$list" | tr -d "'" | sort -u)"
# Without this, a new way to write the list would only show as boxes again.
grep -q '^notocoloremoji/' <<< "$fonts" || { echo "FONTS_FAILED: no emoji in $list" >&2; exit 1; }

missing="$(while read -r font; do [[ -s "$font" ]] || echo "$font"; done <<< "$fonts")"
if [[ -n "$missing" ]]; then
  # Into another folder first, so that a font is there only once it is complete.
  part="$(mktemp --directory)"
  trap 'rm -rf "$part"' EXIT
  while read -r font; do
    printf 'url = "https://fonts.gstatic.com/s/%s"\noutput = "%s/%s"\n' "$font" "$part" "$font"
  done <<< "$missing" | curl --config - --fail --fail-early --silent --show-error --create-dirs \
    --retry 5 --parallel --parallel-max 16
  chmod -R a+rX "$part"
  cp -R "$part"/. .
fi
echo "FONTS_OK: $(wc -l <<< "$fonts") fonts"
