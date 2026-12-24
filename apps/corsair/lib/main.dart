import 'package:material_ui/material_ui.dart';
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

void main() {
  final config = _resolveEndpointConfig();
  final dependencies = config == null
      ? CorsairDependencies.offline()
      : CorsairDependencies.live(config);
  runApp(CorsairApp(dependencies: dependencies));
}
