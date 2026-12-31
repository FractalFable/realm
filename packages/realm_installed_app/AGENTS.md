# packages/realm_installed_app

- **Purpose**: Installed Windows apps that update themselves from their server.
- **Allowed deps**: `crypto`, `cryptography`, `http`, `meta` (never Flutter). `dart:io` only in the files that a web build does not see.
- **Public API**: `lib/realm_installed_app.dart` (`openInstalledApp`), and `bin/release.dart`, which makes and signs what the server gives.
- **Commands**: `./scripts/check.sh --quiet packages/realm_installed_app`.
- **Invariants**:
  - Nothing is installed that is not signed with the owner's secret key, newer than what runs, and complete: every file has the size and the SHA-256 in the signed list. The server is not trusted.
  - A version gets its place in `versions/` by one rename at the end, so an interrupted update leaves nothing that could be started. Nothing that runs is ever changed.
  - The folders are shared with the launcher (`apps/corsair/windows/launcher/`), which never updates itself. Launchers that people already have must understand every later version.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
