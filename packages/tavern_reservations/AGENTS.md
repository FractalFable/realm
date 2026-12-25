# packages/tavern_reservations

- **Purpose**: Lets guests of a Tavern venue ask for a table.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_reservations.dart` (`ReservationButton`, `ReservationPage`, `MyReservationsCubit`, `ReservationFormCubit`, `ReservationTokenStore`, `ReservationRepository`, `ApiReservationRepository`, `FakeReservationRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_reservations`.
- **Invariants**: The browser keeps only tokens, never a name or a phone number, and keeps one before its wish goes out; a wish whose answer got lost goes out again with the same token, so staff never get it twice; times are what the venue's clock shows, in a UTC `DateTime`, so never convert them; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
