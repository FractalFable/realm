# packages/tavern_texts

- **Purpose**: The fields in which Tavern's admins write a text in every language of the guest app. Not a feature, so every `tavern_<feature>` can use it.
- **Allowed deps**: `material_ui`, `tavern_core` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_texts.dart` (`TextEditors`, `MoreLanguages`, `LanguageStrings`, `languagesOf`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_texts`.
- **Invariants**: A form shows English, Slovenian, and every other `GuestLanguage` that the venue already uses, and offers the rest; translations in languages that no form shows stay; every text exists in English and Slovenian; no domain words of one feature.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
