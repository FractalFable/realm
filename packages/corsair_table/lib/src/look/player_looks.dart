import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';

import 'player_look.dart';

/// How the app looks for this player. It stays on the device, also when they
/// sign out, and nobody else gets to see it.
class PlayerLooks extends ChangeNotifier {
  /// Reads from [_storage] what the player chose.
  PlayerLooks(this._storage)
    : _look = switch (_read(_storage)) {
        final Map<String, Object?> json => .fromJson(json),
        _ => const PlayerLook(),
      };

  static const _name = 'look';
  final AppStorage _storage;

  PlayerLook _look;

  /// What the player has chosen.
  PlayerLook get look => _look;
  set look(PlayerLook value) => choose(value);

  /// Changes [look] to [value]. Returns `false` if the device has no room to
  /// keep it. Then it is only for now.
  bool choose(PlayerLook value) {
    if (value == _look) return true;
    _look = value;
    final isKept = _storage.write(_name, jsonEncode(value.toJson()));
    notifyListeners();
    return isKept;
  }

  static Object? _read(AppStorage storage) {
    try {
      return jsonDecode(storage.read(_name) ?? 'null');
    } on FormatException {
      return null;
    }
  }
}

/// Gives the looks of the player to every table below it. Goes around the whole app, so that
/// dialogs are in it, too. A table without this looks as the app comes.
class const LookScope({
  required PlayerLooks looks,
  required super.child,
  super.key,
}) extends InheritedNotifier<PlayerLooks> {
  this : super(notifier: looks);

  /// The looks of the app, or `null` if it has none. [context] is built again
  /// when the player changes something.
  static PlayerLooks? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LookScope>()?.notifier;

  /// What the player has chosen.
  static PlayerLook of(BuildContext context) =>
      maybeOf(context)?.look ?? const PlayerLook();
}
