# Grimoire Architecture

*Status: Accepted direction (2026-11-22).*

**Grimoire** is Realm's multi-platform (starting **Web-first**, expanding next to **macOS and Windows**, with iOS/Android later), end-to-end encrypted (E2EE), interactive note-taking application. Notes are structured, linkable, scriptable, embed-capable, and powered by local-first RAG and A2UI. All `packages/*` remain platform-neutral behind `LocalVaultStore` and `ScriptRuntime` interfaces, using Realm's **modern-fantasy UI** (`realm_ui`, dynamically seeded from `AppBranding`) and **pure-Dart shared DTOs** (`grimoire_core` / `grimoire_protocol`) with zero code generation.

## Packages & Apps

- `packages/grimoire_core` — Pure-Dart note domain models (`NoteDocument`, sealed `NoteBlock` AST, `NoteGraph` backlinks/GraphRAG traversal, `EncryptedBlobEnvelope`). Zero `dart:io` or Flutter dependencies so it runs identically on Web, mobile, desktop, and server.
- `packages/grimoire_protocol` — DTOs and `Endpoint`s between the client and the server: a vault's wrapped keys, and encrypted notes page by page.
- `packages/grimoire_vault` — The open vault on a device: its keys, the screens for the passphrase and the recovery key, and a store that encrypts each note, keeps what was not sent yet in the browser, and turns a clash of two devices into a second note.
- `packages/grimoire_notes` — The notes on the screen: reading, writing, links to other notes, tags, moving the parts of a note, and local search.
- `packages/realm_crypto` (**Tier 4**, app-neutral) — Pure-Dart client-side E2EE primitives (`XChaCha20-Poly1305` / `AES-256-GCM` AEAD with canonical AAD binding, HKDF-SHA256 subkeys, Argon2id master-key derivation).
- `packages/realm_a2ui` (app-neutral) — Declarative A2UI surface renderer (`a2ui_core` + `a2ui_flutter`) shared with Tavern.
- `apps/grimoire` — The Flutter client, for now only on the Web: sign-in (`realm_auth_ui`), the vault, and the notes. Against a server without a database, it is a demo that saves nothing.
- `apps/grimoire_server` — Zero-knowledge Relic 2 encrypted blob & revision sync server built on `realm_server_kit` and `realm_auth`. Stores only authenticated ciphertext envelopes and never receives plaintext notes, titles, tags, or vault keys. To install it: [Deploying Grimoire](../../deploy/grimoire/README.md).

## 1. Interactive Block & Link Model (Not Plain Markdown)

Every `NoteDocument` holds an ordered list of typed `NoteBlock`s (`grimoire_core`):
- `RichTextBlock` — Headings, paragraphs, quotes, checklists, and code blocks.
- `NoteLinkBlock` — First-class bi-directional note/block links, indexed by `NoteGraph` for instant backlinks and multi-hop graph traversal.
- `WebEmbedBlock` — Sandboxed website embed (`https://`-only URI, explicit `allowInteractive` opt-in, domain allowlist + fallback preview card, zero access to vault keys or script bridges).
- `ScriptBlock` — Inline runnable script with explicit per-block capability grants.
- `A2uiBlock` — Persistent or live agent-generated declarative UI surface rendered via `realm_a2ui`.

## 2. End-to-End Encryption (Tier 4)

- **Key Hierarchy**: The client makes a random Vault Master Key. It is stored on the server sealed twice: with a key that Argon2id derives from the passphrase, and with one from a random recovery key that the person writes down. HKDF-SHA256 derives a separate key per note from the master key, so a new passphrase re-seals only the master key. Passkeys may be added later as a third seal.
- **The account's password is not the passphrase**: the password signs in, and the server checks it. The passphrase never leaves the device. An operator can reset a password (`reset-password`), but not a passphrase. Who loses both the passphrase and the recovery key can only start again (`delete-vault`).
- **Authenticated Encryption**: Every synced note, attachment, and search index chunk is encrypted client-side with `XChaCha20-Poly1305` or `AES-256-GCM` via `realm_crypto` and bound via canonical AAD `(vault_id, blob_id, revision, key_version, cipher_suite)` to prevent cross-vault, cross-note, or rollback tampering.
- **Settings of one device**: what only this device should know, such as the person's own key for a language model, is sealed with a key that comes from the master key (`SealedSettings`), and kept in the browser. It never goes to the server, opens only together with the notes, and signing out deletes it.
- **Zero-Knowledge Server**: `apps/grimoire_server` stores only `EncryptedBlobEnvelope` ciphertext and opaque revision metadata. It still sees how many notes there are, how large each one is, and when it changed. The page loads fonts for emoji and other scripts from it only when a text needs them, so whoever runs it can tell roughly which scripts somebody writes in. Note ids are random, because the server sees them too.
- **Revisions**: a new note has revision 0, and every save carries the next one. The server takes it only on top of the revision just before it, so a device whose copy is out of date is told instead of overwriting. A note that is deleted for good leaves its id behind, and never comes back. The revision is part of the AAD, so the server cannot pass an old text off as a newer revision. A device that opens the vault for the first time cannot notice a server that leaves a note out, or serves an old one with its old revision.
- **Earlier versions**: when a save replaces a revision, the server keeps the old ciphertext if none was kept in the ten minutes before it, if ten minutes have passed since, or if the new one is much shorter. Whenever it keeps one, it thins out the others: of those older than a day only the last one of each day stays, with at most 100 versions and 20 MB per note. The app can ask to keep the revision of now, before it replaces the whole text. An old revision opens like a new one, because its AAD names its own revision, so the server cannot pass it off as the newest. The server learns nothing new from them, but a text that was taken out of a note stays in its versions until the note is deleted for good.
- **Trash**: a deleted note gets a `deletedAt` inside its encrypted text, so the server sees only another save, and it works without a connection. Nothing leaves the trash by itself, because the server cannot tell what is in it, and a device's clock can be wrong. Deleting for good is the only thing that removes the ciphertext.
- **Export**: `exportNotes` makes one ZIP file on the device, with each note as a Markdown file and `grimoire-notes.json` with all of them as they are. It holds what is on the screen, without the trash and earlier versions. The file is not encrypted, and the dialog says so before it is saved. The server is not asked, so an export also works without a connection.
- **Import**: `readImport` makes notes of Markdown files, folders, ZIP files, and own exports, all on the device; `addNotes` then encrypts and sends them one by one, after whatever the person types meanwhile. Every note gets a new id. Links between the files, by name or by path, lead to the new notes: a line that is only a link becomes a `NoteLinkBlock`, and for a link within a text, which stays as it is, one is added at the end. Tags come from the top of the file and from the text. What a note has no place for stays in it as code. A note that is here already with the same text is left out, so an import that broke off can be repeated. Notes from Markdown start closed to cloud AI unless the person says otherwise, and no file can bring permissions for a script or a page. Pictures are left out, and the dialog counts them.
- **Without a connection**: `offline_worker.js` keeps the app on the device, and `OfflineCopy` keeps what the server has: the wrapped keys and the encrypted notes, in the browser's database. The passphrase opens them there. So whoever has the device can try passphrases without the server; Argon2id makes each try slow. Signing out deletes the copy. A session that ends by itself, a new passphrase on another device, or `delete-vault` on the server reach a device only once it is connected again.

## 3. Local-First Hybrid RAG + A2UI

Because the server cannot read E2EE notes, **indexing and retrieval run client-side**:
- **Search** (built): `LocalNoteSearchIndex` goes through the open notes in memory, so it also works without a connection. The search field asks for every word, in any script, and in Latin, Greek, and Cyrillic also without the usual accents. It shows the place that matched. Neither the words nor an index is stored or sent.
- **Parts for a question** (built): `NoteRetriever` picks the few passages that fit best to a question, by how rare its words are, and takes other endings and guessed words too. It leaves out notes marked `excludeFromCloudAi` before anything else, unless the model runs on the person's own hardware.
- **Answers** (built): `packages/grimoire_assistant` first asks the model for words to look for, without a note, then sends it the passages that `NoteRetriever` finds, and shows which notes the answer names. If no note fits, no note is sent. The browser talks to the service itself, with the person's own key or none: Anthropic, OpenAI, another service with the Chat Completions API, or a program on the device. The conversation is only in memory. The operator's `AI_ORIGINS` says what the pages may reach.
- **Hybrid Index** (planned): Local encrypted FTS5 full-text index + local vector embeddings + `NoteGraph` backlinks (GraphRAG pulls linked context alongside semantic matches). Encrypted vector index shards sync via `grimoire_server` so mobile devices reuse desktop-computed embeddings without leaking plaintext.
- **Explicit AI Trust Tiers** (user-configurable):
  1. **Strict Private / Local AI (100% E2EE)**: On-device or user self-hosted LAN/VPS LLM (e.g., Ollama / vLLM). Plaintext never leaves user-controlled hardware.
  2. **Opt-In BYOK Cloud AI (Zero-Knowledge at Rest)**: Client runs RAG locally, strips notes marked `excludeFromCloudAi`, and sends only minimal retrieved snippets + tool declarations to the user's BYOK LLM (via zero-retention endpoints where available).
- **A2UI Output**: The agent calls client-side retrieval tools (`searchNotes`, `getLinkedNotes`, etc.) and streams declarative **A2UI JSON** rendered natively through `realm_a2ui` in `apps/grimoire` ([A2UI Note](../A2UI.md)).

## 4. Cross-Platform Sandboxed Scripting (iOS, Android, macOS, Web)

To support inline scripts everywhere—including **iOS App Store** rules prohibiting unsigned JIT downloads—Grimoire uses **sandboxed ES2023 JavaScript** behind a unified `ScriptRuntime` interface:
- **Native (iOS, Android, macOS)**: Embedded **QuickJS** interpreter (no JIT) with strict CPU timeout and memory cap.
- **Web**: Isolated **Web Worker** with no DOM, cookie, or localStorage access.
- **Capability Permissions**: Every `ScriptBlock` declares required permissions (`readCurrentNote`, `queryNotes`, `network`, `emitA2ui`), gated by explicit user approval before execution.
- **Native UI Output**: Scripts can return plain values, structured data, or **A2UI JSON** rendered natively with `realm_ui` themes. AI assistants may draft or edit `ScriptBlock`s, always subject to user review before running.
