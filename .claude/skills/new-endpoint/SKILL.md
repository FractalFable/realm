---
name: new-endpoint
description: "Adds or changes an HTTP endpoint in a Realm server, with its shared DTOs and tests. Use for any new route, request or response field, or server module under apps/*_server."
---

# New endpoint

1. **Contract** in `packages/<app>_protocol`: a DTO as an immutable class with `fromJson`, `toJson`, `copyWith`, `==`, and `hashCode`, plus an `Endpoint` constant. Set `requiresAuth: false` only for routes that are meant to be public. Decoding rejects unknown enum values and wrong types. Money is integer minor units plus a currency code. Rules for user input are functions in `realm_core` or `<app>_core`, so the Cubit and the server run the same check. Domain types and their rules go in `<app>_core`; the DTO owns the JSON.
2. **Server module** in `apps/<app>_server/lib/src/<module>/`:
   - `endpoints/`: register the route, check access, call the service (or, for a plain read, the repository), nothing else
   - `services/`: the logic, if there is any. Recompute prices, totals, and availability here, and never trust the client's
   - `repositories/`: an interface plus SQL with named parameters only

   Copy the shape of `apps/tavern_server/lib/src/menu/`. Pass the repository into `create<App>ServerApp`, export new public types from the package's main library file, and add them to its `AGENTS.md`.
3. **Errors**: expected failures become an `ApiError` with an `ApiErrorCode`. Never return exception text or stack traces.
4. **Public routes** need a per-IP rate limit and a body size limit: `app.handle(endpoint, ..., limiter:, maxBodyBytes:)` has both. Allow about 600 requests a minute for reads, because guests on the venue's Wi-Fi share one address, and far fewer for writes. Give each module its own limiter, with `trustProxy` passed on as `lib/<app>_server.dart` does for the menu. A route with `requiresAuth: true` fails at startup until `realm_auth` exists: stop and say so.
5. **Tests**: DTO round trip and bad input; service logic, if there is any, with a fake repository; the route itself for success, bad input (a GET without parameters has none), and, if it needs sign-in, no access.
6. **Prove it** with the server steps in the `preview` skill.

Before you write a helper for decoding, errors, or auth, look in `packages/realm_server_kit/lib/`. If two modules need it, it belongs there.

It is at least Tier 3. Sign-in, payments, secrets, and personal data are Tier 4.
