# Builds Tavern's server and both web apps from this repository.
FROM debian:trixie-slim AS build
RUN apt-get update \
  && apt-get install --yes --no-install-recommends brotli ca-certificates curl git unzip \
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
RUN mkdir /out && cd apps/tavern_server \
  && dart compile exe bin/tavern_server.dart -o /out/tavern_server
# Whoever passes these images on has to pass on the licenses of what is in them.
# The web apps bring their own list.
RUN for file in /realm/LICENSE /flutter/bin/cache/dart-sdk/LICENSE /root/.pub-cache/hosted/pub.dev/*/LICENSE; do \
    printf '\n==== %s ====\n\n' "$(basename "$(dirname "$file")")" && cat "$file" || exit 1; \
  done > /out/LICENSES
# Everything comes from this server, as the Caddyfile demands: no CDN.
RUN for app in guest staff; do \
    base=/; if [ "$app" = staff ]; then base=/staff/; fi; \
    (cd "apps/tavern_$app" && flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --base-href "$base") || exit 1; \
    find "apps/tavern_$app/build/web" \( -name '*.symbols' -o -name '*.map' \) -delete; \
  done
# Guests load these on the venue's Wi-Fi or a weak signal. This makes them a
# quarter smaller than what Caddy packs while somebody waits.
RUN find apps/tavern_*/build/web -type f -size +1k \
  \( -name '*.js' -o -name '*.wasm' -o -name '*.json' -o -name '*.ttf' -o -name '*.otf' -o -name '*.bin' -o -name '*.frag' -o -name NOTICES \) \
  -exec brotli --best --keep {} +

FROM debian:trixie-slim AS server
COPY --from=build /out/tavern_server /app/bin/tavern_server
COPY --from=build --chmod=644 /out/LICENSES /app/LICENSES
COPY --chmod=755 apps/tavern_server/migrations /app/migrations
COPY --chmod=755 packages/realm_auth/migrations /app/auth_migrations
ENV HOST=0.0.0.0 PORT=8080 MIGRATIONS_DIR=/app/migrations AUTH_MIGRATIONS_DIR=/app/auth_migrations
USER 10001:10001
ENTRYPOINT ["/app/bin/tavern_server"]

FROM caddy:2-alpine AS caddy
COPY --from=build /realm/apps/tavern_guest/build/web /srv/guest
COPY --from=build /realm/apps/tavern_staff/build/web /srv/staff
COPY deploy/tavern/Caddyfile /etc/caddy/Caddyfile
# A mistake in it should stop the build, not the website.
RUN DOMAIN=example.com caddy validate --config /etc/caddy/Caddyfile
