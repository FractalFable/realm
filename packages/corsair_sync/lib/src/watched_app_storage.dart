// realm-allow-unused-file: the app gets it in the next PR
import 'package:realm_client/realm_client.dart';

/// What the names begin with under which the sync keeps what it knows. A change
/// there is nothing to sync.
const syncNamePrefix = 'sync.';

/// Says when something in [_storage] changes, so that nobody who keeps something
/// there has to know about the account.
final class WatchedAppStorage(final AppStorage _storage) implements AppStorage {
  /// Called after each change, with the name of what has changed.
  void Function(String name)? onChanged;

  @override
  String? read(String name) => _storage.read(name);

  @override
  bool write(String name, String text) {
    final isKept = _storage.write(name, text);
    if (isKept) {
      _say(name);
    }
    return isKept;
  }

  @override
  void remove(String name) {
    _storage.remove(name);
    _say(name);
  }

  void _say(String name) {
    if (!name.startsWith(syncNamePrefix)) {
      onChanged?.call(name);
    }
  }
}
