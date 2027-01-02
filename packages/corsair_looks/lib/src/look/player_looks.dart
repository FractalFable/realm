import 'dart:convert';
import 'dart:typed_data';

import 'package:corsair_protocol/corsair_protocol.dart'
    show MatchLook, MatchPictureKind;
import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';

import '../pictures/picture_files.dart';
import 'match_look.dart';
import 'player_look.dart';

/// A picture of the player, for the playmat or the sleeves, and which part of it
/// shows.
typedef LookPicture = ({String id, LookKind kind, PictureCrop crop});

/// How it went with a picture that was to be added.
enum AddedPicture { added, known, tooMany, unreadable, noRoom }

/// How the app looks for this player. It stays on the device, also when they
/// sign out. Of all this, others see only [shownToOthers], in an online match.
class PlayerLooks extends ChangeNotifier {
  /// Reads from [_storage] what the player chose.
  PlayerLooks(this._storage, {this.files = const DevicePictureFiles()}) {
    _readAll();
  }

  void _readAll() {
    _look = switch (_read(_name)) {
      final Map<String, Object?> json => .fromJson(json),
      _ => const PlayerLook(),
    };
    _pictures = _readIndex();
  }

  /// Looks at what the device has, which can have come from the account.
  void reload() {
    _readAll();
    notifyListeners();
  }

  static const _name = 'look';
  static const _indexName = 'look.pictures';
  static String _pictureName(String id) => 'look.picture.$id';

  final AppStorage _storage;

  /// Where new pictures come from.
  final PictureFiles files;

  PlayerLook _look = const PlayerLook();
  List<LookPicture> _pictures = const [];
  final Map<String, ImageProvider?> _images = {};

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

  /// The player's own pictures for [kind], the oldest first.
  List<LookPicture> picturesFor(LookKind kind) => [
    for (final picture in _pictures)
      if (picture.kind == kind) picture,
  ];

  /// Every own picture.
  List<LookPicture> get pictures => _pictures;

  Object? _read(String name) {
    try {
      return jsonDecode(_storage.read(name) ?? 'null');
    } on FormatException {
      return null;
    }
  }

  List<LookPicture> _readIndex() => [
    if (_read(_indexName) case final List<Object?> list)
      for (final entry in list)
        if (entry case {'id': final String id, 'kind': final String kind})
          if (LookKind.values.asNameMap()[kind] case final kind?)
            (id: id, kind: kind, crop: .fromJson(entry['crop'])),
  ];

  bool _writeIndex(List<LookPicture> pictures) => _storage.write(
    _indexName,
    jsonEncode([
      for (final (:id, :kind, :crop) in pictures)
        {
          'id': id,
          'kind': kind.name,
          if (crop != const PictureCrop()) 'crop': crop.toJson(),
        },
    ]),
  );

  /// The file of the picture [id], or `null` if it is gone or damaged.
  Uint8List? bytesOf(String id) {
    try {
      return switch (_storage.read(_pictureName(id))) {
        final text? => base64Decode(text),
        null => null,
      };
    } on FormatException {
      return null;
    }
  }

  /// The picture [id] to draw.
  ImageProvider? imageOf(String id) => _images.putIfAbsent(
    id,
    () => switch (bytesOf(id)) {
      final bytes? => MemoryImage(bytes),
      null => null,
    },
  );

  /// What the others at the table of an online match get to see while the player
  /// has the Leader [leaderId].
  MatchLook shownToOthers(String leaderId) =>
      _look.playing(leaderId, isMine: true).shownToOthers(cropOf);

  /// The file of the picture [id], not larger than one can be that others see.
  Future<Uint8List?> fileForOthers(String id, MatchPictureKind kind) async {
    final bytes = bytesOf(id);
    return bytes == null || bytes.length <= kind.maxBytes
        ? bytes
        : await files.prepare(
            bytes,
            LookKind.values.byName(kind.name),
            maxBytes: kind.maxBytes,
          );
  }

  /// Which part of the picture [id] shows.
  PictureCrop cropOf(String id) =>
      _pictures.where((picture) => picture.id == id).firstOrNull?.crop ??
      const PictureCrop();

  /// Shows the part [crop] of the picture [id], wherever it is. Returns `false`
  /// if the device has no room to keep that. Then it is only for now.
  bool crop(String id, PictureCrop crop) {
    _pictures = [
      for (final picture in _readIndex())
        if (picture.id == id)
          (id: id, kind: picture.kind, crop: crop)
        else
          picture,
    ];
    final isKept = _writeIndex(_pictures);
    notifyListeners();
    return isKept;
  }

  /// Keeps the picture in [bytes] for [kind]. One from a backup has its [id]
  /// and [crop] already.
  Future<({AddedPicture result, String id})> add(
    Uint8List bytes,
    LookKind kind, {
    String? id,
    PictureCrop crop = const PictureCrop(),
  }) async {
    final name = id ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    AddedPicture? refusal() {
      // Another tab can have changed them.
      final now = _readIndex();
      return now.any((picture) => picture.id == name)
          ? .known
          : now.where((picture) => picture.kind == kind).length >=
                kind.maxPictures
          ? .tooMany
          : null;
    }

    if (refusal() case final result?) return (result: result, id: name);
    final small = await files.prepare(bytes, kind);
    if (small == null) return (result: AddedPicture.unreadable, id: name);
    if (refusal() case final result?) return (result: result, id: name);
    final next = [..._readIndex(), (id: name, kind: kind, crop: crop)];
    if (!_storage.write(_pictureName(name), base64Encode(small)) ||
        !_writeIndex(next)) {
      _storage.remove(_pictureName(name));
      return (result: AddedPicture.noRoom, id: name);
    }
    _pictures = next;
    _images.remove(name);
    notifyListeners();
    return (result: AddedPicture.added, id: name);
  }

  /// Deletes the picture [id]. What had it looks as the app comes again.
  void remove(String id) {
    final next = [
      for (final picture in _readIndex())
        if (picture.id != id) picture,
    ];
    _writeIndex(next);
    _storage.remove(_pictureName(id));
    _pictures = next;
    _images.remove(id);
    final cleaned = _look.without(id);
    if (cleaned == _look) {
      notifyListeners();
    } else {
      look = cleaned;
    }
  }
}

/// Shows [look] below it, whatever the player has chosen. For the page on which
/// they choose.
class const SampleLookScope({
  required final PlayerLook look,
  required super.child,
  super.key,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(SampleLookScope old) => old.look != look;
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

  /// What the player has chosen. At a table with somebody else, each side has the
  /// look of its own player, and a Leader with a look of its own has that.
  static PlayerLook of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SampleLookScope>()?.look ??
      TableLookScope.lookAt(
        context,
        maybeOf(context)?.look ?? const PlayerLook(),
      );
}
