import 'package:grimoire_core/grimoire_core.dart';

import '../crypto/vault_crypto.dart';
import 'outbox.dart';

/// Settings in the storage of this device, sealed with the key of the open
/// vault. Once that is locked, none can be read or changed.
///
/// [close] ends that at once. The key lasts longer: the notes need it until the
/// last one is saved.
class SealedSettings(final VaultKey _key, final DeviceStorage _storage)
    implements PrivateSettings {
  static const _prefix = 'grimoire.setting.';

  /// How often all settings were deleted. What was on its way before that must
  /// not come after it.
  static int _forgotten = 0;

  bool _isClosed = false;

  /// Goes up with every change of a setting, so that a slow one does not undo a
  /// later one.
  final Map<String, int> _changes = {};

  int _countChange(String name) =>
      _changes.update(name, (count) => count + 1, ifAbsent: () => 1);

  String _nameOf(String name) => '$_prefix${_key.vaultId}.$name';

  @override
  Future<String?> read(String name) async {
    final sealed = _storage.read(_nameOf(name));
    if (sealed == null || _isClosed || _key.isDestroyed) {
      return null;
    }
    final text = await _key.openSetting(name, sealed);
    return _isClosed ? null : text;
  }

  @override
  Future<bool> write(String name, String text) async {
    if (_isClosed || _key.isDestroyed) {
      return false;
    }
    final forgotten = _forgotten;
    final change = _countChange(name);
    final sealed = await _key.sealSetting(name, text);
    return !_isClosed &&
        forgotten == _forgotten &&
        change == _changes[name] &&
        _storage.write(_nameOf(name), sealed);
  }

  @override
  void remove(String name) {
    _countChange(name);
    _storage.remove(_nameOf(name));
  }

  /// Call it when the vault is locked.
  void close() => _isClosed = true;

  /// Deletes the settings of every vault, for whoever is next on this device.
  static void forgetAll(DeviceStorage storage) {
    _forgotten++;
    storage.names(_prefix).forEach(storage.remove);
  }
}
