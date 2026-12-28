import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_server_kit/realm_server_kit.dart' show readSecret;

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
  ) => GrimoireServerConfig(
    branding: AppBranding(
      name: _setting(environment, 'GRIMOIRE_NAME') ?? 'Example Grimoire',
      primaryColorArgb: _color(environment),
    ),
    databaseUrl: readSecret(environment, 'DATABASE_URL'),
    publicUrl: _publicUrl(environment),
    trustProxy: switch (_setting(environment, 'TRUST_PROXY')) {
      null || 'false' => false,
      'true' => true,
      final other => throw StateError(
        'TRUST_PROXY must be true or false, not "$other".',
      ),
    },
    allowsAi: _allowsAi(environment),
    host: _setting(environment, 'HOST') ?? '127.0.0.1',
    port: _port(environment),
  );
}

String? _setting(Map<String, String> environment, String name) {
  final value = environment[name]?.trim() ?? '';
  return value.isEmpty ? null : value;
}

/// The proxy in front lets pages reach these addresses, so a wrong one there
/// would break its rules for all pages. This server only has to know if there
/// are any.
bool _allowsAi(Map<String, String> environment) {
  final text = _setting(environment, 'AI_ORIGINS');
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

int _color(Map<String, String> environment) {
  final text = _setting(environment, 'GRIMOIRE_COLOR');
  if (text == null) {
    return 0xFF283593;
  }
  if (!RegExp(r'^#?[0-9A-Fa-f]{6}$').hasMatch(text)) {
    throw StateError('GRIMOIRE_COLOR must look like 283593, not "$text".');
  }
  return 0xFF000000 | int.parse(text.replaceFirst('#', ''), radix: 16);
}

int _port(Map<String, String> environment) {
  final text = _setting(environment, 'PORT') ?? '8081';
  final port = int.tryParse(text);
  if (port == null || port < 0 || port > 65535) {
    throw StateError('PORT must be a number from 0 to 65535, not "$text".');
  }
  return port;
}

Uri? _publicUrl(Map<String, String> environment) {
  final text = _setting(environment, 'PUBLIC_URL');
  if (text == null) {
    return null;
  }
  try {
    final url = parseHttpUri(
      text,
      'PUBLIC_URL',
      allowFragment: false,
      allowQuery: false,
    );
    if (url.path.isEmpty || url.path == '/') {
      return url;
    }
    // Realm's validation reports a bad URI as ArgumentError.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    // Explained below.
  }
  throw StateError(
    'PUBLIC_URL must be the root address of this server without a path, '
    'not "$text".',
  );
}
