import 'package:realm_core/realm_core.dart';

import '../pos_fiscal_provider.dart';
import '../sales/till_reports.dart';
import 'eblagajna_client.dart';
import 'eblagajna_provider.dart';
import 'eblagajna_reports.dart';

/// The venue's eBlagajna, with whatever key there is just now.
class EblagajnaTill(
  /// The saved key, or `null` if there is none.
  final Future<String?> Function() _key,
) {
  ({String key, EblagajnaClient client})? _open;

  /// The till, or `null` without a key that can be one.
  Future<PosFiscalProvider?> current() async => switch (await _client()) {
    null => null,
    final client => EblagajnaProvider(client),
  };

  /// The till's sales reports, or `null` without a key that can be one.
  Future<TillReports?> reports() async => switch (await _client()) {
    null => null,
    final client => EblagajnaReports(client),
  };

  Future<EblagajnaClient?> _client() async {
    final key = await _key();
    if (_open case (key: final known, :final client) when known == key) {
      return client;
    }
    // Without closing the old one, because the worker may be about to use it.
    // It keeps no connections.
    _open = null;
    final account = key == null ? null : accountIn(key);
    if (account == null) {
      return null;
    }
    final client = EblagajnaClient(account);
    _open = (key: key!, client: client);
    return client;
  }

  /// Reads the key `eblagajna:<server>:<business>:<client>:<secret>`, a
  /// [ServiceKey]. The server can be just a name, such as `api.example.com`.
  /// Returns `null` for anything else.
  static EblagajnaAccount? accountIn(String key) {
    if (ServiceKey.tryParse(key) case ServiceKey(
      name: 'eblagajna',
      parts: [final address, final business, final client, final secret],
    )) {
      final uri = Uri.tryParse(
        address.contains('://') ? address : '//$address',
      );
      if (uri == null) {
        return null;
      }
      try {
        return EblagajnaAccount(
          server: Uri(
            scheme: uri.hasScheme ? uri.scheme : 'https',
            userInfo: uri.userInfo,
            host: uri.host,
            port: uri.hasPort ? uri.port : null,
          ),
          businessId: business,
          clientId: client,
          clientSecret: secret,
        );
        // The account reports bad data this way.
        // ignore: avoid_catching_errors
      } on ArgumentError {
        return null;
      }
    }
    return null;
  }

  /// Ends the connections, once the requests that are out have their answer.
  void close() => _open?.client.close();
}
