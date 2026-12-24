# packages/realm_web_push

- **Purpose**: Encrypts and sends notifications to browsers (Web Push) for Realm servers.
- **Allowed deps**: `meta`, `pointycastle` (never Flutter, never `tavern_*` or `grimoire_*`). Only for servers.
- **Public API**: `lib/realm_web_push.dart` (`SenderKey`, `PushSubscription`, `isKnownPushService`, `WebPushClient`, `PushOutcome`), and `lib/testing.dart` (`TestPushBrowser`, `TestPushService`).
- **Commands**: `./scripts/check.sh --quiet packages/realm_web_push`.
- **Invariants**: App-neutral. Everything is checked against the example in RFC 8291. The server calls only push services that `isKnownPushService` names, over HTTPS, and follows no redirect, because the address comes from a client. A key from a browser has to be on the curve. Every message has its own key and salt. The library does not work in constant time, so a sender's key signs once in six hours per host, for at most 100 hosts, and never for anything else. A new version of `pointycastle` needs a `security-auditor` check. No `toString`, exception, or log holds a private key or the path of an endpoint.
- **Tier**: Tier 4.
