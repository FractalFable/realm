import 'dart:async';
import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'card_picture_store.dart';
import 'picture_files.dart';
import 'player_look.dart';
import 'player_looks.dart';

/// The player's own pictures for cards. The pictures that come with the cards
/// stay as they are, and show again when an own one is removed. Nobody else gets
/// to see them.
class CardPictures extends ChangeNotifier {
  /// Asks [_store] which cards have one.
  CardPictures(
    this._store, {
    this.files = const DevicePictureFiles(),
    this.nameOf = _noName,
  }) {
    unawaited(refresh());
  }

  final CardPictureStore _store;

  /// Where new pictures come from.
  final PictureFiles files;

  /// The name of the card with a number, or `null` for one that is not known.
  final String? Function(String number) nameOf;
  static String? _noName(String _) => null;

  Map<String, int> _versions = const {};
  bool _isClosed = false;
  int _refreshes = 0;

  /// The same card can have several entries, such as a changed one in a voyage.
  static String numberOf(CardDefinition card) => card.printedId.toUpperCase();

  /// The numbers of the cards with an own picture, in their order.
  List<String> get numbers => _versions.keys.toList()..sort();

  /// What the player calls the card [number].
  String labelOf(String number) => switch (nameOf(number)) {
    final name? => '$name ($number)',
    null => number,
  };

  /// Shows the folder with the pictures, or `null` where there is none to see.
  Future<void> Function()? get openFolder => _store.openFolder;

  /// Looks again, because the player can put files into the folder.
  Future<void> refresh() async {
    final turn = ++_refreshes;
    final versions = {
      for (final MapEntry(:key, :value) in (await _store.list()).entries)
        key.toUpperCase(): value,
    };
    // A later look knows more, even if it was faster.
    if (_isClosed || turn != _refreshes) return;
    if (mapEquals(versions, _versions)) return;
    _versions = versions;
    notifyListeners();
  }

  /// The own picture for the card [number], or `null` if it has none.
  ImageProvider? imageOf(String number) => switch (_versions[number]) {
    final version? => ResizeImage(
      _StoredPicture(_store, number, version),
      // As large as any card is shown. A photo would take a lot of memory.
      width: cardPictureSize.width.toInt(),
      height: cardPictureSize.height.toInt(),
      policy: .fit,
    ),
    null => null,
  };

  /// Shows the part [crop] of the picture in [bytes] on the card [number].
  Future<AddedPicture> add(
    String number,
    Uint8List bytes, {
    PictureCrop crop = const PictureCrop(),
  }) async {
    final cut = await files.cutCard(bytes, crop);
    if (cut == null) return .unreadable;
    final isKept = await _store.write(number, cut);
    await refresh();
    return isKept ? .added : .noRoom;
  }

  /// Deletes the own picture for the card [number], so that its original shows
  /// again.
  Future<void> remove(String number) async {
    await _store.remove(number);
    await refresh();
  }

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }
}

/// One picture of [store]. Another [version] is another picture.
@immutable
class const _StoredPicture(
  final CardPictureStore store,
  final String number,
  final int version,
) extends ImageProvider<_StoredPicture> {
  @override
  Future<_StoredPicture> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _StoredPicture key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await store.read(number);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('The picture for $number is gone.');
    }
    return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _StoredPicture &&
      other.store == store &&
      other.number == number &&
      other.version == version;

  @override
  int get hashCode => Object.hash(store, number, version);
}

/// Gives the player's own pictures for cards to everything below it. Goes around
/// the whole app, like `LookScope`.
class const CardPicturesScope({
  required CardPictures pictures,
  required super.child,
  super.key,
}) extends InheritedNotifier<CardPictures> {
  this : super(notifier: pictures);

  /// The pictures of the app, or `null` if it has none. [context] is built again
  /// when one changes.
  static CardPictures? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardPicturesScope>()?.notifier;
}
