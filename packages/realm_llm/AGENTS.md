# packages/realm_llm

- **Purpose**: Language models of any service, with the key of whoever uses them, for Realm servers and browsers.
- **Allowed deps**: `http`, `meta`, `realm_core` (never Flutter, never `dart:io`).
- **Public API**: `lib/realm_llm.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/realm_llm`.
- **Invariants**: A key goes only to the service that it is for, never into an exception, a log, or `toString`, and never follows a redirect. No exception quotes what the service said, because that can quote the conversation. An address without TLS counts only for this device (`parseLlmServer`). A turn that was cut short is an error, never half an answer. A request that nobody waits for is ended. It also runs in a browser, where every failure to connect looks the same (`LlmProblem.unreachable`).
- **Tier**: Tier 4 (it handles keys); run `./scripts/changes.py`.
