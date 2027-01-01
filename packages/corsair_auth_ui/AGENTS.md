# packages/corsair_auth_ui

- **Purpose**: Sign-in, self-registration, password, and player profile screens for Corsair, backed by `PlayerAuthCubit` and `PlayerAuthRepository`.
- **Allowed deps**: `corsair_art`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`. Never import other `corsair_<feature>` packages.
- **Public API**: `lib/corsair_auth_ui.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_auth_ui`.
- **Invariants**: Zero hardcoded `http(s)://` URLs or fixed brand colors; zero copyrighted franchise names or assets; passwords and link tokens are never logged, stored, or placed in `PlayerAuthState`; creating an account asks for an invite code while `CorsairConfigDto.registrationMode == RegistrationMode.inviteOnly`, and `CorsairSignInScreen.inviteCode` fills it in from a link; sign-out transitions to `PlayerAuthSignedOut` only after the server confirms; changing or resetting a password that the server did not answer says that it may have worked; all forms validate email, handle (`checkHandle`), and password (12–128 chars matching `realm_auth`) before submitting.
- **Late answers**: `resume()` runs whenever the player comes back to the app, so a request that ends in a session has to hold it off (`busy`, or `_isResetting`); and what a form calls when it is done may open a page only while its own page is still open.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
