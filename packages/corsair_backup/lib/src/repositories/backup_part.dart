import 'package:realm_protocol/realm_protocol.dart';

/// One kind of thing that a backup has, such as the decks.
///
/// The app makes one for each of its features, because features don't know each
/// other.
abstract interface class BackupPart {
  /// What it is called in the file. Never changes, or old backups lose it.
  String get name;

  /// What the player calls it, at the start of a sentence.
  String get label;

  /// What this device has, as JSON, or `null` if it has nothing. An error is a
  /// sentence for the player.
  Future<Result<Object?, String>> backUp();

  /// Says in a few words how much is in [json], which [backUp] wrote, or `null`
  /// if there is nothing in it.
  ///
  /// May throw anything if [json] is something else.
  String? describe(Object json);

  /// Adds what is in [json] and not on this device, and never takes away or
  /// changes what is here. Returns a sentence for each thing the player should
  /// know.
  ///
  /// May throw anything if [json] is something else.
  Future<List<String>> restore(Object json);
}
