# Builds Corsair's server and web app from this repository.
FROM debian:trixie-slim AS build
RUN apt-get update \
  && apt-get install --yes --no-install-recommends ca-certificates curl git unzip \
  && rm -rf /var/lib/apt/lists/*
WORKDIR /realm
COPY .flutter-version .
RUN git clone --quiet --depth 1 --branch "$(cat .flutter-version)" https://github.com/flutter/flutter.git /flutter \
  && /flutter/bin/flutter --disable-analytics \
  && /flutter/bin/flutter precache --web --no-android --no-ios
ENV PATH="/flutter/bin:$PATH"
COPY LICENSE pubspec.yaml pubspec.lock ./
COPY packages packages
COPY apps apps
RUN flutter pub get --enforce-lockfile
RUN mkdir /out && cd apps/corsair_server \
  && dart compile exe bin/corsair_server.dart -o /out/corsair_server
# Whoever passes these images on has to pass on the licenses of what is in them.
# The web apps bring their own list.
RUN for file in /realm/LICENSE /flutter/bin/cache/dart-sdk/LICENSE /root/.pub-cache/hosted/pub.dev/*/LICENSE; do \
    printf '\n==== %s ====\n\n' "$(basename "$(dirname "$file")")" && cat "$file" || exit 1; \
  done > /out/LICENSES
# Everything comes from this server, as the Caddyfile demands: no CDN. The list of
# hashes tells web/offline_worker.js what to keep on a device.
# The app shows which version it is, and the logs of matches say it. The build looks
# that up in Git (packages/realm_build_version), so nobody has to pass it along.
# CORSAIR_BUILD replaces it. The pattern also fits a folder without Git, where the
# app has no version. Git's list of files is made here, because it changes too often.
RUN git config --global core.autocrlf input && git config --global core.fileMode false
COPY .gi[t] .git
# Players of this server get no Windows app that is newer than this (windows_app.sh).
RUN TZ=UTC git show --no-patch --date=format-local:%Y%m%d%H%M%S --format=%cd HEAD > /out/windows_app_newest || true
RUN git read-tree HEAD || { echo "No version: Git does not know this folder."; rm -rf .git; }
ARG CORSAIR_BUILD=""
RUN (cd apps/corsair && flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --web-content-hash --base-href / "--dart-define=CORSAIR_BUILD=$CORSAIR_BUILD") \
  && find apps/corsair/build/web \( -name '*.symbols' -o -name '*.map' \) -delete

FROM debian:trixie-slim AS server
COPY --from=build /out/corsair_server /app/bin/corsair_server
COPY --from=build --chmod=644 /out/LICENSES /app/LICENSES
COPY --chmod=755 apps/corsair_server/migrations /app/migrations
COPY --chmod=755 packages/realm_auth/migrations /app/auth_migrations
ENV HOST=0.0.0.0 PORT=8080 MIGRATIONS_DIR=/app/migrations AUTH_MIGRATIONS_DIR=/app/auth_migrations
USER 10001:10001
ENTRYPOINT ["/app/bin/corsair_server"]

FROM caddy:2-alpine AS caddy
COPY --from=build /realm/apps/corsair/build/web /srv/corsair
COPY --from=build --chmod=644 /out/windows_app_newest /windows_app_newest
COPY --chmod=644 deploy/corsair/windows_app.sh /windows_app.sh
COPY deploy/corsair/Caddyfile /etc/caddy/Caddyfile
# A mistake in it should stop the build, not the website.
RUN DOMAIN=example.com caddy validate --config /etc/caddy/Caddyfile
