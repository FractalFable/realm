import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

/// One thing that a player has on all of their devices, such as their voyage.
///
/// The app makes one for each of its features, because features don't know each
/// other. Whatever throws here is left alone, on the device and in the account.
abstract class SyncPart {
  /// Creates a [SyncPart].
  const SyncPart();

  /// What it is called in the account. Never changes, or the account loses it.
  String get name;

  /// Goes up with each field that an app from before would lose. Such an app
  /// then leaves what is in the account alone.
  int get format => 1;

  /// Whether the account also gets it during a match, so that the match can go
  /// on elsewhere.
  bool get isLive => false;

  /// Whether the account keeps it when it is gone here, because a device has
  /// less room.
  bool get staysInAccount => false;

  /// Whether it stays here when it is gone from the account, because the account
  /// keeps only the last ones.
  bool get staysHere => false;

  /// Whether it stays here when somebody else signs in, whose account then gets it,
  /// too. So it is with what the player sees as part of the device.
  bool get belongsToDevice => false;

  /// What this device has, or `null` if it has nothing. Throws if this version
  /// cannot read it.
  FutureOr<String?> read();

  /// Another text each time that [read] changes, and `null` if that is.
  FutureOr<String?> mark() async => switch (await read()) {
    final text? => '${sha256.convert(utf8.encode(text))}'.substring(0, 16),
    null => null,
  };

  /// Whether this version can read [text] from the account.
  bool canRead(String text);

  /// What to have on both sides after both have changed: [here], which is `null`
  /// if it is gone, and [there] in the account. Before the first time, when
  /// [isFirst], neither side knew of the other, and nothing may get lost.
  String? join(String? here, String there, {required bool isFirst});

  /// Puts [text] in the place of what this device has. Returns `false`, and
  /// changes nothing, if there is no room for it.
  FutureOr<bool> write(String? text);
}

/// Many things of one kind that come and go, such as pictures, each with a
/// [SyncPart] of its own.
abstract interface class SyncShelf {
  /// What all of their names begin with. Nothing else begins like this.
  String get prefix;

  /// How many of them the account keeps, the last ones, or `null` for all.
  int? get mostInAccount;

  /// The names of those on this device.
  FutureOr<Iterable<String>> names();

  /// The one called [name], which can be from another device, or `null` if that
  /// is no name of one.
  SyncPart? partOf(String name);
}
