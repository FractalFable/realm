# Builds Grimoire's server and web app from this repository.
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
COPY pubspec.yaml pubspec.lock ./
COPY packages packages
COPY apps apps
RUN flutter pub get --enforce-lockfile
RUN mkdir /out && cd apps/grimoire_server \
  && dart compile exe bin/grimoire_server.dart -o /out/grimoire_server
# Everything comes from this server, as the Caddyfile demands: no CDN.
RUN (cd apps/grimoire && flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --base-href /) \
  && find apps/grimoire/build/web \( -name '*.symbols' -o -name '*.map' \) -delete

FROM debian:trixie-slim AS server
COPY --from=build /out/grimoire_server /app/bin/grimoire_server
COPY --chmod=755 apps/grimoire_server/migrations /app/migrations
COPY --chmod=755 packages/realm_auth/migrations /app/auth_migrations
ENV HOST=0.0.0.0 PORT=8080 MIGRATIONS_DIR=/app/migrations AUTH_MIGRATIONS_DIR=/app/auth_migrations
USER 10001:10001
ENTRYPOINT ["/app/bin/grimoire_server"]

FROM caddy:2-alpine AS caddy
COPY --from=build /realm/apps/grimoire/build/web /srv/grimoire
COPY deploy/grimoire/Caddyfile /etc/caddy/Caddyfile
# A mistake in it should stop the build, not the website.
RUN DOMAIN=example.com caddy validate --config /etc/caddy/Caddyfile
