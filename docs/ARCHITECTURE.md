# Architecture Decisions

*Status: Accepted direction, details Proposed (2026-11-22). Ecosystem versions verified on that date.*

Realm is built and maintained mostly by AI agents, and few humans will read the code. Every decision here favors what makes agents reliable: **strict types, plain Dart 3.14 primary constructors and sealed classes (no code generation), small packages with one job, one obvious way to do each thing, fast deterministic tests, and a `CLAUDE.md` in every package.** A second goal is **no framework lock-in**: every layer is plain Dart, plain SQL, or a standard container, so any piece can be swapped without a rewrite.

Decisions already made elsewhere still hold: three-layer config and BYOK ([Config & Secrets](CONFIG_AND_SECRETS.md)), pub workspaces and `realm_lints` ([Monorepo](MONOREPO.md)), risk tiers ([Review Policy](REVIEW_POLICY.md)), A2UI isolation ([A2UI](A2UI.md)).

**Realm is a multi-app monorepo.** Each app lives under its own name, and apps share building blocks through app-neutral `realm_*` packages:
- **Tavern** ([Tavern Architecture](apps/TAVERN.md)): open-source pub and restaurant management (staff dashboard, guest ordering, server, optional A2UI copilot/discovery). Every Tavern-specific decision below is marked as such.
- **Grimoire** ([Grimoire Architecture](apps/GRIMOIRE.md)): multi-platform (iOS, Android, macOS, Web), local-first, end-to-end encrypted interactive notes with bi-directional links, sandboxed web embeds, QuickJS/Web Worker scripts, local hybrid RAG, and A2UI (`apps/grimoire`, `apps/grimoire_server`, `packages/grimoire_core`, app-neutral `packages/realm_crypto`).
- More apps may follow. A building block goes into a `realm_*` package once it is not specific to one app; until then it stays inside that app's packages (§4).

**Read only the section your task needs.** §1 is the summary; §4 covers app versus shared packages; §12 covers Tavern's sign-in, payments, tables, bills, and languages, including what is still open.

## 1. Decision Summary

| # | Area | Decision | Rejected |
| :--- | :--- | :--- | :--- |
| D1 | Product scope | Tavern: two web apps (staff dashboard, guest ordering) plus one server; **web only, responsive** (phone, tablet, laptop); **online only**; **one venue per instance** | Store apps, offline ordering, multi-venue |
| D2 | Hosting | **One cheap VPS**, Docker Compose: Caddy + the app's server + Postgres, one domain per app instance | Managed cloud services, Kubernetes, Redis |
| D3 | Backend | **Relic 2** (`relic` router + `relic_native` adapter) in each app's server (`apps/tavern_server`), shared server building blocks in `realm_server_kit`, typed endpoints | Serverpod (locks models, ORM, client, and auth to one framework), shelf (slower, fewer typed APIs), Dart Frog (no release since 2025-11) |
| D4 | Database | **PostgreSQL 16** via `package:postgres` 3.x with plain SQL; numbered SQL migrations applied by the server at startup | SQLite (runner-up), drift (no stable Postgres 2.x), ORMs |
| D5 | Shared DTOs | **`packages/realm_protocol`**: the `Endpoint`, `ApiError`, and `Result` machinery; each app's hand-written pure-Dart immutable DTOs (`fromJson`/`toJson`) and endpoint constants in `<app>_protocol` (`tavern_protocol`, `grimoire_protocol`), shared directly between Dart servers and Flutter clients | Duplicated client/server classes, OpenAPI, codegen |
| D6 | State | **`flutter_bloc` Cubits** with plain Dart 3.14 sealed class states | Riverpod, `ChangeNotifier`, `get_it`, `freezed` |
| D7 | Routing | **`go_router`** with thin hand-written typed route helpers | Untyped string paths scattered across widgets, `go_router_builder`, `auto_route` |
| D8 | Live updates | One **WebSocket** per client of a signed-in staff member; the client refetches on reconnect. Guests ask for their own orders every 15 seconds while one is not done | Polling for staff, a public WebSocket for guests, a message broker |
| D9 | No codegen | **Code generation is frowned upon.** Write plain Dart 3.14 primary constructors, sealed classes, pattern matching, and hand-written `fromJson`/`toJson`/`copyWith`/`==` | `build_runner`, `freezed`, `json_serializable`, `go_router_builder`, `*.g.dart`, `*.freezed.dart`, macros |
| D10 | Packages | Thin apps, one package per feature named `<app>_<feature>`, app-neutral building blocks in `realm_*`, strict import direction (§4) | Feature folders inside each app |
| D11 | BYOK | Existing envelope-encryption design, isolated in `packages/realm_vault` | Secrets mixed into query code |
| D12 | Tests | Pure-Dart unit > Cubit > widget > server-with-Postgres > E2E smoke | Large E2E suites as the main proof |
| D13 | Look | **Our own UI library, `realm_ui`**, shared by all apps: a calm forest theme, own components on `package:flutter/widgets.dart`, the operator's color for the main action. No app or feature package imports Material; only `realm_a2ui` does, for the catalog of `a2ui_flutter` | Material or Cupertino as the look, a UI kit from pub.dev |

## 2. Product Scope and Hosting (D1, D2)

**Tavern apps** (Flutter web, responsive from phone to laptop):

| App | Users | First screens |
| :--- | :--- | :--- |
| `apps/tavern_staff` | Workers and the manager | Live order board, order status changes, menu editing, settings (branding, BYOK keys; manager only) |
| `apps/tavern_guest` | Guests at the venue | Menu, cart, place order, order status |
| `apps/tavern_server` | — | API, WebSocket, migrations, BYOK proxy |

- **Web only.** No App Store or Play Store builds for now. Do not add `dart:io`-only code to apps or UI packages; everything must compile for web. Layouts use breakpoints from `realm_ui` (compact < 600, medium < 1024, expanded >= 1024 logical pixels).
- **Online only.** No local database, no sync queue. If the connection drops, show a clear offline banner and disable ordering until it returns.
- **One venue per instance.** One small business runs one copy. There is one `venue` row; other tables do not carry tenant columns. The BYOK AAD still binds that venue's id, as [Config & Secrets](CONFIG_AND_SECRETS.md) §3 requires. `HostingMode` stays `selfHosted` by default.

**Hosting**: one VPS (about 4 GB RAM to build the images, 2 GB to run them) running [`deploy/tavern/compose.yaml`](../deploy/tavern/README.md) with four containers:

| Container | Role |
| :--- | :--- |
| `caddy` | Automatic HTTPS for the operator's domain; serves the guest web build at `/` and the staff build at `/staff/`; proxies `/api/` (REST and the `/api/v1/ws` WebSocket) to the server |
| `tavern_server` | AOT-compiled Dart server (`dart compile exe`), stateless |
| `postgres` | Postgres 16 with a named volume |
| `backup` | A daily `pg_dump` to a folder on the host, and the `restore` command |

Caddy must fall back to each app's `index.html` for unknown paths under its prefix (`/staff/*` for staff, everything else outside `/api/` for guest), so QR deep links such as `/t/<table-code>` and browser refresh work.

Everything runs on one origin, so apps use the same-origin fallback in `ClientEndpointConfig` and need no `config.json`. The operator supplies only a domain; `init.sh` creates the database passwords and `REALM_MASTER_KEY` ([Config & Secrets](CONFIG_AND_SECRETS.md) §3).

**Content security policy**: the [Caddyfile](../deploy/tavern/Caddyfile) lets pages load and reach only their own origin, and `run_order_e2e.mjs` runs the apps under it. An app that needs something from outside gets it through its server, except in Grimoire: its pages may also ask the language models in the operator's `AI_ORIGINS`, because its server must not see what people ask. Characters that neither the app nor Flutter's Roboto contains (such as emoji) show as boxes instead of loading a font from Google, except in Grimoire, whose server has those fonts too ([`fetch_fonts.sh`](../apps/grimoire/tool/fetch_fonts.sh)). A venue's logo has to be on its server: uploaded in the staff app, or in `branding/`.

**Shared origin means shared browser storage.** Prefix every storage key with the app name (`tavern_staff.`, `tavern_guest.`). Staff session tokens live in an `HttpOnly`, `Secure`, `SameSite=Strict` cookie scoped to `Path=/api/` and set by the server, never in `localStorage`, so nothing the guest app runs can read them.

## 3. Backend: Relic with Typed Endpoints (D3, D5)

**Why Relic**: Relic 2 (2.0.0 on 2026-11-12, locked at 2.1.1) is a standalone, shelf-style server library from the Serverpod team with typed, RFC-compliant headers, a router, middleware, and WebSockets. It is only an HTTP layer, so it brings none of Serverpod's lock-in. Serve with **`relic_native`**, the Relic 2 adapter on a native HTTP server, which answers about five times the requests per second of the pure-Dart `relic_io` adapter in the Relic benchmarks. Both adapters run the same handlers, router, and middleware, so tests call handlers directly and never depend on the adapter. If the native adapter ever fails to build or run in the container, falling back is one call (`app.serve()` instead of `app.serveNative()`). Handlers stay thin, so changing server library later only touches `lib/src/http/`.

**Typed endpoints, defined once.** `realm_protocol` provides the `Endpoint` type; each endpoint is a constant in the app's protocol package (here `tavern_protocol`):

```dart
const placeOrder = Endpoint<PlaceOrderRequest, OrderDto>.post(
  '/api/v1/orders',
  request: PlaceOrderRequest.fromJson,
  response: OrderDto.fromJson,
);
```

- The server registers it with `api.handle(placeOrder, (ctx, req) => ordersService.place(ctx, req))`. The helper decodes, validates, checks auth, encodes, and maps errors.
- Apps call it with `api.call(placeOrder, req)` and get a typed `Result<OrderDto, ApiError>`.
- A changed DTO or path is a compile error on both sides. No agent writes URLs, JSON keys, or status codes by hand.
- Errors are one `ApiError` DTO with an `ApiErrorCode` enum. Expected failures never throw across the wire.

**Module layout** inside the server (`apps/tavern_server/lib/src/<module>/`):
- `endpoints/`: registers the module's endpoints and stays thin (auth check, then call a service).
- `services/`: logic, unit-testable with fake repositories.
- `repositories/`: plain SQL through `package:postgres`, mapping rows to DTOs.

Tavern modules: `bootstrap`, `auth` (Tier 4, built on `realm_auth`), `staff` (accounts and profiles), `venue`, `tables`, `menu`, `orders` (including bills), `live` (WebSocket, built on `realm_server_kit`), `payments` (Tier 4), `integrations` (including `posFiscal`), `assistant`.

**Shared server building blocks** go in `realm_server_kit` (the `api.handle` endpoint helper, the migrator, `ServerSettings` and secret files, `runServerProgram` and `serveUntilStopped` for `bin/`, per-IP rate limiting, the WebSocket hub) and `realm_auth` (accounts, sessions, invites, the setup link, password hashing). Neither knows about any app's domain, so every app server can use them.

`GET /api/v1/bootstrap` keeps its existing path and `realm_core` contract. Provider webhooks get raw-body routes so signatures can be checked.

**Live updates (D8)**: staff clients open `/api/v1/ws` after sign-in; the session cookie (`Path=/api/`) rides on the upgrade request, and the server rejects any upgrade whose `Origin` is not the instance's own origin. After an order transaction commits, the `orders` service publishes a typed `LiveEvent` (envelope from `realm_protocol`, Tavern event types from `tavern_protocol`) to connected clients. Events are hints; after any reconnect the client refetches the current state, so a missed event can never leave the board wrong. Guests have no WebSocket: their app asks for its own orders every 15 seconds until all are done, so the server needs no public socket. The guest app makes an unguessable order token (128 random bits) and sends it with the order, so that a retry after a lost answer never orders twice; the server keeps only its hash. The app uses it to read that order's status, in the request body. Never put the token in a URL, so it stays out of Caddy and server logs. The token grants nothing else.

**Public endpoints** (bootstrap, menu, place order, guest order status) are rate-limited per IP in the server, and place-order also validates prices and availability server-side; the client total is never trusted.

## 4. Packages and Dependency Direction (D10)

The table below is authoritative; the diagram only shows the layering.

```
apps/tavern_staff, apps/tavern_guest, apps/grimoire    (thin shells: routes, DI wiring)
        │
packages/<app>_<feature>                (screens + cubits + repositories for one feature)
        │
packages/<app>_protocol / <app>_core    (app DTOs, endpoint constants, domain models; pure Dart)
        │
packages/realm_ui   packages/realm_client   packages/realm_l10n   packages/realm_a2ui   packages/realm_auth_ui
        │                  │
        │           packages/realm_protocol (Endpoint, ApiError, Result, LiveEvent envelope)
        │                  │
packages/realm_core  ◄─────┘            (pure Dart, no Flutter, no IO)

apps/tavern_server  ──► tavern_protocol, tavern_core, realm_server_kit, realm_auth, realm_vault, realm_llm, realm_core
apps/grimoire_server ──► grimoire_protocol, grimoire_core, realm_server_kit, realm_auth, realm_core
packages/realm_vault                    (pure Dart server BYOK crypto, Tier 4)
packages/realm_crypto                   (pure Dart AEAD and key derivation, app-neutral, Tier 4)
packages/realm_web_push                 (Dart servers: notifications to browsers, app-neutral, Tier 4)
packages/realm_llm                      (language models of any service, for servers and browsers, app-neutral, Tier 4)
packages/realm_build_version            (build tool: tells an app which commit it is from, app-neutral)
packages/realm_patch_notes              (what is new in each version of an app, and the name of that version, app-neutral)
packages/realm_installed_app            (installed Windows app that updates itself from its server, app-neutral)
packages/realm_web_worker               (runs Dart programs beside an app: isolates, or web workers that it compiles; app-neutral)
```

| Package | Contains | May depend on | Never |
| :--- | :--- | :--- | :--- |
| `realm_core` | Value types, validation, `ClientEndpointConfig`, `AppBranding`/`AppBootstrap`, `VenueBootstrap` compat | `meta` | Flutter, IO, HTTP, app-specific domain words |
| `realm_protocol` | `Endpoint` descriptor type, `ApiError`, `Result`, `LiveEvent` envelope, DTOs shared by every app | `realm_core`, `meta` | Flutter, HTTP clients, `dart:io`, any app's packages |
| `realm_ui` | Theme from `AppBranding` / `VenueBranding`, breakpoints, design-system widgets | `realm_core` | Network, business logic, Material, any app's packages |
| `realm_l10n` | ARB files + `flutter gen-l10n` output | Flutter | App-specific copy (comes from the server) |
| `realm_client` | HTTP client for `Endpoint`s (`ApiClient`), live updates, texts on the device, and the session outside a browser (`ServerSession`) | `realm_core`, `realm_protocol`, `http`, `ffi` | Widgets, any app's packages |
| `realm_auth_ui` | Sign-in screens for the accounts of `realm_auth`: sign in, setup and invite links, passwords | `realm_core`, `realm_protocol`, `realm_client`, `realm_ui` | Any app's packages |
| `<app>_core` (e.g. `tavern_core`, `grimoire_core`) | App-specific pure-Dart domain types (`Money`, `NoteDocument`, `NoteGraph`, etc.) | `realm_core`, `meta` | Flutter, IO, HTTP, another app's packages |
| `<app>_protocol` (e.g. `tavern_protocol`, `grimoire_protocol`) | That app's pure-Dart shared DTOs, `Endpoint` constants, live event types | `realm_core`, `realm_protocol`, its own `<app>_core`, `meta` | Flutter, HTTP clients, `dart:io`, another app's packages |
| `<app>_<feature>` (e.g. `tavern_menu`) | One feature: `lib/src/ui/`, `lib/src/cubit/`, `lib/src/repositories/` | `realm_*` client packages, its own `<app>_*` packages | Another feature package; another app's packages; `api.call` outside `repositories/` |
| `realm_server_kit` | Endpoint helper, migrator, config and secret loading, rate limiting, WebSocket hub | `realm_core`, `realm_protocol`, `relic`, `postgres` | Flutter, any app's packages |
| `realm_auth` | Accounts, sessions, invites, setup link, password hashing, with its own migrations | `realm_core`, `realm_protocol`, `realm_server_kit`, crypto lib | Flutter, any app's packages |
| `realm_vault` | Server BYOK AEAD envelope encryption, key ring, `keyHint` masking, all under `lib/src/crypto/` | `realm_crypto` (its AEAD wrapper), `meta` | DB access, HTTP, any app's packages |
| `realm_crypto` | AEAD (for client-side E2EE and `realm_vault`) + Argon2id/HKDF key derivation under `lib/src/crypto/` (Tier 4) | `cryptography`, `meta` | Flutter, IO, network, any app's packages |
| `realm_web_push` | Web Push for servers: message encryption (RFC 8291), the sender's key (VAPID), and the client for push services (Tier 4) | `pointycastle` (pure Dart P-256; `cryptography` has none), `meta` | Flutter, DB access, any app's packages |
| `realm_llm` | Clients for language models: Anthropic's API, and OpenAI's Chat Completions API that most others and local programs have too (Tier 4) | `http`, `realm_core` (`ServiceKey`), `meta` | Flutter, `dart:io`, prompts, storing keys, any app's packages |
| `realm_build_version` | Asset transformer that puts the commit an app is built from into the app | None | Flutter, any app's packages |
| `realm_patch_notes` | Patch notes from one small file for each change, the name of the version that follows from them, and the asset transformer that puts them into the app | None | Flutter, `dart:io` in `lib/`, any app's packages |
| `realm_installed_app` | Finds out whether a launcher installed the app, gets signed updates from its server, and makes and signs them (`bin/release.dart`) | `crypto`, `cryptography`, `http`, `meta` | Flutter, any app's packages |
| `realm_web_worker` | `openBackground`, which runs a Dart program beside the app in an isolate or a web worker, and the asset transformer that compiles it for the web while Flutter builds the app | `web` | Flutter (but for `dart:ui_web` in `platform_web.dart`, which knows where the assets are), any app's packages |
| `realm_a2ui` | Optional generative UI ([A2UI](A2UI.md)) | `realm_core`, `realm_ui`, `a2ui_*` | Required by any non-AI core feature, any app's packages |

Every package also takes `realm_lints` as a dev dependency and references siblings by version constraint, as [Monorepo](MONOREPO.md) requires.

**Directory names are load-bearing**: `cubit/`, `repositories/`, `services/`, `crypto/`, `auth/`, and `migrations/` match the path globs in [Review Policy](REVIEW_POLICY.md), so the right tier applies automatically (`cubit/`, `repositories/`, `services/` are Tier 3; `crypto/`, `auth/`, `migrations/`, `payment*/` are Tier 4). Do not rename them.

Paths the globs miss still get an explicit floor: **everything under `apps/*_server/` and in `realm_server_kit` is at least Tier 3** (including `endpoints/`, where authorization is checked, `lib/src/http/`, `live/`, `integrations/`, and `ai/`; `integrations/` is Tier 4 because it decrypts BYOK keys), and **`compose.yaml` and the Caddyfile are Tier 4** (production deploy). The next Review Policy update should add these as globs.

Rules:
- **`realm_*` packages are app-neutral.** They never import an app's packages (`tavern_*`, `grimoire_*`), and never carry one app's domain words. An app's packages never import another app's.
- **Features never import each other.** Cross-feature navigation goes through typed routes owned by the app; shared data goes down into `realm_client`, `realm_protocol`, or `realm_core`.
- **Apps hold no business logic.** An app is routes, provider wiring, and `main.dart`.
- **Small packages**: split a feature package once it passes about 3,000 lines of non-generated code.
- **Enforce, don't trust**: extend `scripts/check_hygiene.py` to fail on a forbidden import edge (follow-up work, see §13).

## 5. Database and Migrations (D4)

**Postgres, with SQLite as the runner-up.** SQLite would make backups a file copy, but Postgres handles many guests ordering at once without write locking, gives proper types (`timestamptz`, `numeric`, `jsonb`), and is what the existing BYOK storage design targets. On a 2 GB VPS it costs nothing extra. Plain SQL keeps the database replaceable: no ORM or schema DSL ties the code to a library.

- **Queries**: `package:postgres` 3.x with named parameters only (`Sql.named('... WHERE id = @id')`), never string interpolation. All SQL lives in server `repositories/`.
- **Migrations**: `apps/<app>_server/migrations/NNNN_<slug>.sql` (here `apps/tavern_server/migrations/`); a shared server package such as `realm_auth` ships its own `migrations/` folder, which the app's migrator applies first and records under the package's name, one file per change, never edited after merge. The server applies pending files at startup, each in a transaction under a Postgres advisory lock, and records them in `schema_migrations`. It refuses to start if an applied file was edited or the numbers have a gap or duplicate; files the database has but the server does not know are fine (an older server after a rollback). A file whose first line is `-- realm:no-transaction` runs outside a transaction and may hold only one statement (for `CREATE INDEX CONCURRENTLY`). If it fails, drop what it left behind (`DROP INDEX CONCURRENTLY IF EXISTS ...`) before the next start; never use `IF NOT EXISTS` there, because it would accept a half-built index. Other files must not contain `COMMIT` or `ROLLBACK`. Migration files are Tier 4.
- **Deploys roll forward; every migration still needs a rollback plan** ([Review Policy](REVIEW_POLICY.md) requires reversible migrations). Make changes additive (expand, then contract): a destructive change (drop or rename a column) ships in two releases, first stop reading the column, then drop it, so the previous server version keeps working against the new schema. State in the PR how to roll back (previous release + untouched schema, or the latest `pg_dump` restore).
- **Schema check**: the server test run (§10) applies every migration to an empty database and compares the result with a committed `schema.sql` dump, so drift is caught deterministically.
- Money columns are `bigint` minor units plus an ISO 4217 currency code. Never floating point.

## 6. Shared DTOs (D5)

**One rule**: if it crosses the wire, it is defined once in `realm_protocol`. Agents never write a class twice.

- New DTOs are plain immutable pure-Dart classes using Dart 3.14 primary constructors, hand-written `fromJson`/`toJson`, `==`/`hashCode`, and `copyWith`, shared directly between Dart backend servers and Flutter clients; unknown enum values fail decoding. Code generation is frowned upon—never add `build_runner`, `freezed`, or `json_serializable`.
- `realm_core` keeps the existing hand-validated contracts (`ClientEndpointConfig`, `VenueBootstrap`, `VenueBranding`, `VenueCapabilities`, `IntegrationKeyStatus`). They are small, security-relevant, and already tested; `realm_protocol` reuses them rather than duplicating them.
- Input validation lives in `realm_core` functions, called by the Cubit (fast feedback) and the server endpoint (authority). The server is always the authority.
- Changing any shared DTO is at least Tier 3 ([Review Policy](REVIEW_POLICY.md) rule 1).

## 7. App State and Routing (D6, D7)

**State: `flutter_bloc` Cubits, not Riverpod.** Both work. Cubits win for agents because the pattern is small and explicit (call a method, emit a state), the API has barely changed between versions so agent output does not mix generations, and `bloc_test` gives fast deterministic tests. Riverpod 3 changed its API substantially from 2.x, which makes agent-written code more likely to use the wrong version. Do not mix the two.
- One Cubit per screen or flow, in `<app>_<feature>/lib/src/cubit/`. Use a `Bloc` only when you need event transforms such as debounce.
- States are plain Dart sealed class unions (`initial | loading | ready | failure`)—no `freezed` codegen. Never use nullable flags such as `isLoading` plus `error`.
- Cubits talk to repositories only. Repositories return typed results; they do not throw for expected failures.
- Dependency injection uses `RepositoryProvider`/`BlocProvider` wired in the app. No service locator.
- Maintenance: `flutter_bloc` is active again (9.1.2 to 9.1.4 between 2026-11-25 and 2026-12-16, after an 18-month gap).

**Routing: `go_router` with hand-written typed route helpers.** Define small immutable route objects or typed navigation helper methods per app (no `go_router_builder` codegen), so a renamed parameter is still a compile error. Real URLs matter on web: guests arrive from a table QR code link, and browser back/forward and refresh must work. Each app owns its route tree; features expose screens, not routes. The Tavern staff app is built with `--base-href /staff/`.

## 8. BYOK Secrets and Bootstrap (D11)

Storage, precedence, rotation, and RBAC are already decided in [Config & Secrets](CONFIG_AND_SECRETS.md) §3. This section only places them:
- `packages/realm_vault` does encryption and key-ring logic without IO, with test vectors and AAD-swap tests. It encrypts through the AEAD wrapper in `realm_crypto`, so there is one place that calls the crypto library. It has no DB or HTTP code, so a Tier 4 review covers one small package.
- The server `integrations` module stores `realm_vault` output in one `integration_credentials` table, resolves file → env → vault precedence, and is the only code that decrypts.
- The `assistant` module proxies all LLM calls behind a provider-neutral `LlmProvider` interface. Clients never see keys, only `VenueCapabilities.aiAssistantEnabled`. The model writes no SQL: it can use a fixed set of lookups with typed inputs, which return only what the person's role may see and never the names of guests or staff. It cannot change anything either. It suggests typed changes, and the person's app makes each one through its usual endpoint after they confirm it.
- `GET /api/v1/bootstrap` is computed per request from config plus which keys resolve. It is public and cacheable for a short time, and it never includes `IntegrationKeyStatus`.
- AEAD library: `package:cryptography` 2.9.0. `security-auditor` checked it on 2026-12-24: XChaCha20-Poly1305 passes the draft's test vector and matches libsodium, and no advisory is known. Few people maintain it, so check it again before every version change; `package:sodium` is the fallback. Do not use its AES-CBC, AES-CTR, or `decryptStream`, which have open bug reports.

## 9. Branding and Theming

- Startup order: resolve `ClientEndpointConfig` → fetch bootstrap → build `RealmTheme` from `VenueBranding` → first real frame. Show a neutral, unbranded splash until the bootstrap arrives.
- Cache the last good bootstrap in browser storage and use it on the next load, then refresh in the background.
- UI strings come from `realm_l10n`. Venue-specific copy (name, tagline, menu text) comes only from the server.
- **Modern Fantasy UI direction**: `realm_ui` establishes a modern-fantasy visual system (warm parchment/vellum light surfaces, deep obsidian/velvet dark surfaces, subtle gilded hairline borders, editorial serif display headings paired with crisp sans-serif body and monospace code/rune text) while deriving all palette colors dynamically from `AppBranding.primaryColorArgb` so every instance remains white-label and WCAG-compliant.

## 10. Testing Strategy (D12)

Fast and deterministic first. `./scripts/check.sh` runs every layer that is configured.

| Layer | Where | Tool | Rule |
| :--- | :--- | :--- | :--- |
| Unit | `realm_core`, `realm_protocol`, `realm_vault`, server `services/` | `dart test` | No IO, no clock (inject `Clock`), no randomness without a seed |
| Cubit | `<app>_<feature>/test/cubit/` | `bloc_test` + fake repositories | One test per state transition, failure paths included |
| Widget | `realm_ui`, `<app>_<feature>/test/ui/` | `flutter_test` | Light + dark, `>= 2` `VenueBranding` seeds, compact and expanded widths |
| Server | `apps/<app>_server/test/`, `realm_server_kit/test/`, `realm_auth/test/` | `dart test` against a real Postgres | Fresh database per run, all migrations applied, schema check (§5) |
| E2E smoke | `apps/*/integration_test/` | `integration_test` on Chrome | A few critical flows only (guest places order, staff sees it) |

- Every widget and screen also meets the testability and a11y contract in [Testing](TESTING_AND_DEBUGGING.md) §2 (`ValueKey`, `Semantics`, guideline assertions); every new app follows the checklist in §5 there.
- Fakes over mocks: each repository has a hand-written `Fake<Name>Repository` next to the interface, so tests read like the real code.
- Server tests start their own Postgres with `TestPostgres` (`package:realm_server_kit/testing.dart`). It needs the Postgres programs installed, which CI and agent sessions have, but no running service.

## 11. Agent Conventions

**Per-package `CLAUDE.md`** (contains `@AGENTS.md`) plus an `AGENTS.md` of at most about 25 lines with these headings: *Purpose* (one line), *Allowed deps*, *Public API* (the exported file and what its exports don't say; no list of names, because it goes stale and clashes in every merge), *Commands* (test, gen), *Invariants*, *Tier*. [`packages/realm_ui/AGENTS.md`](../packages/realm_ui/AGENTS.md) is the model.

**Golden paths** (the one way) are skills, so agents load the steps only when they need them: [`new-feature`](../.claude/skills/new-feature/SKILL.md), [`new-endpoint`](../.claude/skills/new-endpoint/SKILL.md), [`db-change`](../.claude/skills/db-change/SKILL.md), and [`preview`](../.claude/skills/preview/SKILL.md) to prove the result. `./scripts/new_package.py` creates the package files.

*New BYOK provider*: add to `IntegrationProvider` → adapter in the server `integrations` module → capability flag computed in `bootstrap` → Tier 4 review.

**Never**: introduce code generation (`build_runner`, `freezed`, `json_serializable`, `go_router_builder`), add a second state or DI library, build SQL with string interpolation, call HTTP directly from a feature, or put a secret in a client package.

## 12. Tavern: Sign-In, Payments, Tables, Bills, Languages

Decided by the operator on 2026-11-22: staff and guest apps first, web only and responsive, no offline ordering, one venue per instance, one cheap VPS, Relic, Cubits. The items below are decided unless marked *Proposed*.

**Staff accounts** (`auth` and `staff` modules, Tier 4):
- The person who installs the server becomes the **admin**. On first start with no admin, the server prints a one-time setup link to its log; opening it creates the admin account. If the admin loses access, `tavern_server reset-admin` on the host prints a new link.
- **The admin creates worker accounts** (email + role). Creating one produces a one-time invite link, shown as a link and a QR code, valid for 24 hours. The worker opens it and sets up sign-in. No outgoing email is needed.
- **Accounts and profiles are separate tables.** `accounts` holds identity (email, role, credentials); `staff_profiles` holds display name and other non-auth details. Profile code never touches credentials.
- **Email + password for everyone** (decided 2026-11-22). It works the same on a shared venue tablet and on a worker's own phone. The invite link is where a worker sets their password. Passwords are hashed with Argon2id (`package:cryptography`, the same library as `realm_vault`; `security-auditor` sets the cost parameters), at least 12 and at most 128 characters (longer input is rejected before hashing), checked against a short built-in list of common passwords. Passkeys were considered and deferred: they suit personal phones but not a tablet shared across shifts. They can be added later as an extra method behind the same `auth` interface.
- **Shared tablet**: every staff screen shows who is signed in, and signing out is one tap. A shift change is sign-out, sign-in. Signing out ends the session on the server, not only in the browser. A forgotten sign-out is covered by an idle timeout (below), so the next shift's orders are not recorded under the previous worker.
- **One-time tokens** (setup link and invite links) follow one rule set: at least 128 random bits; stored only as a hash; carried in the URL fragment (`/staff/#/setup/<token>`), which browsers never send to Caddy or the server, and submitted in a POST body; valid once. The setup token expires after 1 hour and stops working as soon as any admin exists. Invite tokens expire after 24 hours, and issuing a new invite voids the previous one for that account.
- **Revocation**: re-inviting a worker (for example after a lost device) deletes that account's password and ends all its sessions. The admin can also disable an account outright, changing a role ends that account's sessions, and changing a password ends every other session of that account. `tavern_server reset-admin` does the same for every admin account.
- **Sessions** (an app can set other times, as Corsair does): random session ids, stored as hashes, issued fresh at every sign-in, in the `HttpOnly` cookie from §2. Workers: 12 hours absolute and 30 minutes idle (the admin can change the idle limit, 5 to 120 minutes), enforced server-side. Only user-initiated requests reset the idle timer; the live WebSocket and background refreshes do not. Staff accounts, API keys, and the setup for fiscal receipts need an elevated session: the admin re-enters their password, which is valid for 30 minutes of inactivity and 8 hours at most, and those endpoints check it server-side (`SessionAuthenticator.confirmedAdmin`). Other admin actions, such as editing the menu, need only the admin's session.
- **Notifications (Web Push)**: each person turns them on per device, for new orders and calls. The server ties the device to the session: signing out, or an admin who disables or re-invites the person, ends them at once. An idle session can open nothing, but still gets notifications until its 12 hours are over, because a tablet on the bar has to hear about orders. They say only what happened and at which table, since anyone can read a locked screen. Guests turn them on for their own takeaway orders, without an account or an address: the server ties the browser to the order, says only that it is ready or cancelled, and forgets the browser when the order is over.
- **Brute force**: sign-in attempts are rate-limited per account and per IP, with a temporary lockout after repeated failures that backs off and then expires on its own, so an attacker can delay but never permanently lock out a known account (`auth` sets the exact limits and documents them in its `AGENTS.md`). A browser that signed in before is recognised by a cookie that signs nobody in (`known_devices`) and has its own counter, so a guest on the venue's Wi-Fi cannot lock out the staff. At most a few Argon2id hashes run at once; extra sign-ins wait in a short queue, so password hashing cannot exhaust a small VPS. The admin's way back in is `reset-admin`; a worker's is a new invite.

**Payments** (`payments` module, Tier 4):
- Guests can pay **online through Besteron** (a BYOK `payments` provider; the operator's own Besteron credentials, stored per [Config & Secrets](CONFIG_AND_SECRETS.md) §3), or **in person by card or cash**, which staff record on the order (`paymentMethod: online | card | cash`).
- The Besteron adapter sits behind a provider-neutral `PaymentProvider` interface. It follows Besteron's API v1 (`gate` opens a payment page, `passive` tells how a payment is doing).
- **Online payment is confirmed only by Besteron's own answer** when the server asks for it, never by the browser that comes back. Besteron's notifications have no signature, so one is only a reason to ask; the server also asks when a guest looks at their bill, and every minute at first in case a notification got lost. It then checks that order id, amount (integer minor units), and currency match its own copy. Each payment is recorded once, whatever arrives how often, and never goes back to unpaid. Money for something that was paid another way meanwhile stays out of `payment_events`, in `online_payments`, until staff give it back.
- **Card and cash** are recorded only by a signed-in staff account. Every payment that counts towards a bill, online or in person, goes to an append-only `payment_events` table (who, when, method, amount). Staff cannot record an in-person payment over an already-confirmed online payment.
- **Undo and refunds** are rows with a negative amount in the same table, by any signed-in staff member, whose name is kept. An **undo** says that a payment never happened (a wrong tap): the amount is due again, a paid bill opens again, and neither row counts anywhere. It is refused once the payment is in a cash report, for online payments, and after a refund. A **refund** says that a guest got money back, with a reason, all or a part of it: the bill stays paid, the cash report of whoever gave it back has less, and the statistics list it apart from what was paid. Money paid online goes back in cash or in the payment service's own portal, because Tavern sends none.
- **Fiscal receipts**: payments in person and online are fiscalised through a **`posFiscal` provider** in the `integrations` module, behind a provider-neutral `PosFiscalProvider` interface. The first adapter is **eBlagajna** (a Slovenian cloud cash register that confirms receipts with FURS), configured with the operator's own credentials (BYOK, [Config & Secrets](CONFIG_AND_SECRETS.md) §3). The admin chooses which of the till's ways to pay stands for cash, card and, if guests pay online, `online`. Without the last, bills with online payments stop as `mixedPayment` and wait for staff, so none goes without a receipt unnoticed. Nothing we know of says that Besteron makes Slovenian receipts. Without a configured provider, Tavern only records the payment method. Its API details come from eBlagajna's documentation when the adapter is built. eBlagajna offers no way to cancel a receipt from outside, so after an undo or a refund staff correct it in the till, and `fiscal_corrections` lists what is left to do.

**Activity log**: admins see who did what, read from the tables that already remember it (such as `payment_events`). What no other table remembers, such as a new price on the menu, a setting or another role for somebody, goes into the append-only `staff_changes` in the transaction that makes the change, with names as they were then and never a secret.

**Bills**: orders from a table collect on that table's open bill (at most one open bill per table). Staff close a bill by recording how it was paid; a bill can be split into part payments (each recorded in `payment_events`), moved to another table (merging into the bill open there, unless both have part payments: then one is paid first, because a payment never changes its bill), and single orders can move between bills while they are open. Totals are always computed server-side in integer minor units.

**Tables**: every table has its own QR code linking to `/t/<table-code>`. The code is random (not the table number), so nobody can order to another table by guessing a URL; the admin can regenerate it and print new codes from the staff app.

**Languages**: every `GuestLanguage` (`en`, `sl`, `de`, `it`, `hr`) in `realm_l10n`; the guest app follows the browser language and has a switcher. Menu text the venue enters is stored per language (`{"en": ..., "sl": ...}`), with English as the fallback.

## 13. Follow-Up Work

1. Generalize `realm_core` & `realm_ui` (`AppBranding` / `AppBootstrap`, preserving `Venue*` compat) and scaffold `packages/tavern_core` and `packages/grimoire_core`.
2. Scaffold `packages/realm_protocol` with the pure-Dart `Endpoint` type, `ApiError`, `Result`, and `LiveEvent` envelope (no codegen).
3. Scaffold `packages/realm_server_kit` (Relic endpoint helper, migrator, Postgres test harness) and `packages/realm_a2ui`.
4. Scaffold `apps/tavern_server` (bootstrap endpoint, schema check), `apps/grimoire_server`, `apps/tavern_staff`, `apps/tavern_guest`, `apps/grimoire`, `compose.yaml`, and the Caddyfile. Uncomment `- apps/*` in the root `pubspec.yaml`.
5. Add `realm_client`, then `tavern_protocol` and the first Tavern feature package (guest menu) following §11.
6. Add the import-direction check to `scripts/check_hygiene.py`, including the app-neutral rule for `realm_*` (§4).
7. Scaffold `realm_auth`, `realm_vault`, and `realm_crypto` (Tier 4, after a `security-auditor` dependency check).
