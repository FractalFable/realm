import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_sync/corsair_sync.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:realm_client/realm_client.dart';

typedef _Json = Map<String, Object?>;

/// Gives `null` for what [read] cannot make anything of.
T? _tryRead<T>(String text, T Function(_Json json) read) {
  try {
    return read(jsonDecode(text) as _Json);
    // Whatever is wrong with it.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return null;
  }
}

/// The matches that were played alone, to look at again. A device has room for
/// fewer than the account.
final class MatchLogShelf(final AppStorage _storage) implements SyncShelf {
  /// See [prefix].
  static const namePrefix = 'log:';

  late final _logs = MatchLogStore(_storage);

  @override
  String get prefix => namePrefix;

  @override
  int get mostInAccount => 100;

  @override
  Iterable<String> names() => _logs.ids.map((id) => '$prefix$id');

  @override
  SyncPart partOf(String name) => _LogPart(_logs, name);
}

final class _LogPart(final MatchLogStore _logs, @override final String name)
    extends SyncPart {
  String get _id => name.substring(MatchLogShelf.namePrefix.length);

  @override
  bool get staysInAccount => true;

  @override
  String? read() => switch (_logs.load(_id)) {
    final log? => jsonEncode(log.toJson()),
    null => null,
  };

  @override
  String? mark() => _logs.lengthOf(_id)?.toString();

  @override
  bool canRead(String text) => _tryRead(text, MatchRecord.fromJson) != null;

  /// The one of a match that went on elsewhere has more.
  @override
  String join(String? here, String there, {required bool isFirst}) =>
      here == null || here.length < there.length ? there : here;

  /// The account keeps fewer than all devices together.
  @override
  bool get staysHere => true;

  @override
  bool write(String? text) {
    if (text == null) {
      _logs.remove(_id);
      return true;
    }
    return _logs.take(MatchRecord.fromJson(jsonDecode(text) as _Json));
  }
}

/// The player's own pictures for playmats and sleeves.
final class LookPictureShelf(final PlayerLooks _looks) implements SyncShelf {
  @override
  String get prefix => 'look.picture:';

  @override
  int? get mostInAccount => null;

  @override
  Iterable<String> names() => [
    for (final picture in _looks.pictures) '$prefix${picture.id}',
  ];

  static final _id = RegExp(r'^[a-z0-9]{1,20}$');

  @override
  SyncPart? partOf(String name) {
    final id = name.substring(prefix.length);
    return _id.hasMatch(id) ? _LookPicturePart(_looks, name, id) : null;
  }
}

typedef _LookFile = ({LookKind kind, PictureCrop crop, String file});

final class _LookPicturePart(
  final PlayerLooks _looks,
  @override final String name,
  final String _id,
) extends SyncPart {
  LookPicture? get _picture =>
      _looks.pictures.where((picture) => picture.id == _id).firstOrNull;

  @override
  bool get belongsToDevice => true;

  @override
  String? read() => switch ((_picture, _looks.bytesOf(_id))) {
    ((:final kind, :final crop, id: _), final bytes?) => jsonEncode({
      'kind': kind.name,
      'crop': crop.toJson(),
      'file': base64Encode(bytes),
    }),
    _ => null,
  };

  /// The file stays the same for an ID.
  @override
  String? mark() => switch (_picture) {
    (:final crop, id: _, kind: _)? => 'crop ${jsonEncode(crop.toJson())}',
    null => null,
  };

  static _LookFile _decode(_Json json) => (
    kind: LookKind.values.byName(json['kind']! as String),
    crop: .fromJson(json['crop']),
    file: json['file']! as String,
  );

  @override
  bool canRead(String text) => _tryRead(text, _decode) != null;

  @override
  String? join(String? here, String there, {required bool isFirst}) =>
      here ?? (isFirst ? there : null);

  @override
  Future<bool> write(String? text) async {
    if (text == null) {
      _looks.remove(_id);
      return true;
    }
    final (:kind, :crop, :file) = _decode(jsonDecode(text) as _Json);
    if (_picture != null) {
      return _looks.crop(_id, crop);
    }
    final (:result, id: _) = await _looks.add(
      base64Decode(file),
      kind,
      id: _id,
      crop: crop,
    );
    return result == .added;
  }
}

/// The player's own pictures for cards.
final class CardPictureShelf(final CardPictures _pictures)
    implements SyncShelf {
  @override
  String get prefix => 'cardPicture:';

  @override
  int? get mostInAccount => null;

  @override
  Future<Iterable<String>> names() async {
    // The player can have put files into the folder.
    await _pictures.refresh();
    return _pictures.numbers.map((number) => '$prefix$number');
  }

  @override
  SyncPart? partOf(String name) {
    final number = name.substring(prefix.length);
    return cardNumberPattern.hasMatch(number) && number == number.toUpperCase()
        ? _CardPicturePart(_pictures, name, number)
        : null;
  }
}

final class _CardPicturePart(
  final CardPictures _pictures,
  @override final String name,
  final String _number,
) extends SyncPart {
  @override
  bool get belongsToDevice => true;

  @override
  Future<String?> read() async =>
      switch (await _pictures.smallFileOf(_number)) {
        final bytes? => jsonEncode({
          'file': base64Encode(bytes),
          if (_pictures.isMarked(_number)) 'marked': true,
        }),
        null => null,
      };

  /// One that is only lost comes from the account again on another device.
  @override
  bool get staysInAccount => !_pictures.wasRemoved(_number);

  @override
  Future<String?> mark() async => switch (await _pictures.checksumOf(_number)) {
    final sum? => '$sum ${_pictures.isMarked(_number)}',
    null => null,
  };

  @override
  bool canRead(String text) =>
      _tryRead(text, (json) => json['file']! as String) != null;

  @override
  String? join(String? here, String there, {required bool isFirst}) =>
      here ?? (isFirst ? there : null);

  @override
  Future<bool> write(String? text) async {
    if (text == null) {
      await _pictures.remove(_number);
      return true;
    }
    final json = jsonDecode(text) as _Json;
    final result = await _pictures.add(
      _number,
      base64Decode(json['file']! as String),
    );
    return result == .added &&
        _pictures.mark(_number, isMarked: json['marked'] == true);
  }
}
