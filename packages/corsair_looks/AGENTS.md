# packages/corsair_looks

- **Purpose**: How Corsair looks and moves for a player: what they can choose, where it is kept, and what draws it.
- **Allowed deps**: `corsair_art`, `corsair_core`, `corsair_protocol`, `meta`, `realm_client`, `realm_core`, `realm_ui`, `web`. No feature package.
- **Public API**: `lib/corsair_looks.dart`. A painter that only others in here use is not in it.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_looks`. Most of what it draws is also tested on a real table, in `corsair_table`.
- **Where the code is**: `look/` has the choices (`PlayerLook`), who keeps them (`PlayerLooks`), and the scopes that give them to what is below. `pictures/` has the player's own pictures, `options/` the parts of the settings that need no card, and `paint/` what draws. [Looks & Animations](../../docs/apps/corsair/looks.md) explains each.
- **Invariants**:
  - Any feature package may use this one, so it knows nothing about the state of a match, its screen, or its cubits: a scope or a painter gets the few values that it needs (`TableLookScope`, `EnergyMove`).
  - Neutral designs only: nothing that looks like a brand or like a game that exists.
  - What this version does not know, such as a style from a newer one, looks as the app comes. Names of enums are stored and sent, so do not rename them.
  - What moves draws no long bent path, no blur, and no blend mode that reads what is below it: a browser makes pictures for each of them in every frame, and phones stutter. Use `Meshes` (`band_mesh.dart`), and tint a picture itself.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
