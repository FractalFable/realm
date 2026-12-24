# packages/tavern_integrations

- **Purpose**: The venue's API keys for outside services, for Tavern admins.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_protocol`.
- **Public API**: `lib/tavern_integrations.dart` (`IntegrationsCubit`, `IntegrationRepository`, `ApiIntegrationRepository`, `FakeIntegrationRepository`, `IntegrationsScreen`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_integrations`.
- **Invariants**: The server decides who may do what, and this shows its answer; a typed key lives only in the dialog and the request, never in a state or a log; a service that needs several texts has a `KeyForm` (one for each service, if there is a choice), and they are saved together as a `ServiceKey`; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
