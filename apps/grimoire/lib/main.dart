import 'package:flutter/widgets.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';

import 'src/app.dart';
import 'src/bootstrap_gate.dart';

void main() {
  const server = String.fromEnvironment('API_BASE_URL');
  final api = ApiClient(
    // The reverse proxy serves this app and the API from one origin.
    config: ClientEndpointConfig.resolve(
      explicitOverride: server.isEmpty ? null : Uri.parse(server),
      webOrigin: server.isEmpty ? Uri.parse(Uri.base.origin) : null,
    ),
  );
  final storage = openDeviceStorage();
  final offlineStorage = openOfflineStorage();
  runApp(
    BootstrapGate(
      api: api,
      storage: storage,
      builder: (bootstrap) => GrimoireApp(
        bootstrap: bootstrap,
        authRepository: ApiAuthRepository(api),
        vaultRepository: ApiVaultRepository(api),
        storage: storage,
        offlineStorage: offlineStorage,
      ),
    ),
  );
}
