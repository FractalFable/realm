import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';

import 'src/corsair_app.dart';

/// Resolves the backend endpoint from `API_BASE_URL` or the browser origin,
/// returning `null` when launched outside an HTTP(S) origin.
ClientEndpointConfig? _resolveEndpointConfig() {
  const configuredApi = String.fromEnvironment('API_BASE_URL');
  final explicitOverride = configuredApi.trim().isEmpty
      ? null
      : Uri.tryParse(configuredApi.trim());
  final webOrigin =
      Uri.base.hasScheme &&
          (Uri.base.isScheme('http') || Uri.base.isScheme('https'))
      ? Uri.parse(Uri.base.origin)
      : null;

  if (explicitOverride == null && webOrigin == null) {
    return null;
  }
  return ClientEndpointConfig.resolve(
    explicitOverride: explicitOverride,
    webOrigin: webOrigin,
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = _resolveEndpointConfig();
  if (config == null) {
    runApp(CorsairApp(dependencies: CorsairDependencies.offline()));
    return;
  }
  final api = ApiClient(config: config);
  final storage = openAppStorage('corsair');
  final (cards, branding) = await (
    ServerCards.load(api, storage),
    loadServerBranding(api, storage),
  ).wait;
  runApp(
    CorsairApp(
      dependencies: CorsairDependencies.live(
        config,
        api: api,
        cards: cards,
        storage: storage,
        branding: branding,
      ),
    ),
  );
}
