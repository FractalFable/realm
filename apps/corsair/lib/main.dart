import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';

import 'src/corsair_app.dart';
import 'src/corsair_start.dart';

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
  ApiClient openApi() => ApiClient(config: config);
  final storage = openAppStorage('corsair');
  runApp(
    CorsairStart(
      config: config,
      storage: storage,
      opening: await CorsairOpening.load(openApi(), storage),
      openApi: openApi,
    ),
  );
}
