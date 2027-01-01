# packages/corsair_voyage

- **Purpose**: Screens of Voyage, a solo mode in which a deck grows from fight to fight.
- **Allowed deps**: `corsair_art`, `corsair_core`, `flutter_bloc`, `meta`, `realm_client`, `realm_ui`.
- **Public API**: `lib/corsair_voyage.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_voyage`.
- **Invariants**:
  - The rules are in `corsair_core` (`VoyageEngine`). Screens only ask it what is possible and pass its steps to `VoyageCubit.act`.
  - If another tab has changed the kept voyage, a step only shows that. A fight counts once, and even after the player has left.
  - What a player has reached (`VoyageProgress`) is joined with what the device has before each save, so that no tab takes anything away.
  - What is at a place comes from the map (`VoyagePlace`), never from what a stop gives: a treasure island can give gold, like a fight.
  - A kept voyage that needs other cards stays until the player starts a new one.
  - The app draws the cards (`cardBuilder`) and plays the fights (`onFight`).
  - `voyage_contrast_test.dart` must not load the real fonts; its comment says why.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
