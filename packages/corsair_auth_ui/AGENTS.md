# packages/corsair_auth_ui

- **Purpose**: Sign-in, self-registration, and player profile screens for Corsair, backed by `PlayerAuthCubit` and `PlayerAuthRepository`.
- **Allowed deps**: `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`. Never import other `corsair_<feature>` packages.
- **Public API**: `lib/corsair_auth_ui.dart` (`PlayerAuthRepository`, `ApiPlayerAuthRepository`, `FakePlayerAuthRepository`, `PlayerAuthCubit`, `PlayerAuthState`, `PlayerAuthLoading`, `PlayerAuthSignedOut`, `PlayerAuthSignedIn`, `CorsairSignInScreen`, `CorsairProfileScreen`, `PlayerAvatarBadge`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_auth_ui`.
- **Invariants**: Zero hardcoded `http(s)://` URLs or fixed brand colors; zero copyrighted franchise names or assets; passwords are never logged, stored, or placed in `PlayerAuthState`; creating an account asks for an invite code while `CorsairConfigDto.registrationMode == RegistrationMode.inviteOnly`, and `CorsairSignInScreen.inviteCode` fills it in from a link; sign-out transitions to `PlayerAuthSignedOut` only after the server confirms; all forms validate email, handle (3–24 chars), and password (12–128 chars matching `realm_auth`) before submitting.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
