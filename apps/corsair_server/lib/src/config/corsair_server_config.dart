import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart' show AppBranding, parseHttpUri;
import 'package:realm_server_kit/realm_server_kit.dart'
    show ServerSettings, readSecret;

/// Runtime configuration parsed from process environment variables.
@immutable
class const CorsairServerConfig({
  final RegistrationMode registrationMode = .open,
  final String? cardPackUrl,
  final String resourceLabel = 'Energy',
  final String name = 'Corsair',
  final int primaryColorArgb = 0xFFE8261C,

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
    final settings = ServerSettings(environment);
    final registrationMode = switch (settings.read(
      'CORSAIR_REGISTRATION_MODE',
    )) {
      null || 'open' => RegistrationMode.open,
      'inviteOnly' => RegistrationMode.inviteOnly,
      final other => throw StateError(
        'CORSAIR_REGISTRATION_MODE must be open or inviteOnly, not "$other".',
      ),
    };

    final cardPackUrl = _readOptionalHttpUrl(
      settings,
      'CORSAIR_CARD_PACK_URL',
    )?.toString();

    final resourceLabel = settings.read('CORSAIR_RESOURCE_LABEL') ?? 'Energy';
    final name = _readName(settings);
    final primaryColorArgb = settings.readColor(
      'CORSAIR_COLOR',
      ifUnset: 0xFFE8261C,
    );
    final turnLimit = _readTurnLimit(settings);
    final databaseUrl = readSecret(environment, 'DATABASE_URL');
    final publicUrl = settings.publicUrl;
    final trustProxy = settings.trustProxy;
    final port = settings.readPort();
    final host = settings.host;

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

String _readName(ServerSettings settings) {
  final name = settings.read('CORSAIR_NAME') ?? 'Corsair';
  if (name.length > 60 || name.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
    throw StateError('CORSAIR_NAME must be one line of at most 60 characters.');
  }
  return name;
}

Duration? _readTurnLimit(ServerSettings settings) {
  final text = settings.read('CORSAIR_TURN_MINUTES') ?? '4';
  final minutes = int.tryParse(text);
  if (minutes == null || minutes < 0 || minutes > 60) {
    throw StateError(
      'CORSAIR_TURN_MINUTES must be a number from 1 to 60, or 0 for no limit, '
      'not "$text".',
    );
  }
  return minutes == 0 ? null : Duration(minutes: minutes);
}

Uri? _readOptionalHttpUrl(ServerSettings settings, String name) {
  final text = settings.read(name);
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
