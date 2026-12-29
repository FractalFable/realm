# packages/grimoire_core

- **Purpose**: Pure-Dart interactive note AST, link graph, local vault/RAG/script runtime contracts, and encrypted sync envelope DTOs for Grimoire.
- **Allowed deps**: `meta`, `realm_core` only (no Flutter, no `dart:io`, no HTTP, no `tavern_*`).
- **Public API**: `lib/grimoire_core.dart`.
- **Commands**: `(cd packages/grimoire_core && dart test --reporter=failures-only)` and `./scripts/check.sh --quiet`.
- **Invariants**: `WebEmbedBlock` allows `https://` only with no userinfo; `NoteDocument` enforces unique block IDs; in `optInByokCloud`, the search and `NoteRetriever` strictly exclude `excludeFromCloudAi` notes; search words, folded text, and excerpts stay in memory, never in storage, a log, or a request; ids that the server sees come from `newBlobId`, never from a title; an import gives notes new ids, and takes no permission of a script or a page from a file; zero hardcoded `http(s)://` URLs in `lib/`.
- **Import**: reading the same files twice must find every note of the first time again, or it is added twice. So a link has to resolve the same way among the files as among the notes that are here (`_Places`), and what one file lacks, such as a damaged note of an export, must not shift the names of the others. Test each new way to read something with a second import. A regex here meets a line of 1 MB: test it with a long run of what it repeats.
- **Tier**: Tier 3 (`packages/grimoire_core/**`; shared client/server sync DTOs and domain invariants).
