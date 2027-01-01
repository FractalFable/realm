import 'package:corsair_sync/corsair_sync.dart';
import 'package:realm_client/realm_client.dart';

/// Words that stand for what a player has. Joined, they are all there.
final class Words(
  final AppStorage storage,
  @override final String name, {
  @override final int format = 1,
  @override final bool isLive = false,
  @override final bool staysInAccount = false,
  @override final bool belongsToDevice = false,
  @override final bool staysHere = false,
}) extends SyncPart {
  bool hasRoom = true;

  @override
  String? read() => switch (storage.read(name)) {
    'damaged' => throw const FormatException('damaged'),
    final text => text,
  };

  @override
  bool canRead(String text) => !text.contains('new');

  @override
  String? join(String? here, String there, {required bool isFirst}) =>
      ({...?here?.split(' '), ...there.split(' ')}.toList()..sort()).join(' ');

  @override
  bool write(String? text) {
    if (!hasRoom) return false;
    if (text == null) {
      storage.remove(name);
      return true;
    }
    return storage.write(name, text);
  }
}

/// Words with names of their own, of which this device keeps one list.
final class WordShelf(
  final MemoryAppStorage storage, {
  @override final int? mostInAccount,
  final bool staysInAccount = false,
}) implements SyncShelf {
  @override
  String get prefix => 'log:';

  @override
  Iterable<String> names() =>
      storage.texts.keys.where((name) => name.startsWith(prefix));

  @override
  SyncPart partOf(String name) => Words(
    storage,
    name,
    staysInAccount: staysInAccount,
    staysHere: staysInAccount,
  );
}

/// A device with [Words] called `voyage` and `arena`.
final class Device {
  Device(
    this.remote, {
    this.account = 'me',
    int format = 1,
    int? mostInAccount,
    bool keepsLogs = false,
    Duration pause = const Duration(seconds: 2),
  }) {
    watched = WatchedAppStorage(storage);
    voyage = Words(watched, 'voyage', format: format, isLive: true);
    sync = AccountSync(
      remote: remote,
      storage: watched,
      accountId: () => account,
      parts: [
        voyage,
        Words(watched, 'arena'),
        Words(watched, 'look', belongsToDevice: true),
      ],
      shelves: [
        WordShelf(
          storage,
          mostInAccount: mostInAccount,
          staysInAccount: keepsLogs,
        ),
      ],
      isPlaying: () => isPlaying,
      onChanged: came.add,
      onStatus: statuses.add,
      pause: pause,
    );
    watched.onChanged = (_) => sync.changed();
  }

  final FakeRemoteSaves remote;
  final storage = MemoryAppStorage();
  String? account;
  bool isPlaying = false;
  late final WatchedAppStorage watched;
  late final Words voyage;
  late final AccountSync sync;
  final came = <Set<String>>[];
  final statuses = <SyncStatus>[];

  String? operator [](String name) => storage.texts[name];
  void operator []=(String name, String? text) =>
      text == null ? storage.texts.remove(name) : storage.texts[name] = text;
}
