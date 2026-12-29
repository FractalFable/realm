import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_server_kit/realm_server_kit.dart'
    show ServerSettings, readSecret;

/// Settings from the environment.
@immutable
class GrimoireServerConfig({
  required final AppBranding branding,
  final String? databaseUrl,
  final Uri? publicUrl,
  final bool trustProxy = false,

  /// Whether the pages may ask a language model. They do that without this
  /// server, which could read the notes otherwise.
  final bool allowsAi = false,
  final String host = '127.0.0.1',
  final int port = 8081,
}) {
  /// Reads the settings, and throws a [StateError] that explains a wrong one.
  factory GrimoireServerConfig.fromEnvironment(
    Map<String, String> environment,
  ) {
    final settings = ServerSettings(environment);
    return GrimoireServerConfig(
      branding: AppBranding(
        name: settings.read('GRIMOIRE_NAME') ?? 'Example Grimoire',
        primaryColorArgb: settings.readColor(
          'GRIMOIRE_COLOR',
          ifUnset: 0xFF283593,
        ),
      ),
      databaseUrl: readSecret(environment, 'DATABASE_URL'),
      publicUrl: settings.publicUrl,
      trustProxy: settings.trustProxy,
      allowsAi: _allowsAi(settings.read('AI_ORIGINS')),
      host: settings.host,
      port: settings.readPort(ifUnset: 8081),
    );
  }
}

/// The proxy in front lets pages reach these addresses, so a wrong one there
/// would break its rules for all pages. This server only has to know if there
/// are any.
bool _allowsAi(String? text) {
  if (text == null) {
    return false;
  }
  for (final origin in text.split(RegExp(r'\s+'))) {
    if (!RegExp(r'^https?://(?!\*(:|$))[\w.*\-]+(:(\d+|\*))?$')
        .hasMatch(origin)) {
      throw StateError(
        'AI_ORIGINS must list addresses that start with https, with spaces '
        'between them and without a path, not "$origin".',
      );
    }
  }
  return true;
}
