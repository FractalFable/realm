---
name: new-endpoint
description: "Adds or changes an HTTP endpoint in a Realm server, with its shared DTOs and tests. Use for any new route, request or response field, or server module under apps/*_server."
---

# New endpoint

1. **Contract** in `packages/<app>_protocol`: a DTO as an immutable class with `fromJson`, `toJson`, `copyWith`, `==`, and `hashCode`, plus an `Endpoint` constant. Set `requiresAuth: false` only for routes that are meant to be public. Decoding rejects unknown enum values and wrong types. Money is integer minor units plus a currency code. Rules for user input are functions in `realm_core` or `<app>_core`, so the Cubit and the server run the same check.
2. **Server module** in `apps/<app>_server/lib/src/<module>/`:
   - `endpoints/`: register the route, check access, call the service, nothing else
   - `services/`: the logic. Recompute prices, totals, and availability here, and never trust the client's
   - `repositories/`: an interface plus SQL with named parameters only
3. **Errors**: expected failures become an `ApiError` with an `ApiErrorCode`. Never return exception text or stack traces.
4. **Public routes** need a per-IP rate limit and a body size limit. If `realm_server_kit` doesn't have one yet, add it there first, in its own PR.
5. **Tests**: DTO round trip and bad input; service logic with a fake repository; the route itself for success, bad body, and, if it needs sign-in, no access.
6. **Prove it** with the server steps in the `preview` skill.

Before you write a helper for decoding, errors, or auth, look in `packages/realm_server_kit/lib/`. If two modules need it, it belongs there.

It is at least Tier 3. Sign-in, payments, secrets, and personal data are Tier 4.
