import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart' show AppBranding, parseHttpUri;
import 'package:realm_server_kit/realm_server_kit.dart' show readSecret;

/// Runtime configuration parsed from process environment variables.
@immutable
class const CorsairServerConfig({
  final RegistrationMode registrationMode = .open,
  final String? cardPackUrl,
  final String resourceLabel = 'Energy',
  final String name = 'Corsair',
  final int primaryColorArgb = 0xFF1D4ED8,

  /// How long each player may think in a turn of an online match. Without it, as
  /// long as they want.
  final Duration? turnLimit = const Duration(minutes: 4),
  final String? databaseUrl,
  final Uri? publicUrl,
  final bool trustProxy = false,
  final int port = 8080,
  final String host = '127.0.0.1',
}) {
  /// Reads and validates a [CorsairServerConfig] from [environment].
  factory CorsairServerConfig.fromEnvironment(Map<String, String> environment) {
    final registrationMode = switch (_setting(
      environment,
      'CORSAIR_REGISTRATION_MODE',
    )) {
      null || 'open' => RegistrationMode.open,
      'inviteOnly' => RegistrationMode.inviteOnly,
      final other => throw StateError(
        'CORSAIR_REGISTRATION_MODE must be open or inviteOnly, not "$other".',
      ),
    };

    final cardPackUrl = _readOptionalHttpUrl(
      environment,
      'CORSAIR_CARD_PACK_URL',
    )?.toString();

    final resourceLabel =
        _setting(environment, 'CORSAIR_RESOURCE_LABEL') ?? 'Energy';
    final name = _readName(environment);
    final primaryColorArgb = _readColor(environment);
    final turnLimit = _readTurnLimit(environment);
    final databaseUrl = readSecret(environment, 'DATABASE_URL');
    final publicUrl = _readPublicUrl(environment);
    final trustProxy = _readSwitch(environment, 'TRUST_PROXY', ifUnset: false);
    final port = _readPort(environment);
    final host = _setting(environment, 'HOST') ?? '127.0.0.1';

    return CorsairServerConfig(
      registrationMode: registrationMode,
      cardPackUrl: cardPackUrl,
      resourceLabel: resourceLabel,
      name: name,
      primaryColorArgb: primaryColorArgb,
      turnLimit: turnLimit,
      databaseUrl: databaseUrl,
      publicUrl: publicUrl,
      trustProxy: trustProxy,
      port: port,
      host: host,
    );
  }

  /// What players see as the name and color of this instance.
  AppBranding get branding =>
      AppBranding(name: name, primaryColorArgb: primaryColorArgb);

  /// Builds the public [CorsairConfigDto] served by `/api/v1/corsair/config`.
  CorsairConfigDto toConfigDto({String? packVersion}) => CorsairConfigDto(
    registrationMode: registrationMode,
    resourceLabel: resourceLabel,
    packVersion: packVersion,
  );
}

String? _setting(Map<String, String> environment, String name) {
  final value = environment[name]?.trim() ?? '';
  return value.isEmpty ? null : value;
}

String _readName(Map<String, String> environment) {
  final name = _setting(environment, 'CORSAIR_NAME') ?? 'Corsair';
  if (name.length > 60 || name.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
    throw StateError('CORSAIR_NAME must be one line of at most 60 characters.');
  }
  return name;
}

int _readColor(Map<String, String> environment) {
  final text = _setting(environment, 'CORSAIR_COLOR') ?? '1D4ED8';
  final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text);
  if (match == null) {
    throw StateError(
      'CORSAIR_COLOR must be a color such as 1D4ED8, not "$text".',
    );
  }
  return 0xFF000000 | int.parse(match[1]!, radix: 16);
}

Duration? _readTurnLimit(Map<String, String> environment) {
  final text = _setting(environment, 'CORSAIR_TURN_MINUTES') ?? '4';
  final minutes = int.tryParse(text);
  if (minutes == null || minutes < 0 || minutes > 60) {
    throw StateError(
      'CORSAIR_TURN_MINUTES must be a number from 1 to 60, or 0 for no limit, '
      'not "$text".',
    );
  }
  return minutes == 0 ? null : Duration(minutes: minutes);
}

bool _readSwitch(
  Map<String, String> environment,
  String name, {
  required bool ifUnset,
}) => switch (_setting(environment, name)) {
  null => ifUnset,
  'true' => true,
  'false' => false,
  final other => throw StateError('$name must be true or false, not "$other".'),
};

int _readPort(Map<String, String> environment) {
  final text = _setting(environment, 'PORT') ?? '8080';
  final port = int.tryParse(text);
  if (port == null || port < 0 || port > 65535) {
    throw StateError('PORT must be a number from 0 to 65535, not "$text".');
  }
  return port;
}

Uri? _readOptionalHttpUrl(Map<String, String> environment, String name) {
  final text = _setting(environment, name);
  if (text == null) {
    return null;
  }
  try {
    return parseHttpUri(text, name, allowFragment: false);
    // Realm's validation reports a bad URI as ArgumentError.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    throw StateError('$name must be a valid HTTP(S) URL, not "$text".');
  }
}

Uri? _readPublicUrl(Map<String, String> environment) {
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
