import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_looks/src/pictures/device_pictures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// Takes as long as the test wants.
final class _SlowFiles implements PictureFiles {
  final ready = Completer<void>();

  @override
  Future<PictureFile?> pick() async => null;

  @override
  Future<Uint8List?> cutCard(Uint8List bytes, PictureCrop crop) async => bytes;

  @override
  Future<Uint8List?> prepare(
    Uint8List bytes,
    LookKind kind, {
    int? maxBytes,
  }) async {
    await ready.future;
    return bytes;
  }
}

/// Has no room for anything called [full].
final class _FullStorage implements AppStorage {
  final _kept = MemoryAppStorage();
  String full = 'nothing';

  Map<String, String> get texts => _kept.texts;

  @override
  String? read(String name) => _kept.read(name);

  @override
  void remove(String name) => _kept.remove(name);

  @override
  bool write(String name, String text) =>
      !name.contains(full) && _kept.write(name, text);
}

void main() {
  final file = Uint8List.fromList([1, 2, 3]);

  PlayerLooks open(AppStorage storage, [PictureFiles? files]) =>
      PlayerLooks(storage, files: files ?? FakePictureFiles());

  test('how Energy is given is kept, and is the first one by default', () {
    for (final giving in EnergyGiving.values) {
      final storage = MemoryAppStorage();
      open(storage).look = PlayerLook(energyGiving: giving);
      expect(open(storage).look.energyGiving, giving);
    }
    expect(const PlayerLook().energyGiving, EnergyGiving.boom);
    // What an older or a newer app has kept.
    for (final kept in [null, 'something else', 3]) {
      final json = const PlayerLook().toJson()..['energyGiving'] = kept;
      expect(PlayerLook.fromJson(json).energyGiving, EnergyGiving.boom);
    }
  });

  test('whether the wheel takes Energy is kept, and it does by default', () {
    const look = PlayerLook();
    expect(look.scrollsEnergy, isTrue);
    final off = look.copyWith(scrollsEnergy: false);
    expect(off, isNot(look));
    expect(PlayerLook.fromJson(off.toJson()), off);
    for (final kept in [null, 'something else', 3]) {
      final json = look.toJson()..['scrollsEnergy'] = kept;
      expect(PlayerLook.fromJson(json), look);
    }
  });

  test('each sign has its first design until another one is chosen', () {
    var look = const PlayerLook();
    for (final sign in CardSign.values) {
      expect(sign.styles.length, greaterThan(2));
      expect(look.signOf(sign), sign.styles.first);
      look = look.withSign(sign.styles.last);
    }
    expect(PlayerLook.fromJson(look.toJson()), look);
    for (final sign in CardSign.values) {
      expect(look.signOf(sign), sign.styles.last);
      look = look.withSign(sign.styles.first);
    }
    expect(look, const PlayerLook());
    for (final kept in [null, 3, 'coin']) {
      final json = look.toJson()..['signs'] = kept;
      expect(PlayerLook.fromJson(json), look);
    }
  });

  test('a set changes every sign and the labels, and is kept', () {
    expect(const PlayerLook().signSet, SignSet.sticker);
    for (final set in SignSet.values) {
      expect(
        {for (final style in set.styles) style.sign},
        {...CardSign.values},
      );
      final look = const PlayerLook(signs: {.energy: .coin}).withSet(set);
      expect(look.signSet, set);
      expect(look.labels, set.labels);
      expect(PlayerLook.fromJson(look.toJson()), look);
      expect(look.withSign(.berry).signSet, isNull);
      expect(look.withSign(.berry).labels, set.labels);
    }
    // What an older or a newer app has kept.
    for (final kept in [null, 'something else', 3]) {
      final json = const PlayerLook().toJson()..['labels'] = kept;
      expect(PlayerLook.fromJson(json), const PlayerLook());
    }
  });

  test('keeps how each moment of a card looks', () {
    final storage = MemoryAppStorage();
    open(storage).look = const PlayerLook()
        .withMoments([.play, .knockOut, .life], .comic)
        .withMoments([.life], .plain);
    final kept = open(storage).look;
    expect(kept.moments, {
      CardMoment.play: MomentStyle.comic,
      CardMoment.knockOut: MomentStyle.comic,
    });
    expect(kept.momentStyle(.life), MomentStyle.plain);
    expect(kept, isNot(const PlayerLook()));
    // One that this app does not know, or not any more.
    for (final odd in <Object?>[
      null,
      'comic',
      {'play': 'other', 'dance': 'slam', 'block': 3},
    ]) {
      final json = const PlayerLook().toJson()..['moments'] = odd;
      expect(PlayerLook.fromJson(json), const PlayerLook());
    }
  });

  test('how new Energy looks is kept, and is the first one by default', () {
    for (final style in EnergyMoveStyle.values) {
      final storage = MemoryAppStorage();
      open(storage).look = PlayerLook(energyMoves: style);
      expect(open(storage).look.energyMoves, style);
    }
    for (final kept in [null, 'something else', 3]) {
      final json = const PlayerLook().toJson()..['energyMoves'] = kept;
      expect(PlayerLook.fromJson(json).energyMoves, EnergyMoveStyle.bang);
    }
  });

  test('for what one tap is enough is kept for each choice', () {
    for (final choice in TapChoice.values) {
      final storage = MemoryAppStorage();
      final wasEnough = const PlayerLook().isOneTap(choice);
      open(storage).look = const PlayerLook().withTap(
        choice,
        isOneTap: !wasEnough,
      );
      final look = open(storage).look;
      for (final other in TapChoice.values) {
        expect(
          look.isOneTap(other),
          const PlayerLook().isOneTap(other) != (other == choice),
        );
      }
      expect(look, isNot(const PlayerLook()));
      expect(look.withTap(choice, isOneTap: wasEnough), const PlayerLook());
    }
    // What an older or a newer app has kept.
    for (final kept in [
      null,
      3,
      ['play'],
      {'play': 'yes', 'fly': true},
    ]) {
      final json = const PlayerLook().toJson()..['oneTap'] = kept;
      expect(PlayerLook.fromJson(json), const PlayerLook());
    }
  });

  test('everything that was chosen is still there the next time', () {
    final storage = MemoryAppStorage();
    const look = PlayerLook(
      mine: SideLook(mat: OwnPicture('a'), sleeve: DrawnDesign(.stars, .night)),
      theirs: SideLook(
        mat: DrawnDesign(.planks, .amber),
        sleeve: OwnPicture('b'),
      ),
      isOneMat: true,
      showsOthersPictures: false,
      matStrength: 3,
      layout: .playmats,
      showsPlaces: false,
      oneTap: {.counter, .search},
      arrow: .fire,
      arrowColor: .blue,
      theirArrow: .brush,
      theirArrowColor: .green,
      isArrowAbove: true,
      aimColor: .white,
      borders: {
        .waiting: BorderLook(style: .ice, isSteady: true),
        .counter: BorderLook(style: .waves),
        .usable: BorderLook(style: .hearts, color: .gold),
      },
      showsBlockSign: true,
      priority: .cut,
      sparks: .ribbons,
      signs: {.energy: .coin, .chosen: .star},
      appColor: .rose,
      brightness: .dark,
    );
    open(storage).look = look;
    expect(open(storage).look, look);
    open(storage).look = const PlayerLook();
    expect(open(storage).look, const PlayerLook());
  });

  test('a Leader keeps a look of its own', () {
    const flame = LeaderLook(
      side: SideLook(mat: OwnPicture('a'), sleeve: DrawnDesign(.rays, .amber)),
      arrow: .fire,
      arrowColor: .orange,
    );
    final storage = MemoryAppStorage();
    final look = const PlayerLook(mine: SideLook(sleeve: OwnPicture('a')))
        .withLeader('EX01-001', flame);
    open(storage).look = look;
    expect(open(storage).look, look);
    expect(look, isNot(look.withLeader('EX01-001', const LeaderLook())));
    expect(look.ownPictures, hasLength(2));

    // Also as a changed copy, and on both sides.
    for (final id in const ['EX01-001', 'ex01-001', 'EX01-001+2']) {
      final both = look.playing(id, isMine: true).playing(id, isMine: false);
      expect(both.sideLook(isMine: true), flame);
      expect(both.sideLook(isMine: false), flame);
    }
    expect(look.playing('EX01-010', isMine: true), look);

    final cleaned = look.without('a');
    expect(cleaned.ownPictures, isEmpty);
    expect(cleaned.leaders['EX01-001']!.side.sleeve, flame.side.sleeve);
    expect(cleaned.withLeader('EX01-001', null), const PlayerLook());

    // What an older or a newer app has kept.
    for (final kept in [
      null,
      3,
      {'EX01-001': 3},
    ]) {
      final json = const PlayerLook().toJson()..['leaders'] = kept;
      expect(PlayerLook.fromJson(json), const PlayerLook());
    }
    final json = const PlayerLook().toJson()
      ..['leaders'] = {
        'EX01-001': {'side': 4, 'arrow': 'laser'},
      };
    expect(PlayerLook.fromJson(json).leaders, const {'EX01-001': LeaderLook()});
  });

  test('what this version does not know looks as the app comes', () {
    final storage = MemoryAppStorage();
    storage.texts['look'] = jsonEncode({
      'mine': {
        'mat': {'pattern': 'holograms', 'color': 'ocean'},
        'sleeve': {'pattern': 'waves', 'color': 'teal'},
      },
      'theirs': 7,
      'matStrength': 99,
      'layout': 'spiral',
      'arrow': 'laser',
      'arrowColor': 'ultraviolet',
      'theirArrow': 'laser',
      'theirArrowColor': 4,
      'aimColor': 5,
      'glow': 'disco',
      'borders': {
        'waiting': {'style': 'disco', 'color': 'ultraviolet', 'steady': 1},
        'counter': {'style': 4, 'color': 'ultraviolet'},
        'usable': 7,
        'hat': {'style': 'fire'},
      },
      'priority': 'laser',
      'sparks': 7,
      'signs': {'energy': 'hologram', 'target': 'coin', 'block': 4},
      'appColor': 'infrared',
      'brightness': 3,
    });
    expect(
      open(storage).look,
      const PlayerLook(
        mine: SideLook(sleeve: DrawnDesign(.waves, .teal)),
        matStrength: 10,
      ),
    );
    storage.texts['look'] = '{"mine":';
    storage.texts['look.pictures'] = '[{"id":1},{"id":"x","kind":"hat"},2]';
    expect(open(storage).look, const PlayerLook());
    expect(open(storage).pictures, isEmpty);
  });

  test('an arrow has no colors of a power while the player aims', () {
    final json = const PlayerLook().toJson()
      ..['arrow'] = 'powerFire'
      ..['arrowColor'] = 'own'
      ..['aimColor'] = 'own';
    expect(
      PlayerLook.fromJson(json),
      const PlayerLook(arrow: .powerFire, arrowColor: .own),
    );
  });

  test('an arrow that is not known here is a red one, as the app comes', () {
    for (final arrow in const ['ray', 'powerOfTomorrow']) {
      final json = {'arrow': arrow, 'arrowColor': 'own'};
      final style = arrow == 'ray' ? ArrowStyle.ray : ArrowStyle.map;
      expect(
        PlayerLook.fromJson({
          ...json,
          'leaders': {'EX01-001': json},
        }),
        PlayerLook(
          arrow: style,
          theirArrow: style,
          leaders: {'EX01-001': LeaderLook(arrow: style)},
        ),
      );
    }
  });

  test('a border with its own colors has no other one', () {
    const ice = BorderLook(style: .ice);
    expect(ice.withColor(.own), ice);
    const own = ArrowColor.own;
    expect(() => BorderLook(color: own), throwsAssertionError);
    final json = const PlayerLook().toJson()
      ..['borders'] = {
        'usable': {'style': 'ice', 'color': 'own'},
      };
    expect(
      PlayerLook.fromJson(json),
      const PlayerLook(borders: {.usable: ice}),
    );
  });

  test('the glow of before is that of what waits', () {
    final storage = MemoryAppStorage();
    storage.texts['look'] = jsonEncode({'glow': 'flames'});
    expect(
      open(storage).look,
      const PlayerLook(borders: {.waiting: BorderLook(style: .flames)}),
    );
  });

  test('the one arrow of before is that of both sides', () {
    final storage = MemoryAppStorage();
    storage.texts['look'] = jsonEncode({
      'arrow': 'fire',
      'arrowColor': 'pink',
      'aimColor': 'blue',
    });
    final looks = open(storage);
    const both = PlayerLook(
      arrow: .fire,
      arrowColor: .pink,
      theirArrow: .fire,
      theirArrowColor: .pink,
      aimColor: .blue,
    );
    expect(looks.look, both);
    // From then on, each one is on its own.
    looks.look = both.withArrow(isMine: true, style: .brush, color: .red);
    expect(open(storage).look, both.copyWith(arrow: .brush, arrowColor: .red));
  });

  test('keeps own pictures, and forgets a deleted one everywhere', () async {
    final storage = MemoryAppStorage();
    final looks = open(storage);
    final (:result, :id) = await looks.add(file, .mat);
    expect(result, AddedPicture.added);
    await looks.add(file, .sleeve, id: 'other');
    looks.look = PlayerLook(
      mine: SideLook(mat: OwnPicture(id), sleeve: const OwnPicture('other')),
      theirs: SideLook(mat: OwnPicture(id)),
    );
    final again = open(storage);
    expect(again.picturesFor(.mat).single.id, id);
    expect(again.bytesOf(id), file);
    expect(again.imageOf(id), isNotNull);

    again.remove(id);
    expect(
      again.look,
      const PlayerLook(mine: SideLook(sleeve: OwnPicture('other'))),
    );
    expect(again.imageOf(id), isNull);
    expect(open(storage).pictures.single.id, 'other');
    expect(storage.texts.keys.where((name) => name.contains(id)), isEmpty);
  });

  test('says why a picture was not kept', () async {
    final storage = _FullStorage();
    final files = FakePictureFiles();
    final looks = open(storage, files);
    Future<AddedPicture> add([String? id]) async =>
        (await looks.add(file, .mat, id: id)).result;

    files.isReadable = false;
    expect(await add(), AddedPicture.unreadable);
    files.isReadable = true;
    // For the picture itself, and for the list of them.
    for (final name in ['look.picture.', 'look.pictures']) {
      storage.full = name;
      expect(await add(), AddedPicture.noRoom);
      expect(storage.texts, isEmpty);
    }
    storage.full = 'nothing';
    for (var i = 0; i < LookKind.mat.maxPictures; i++) {
      expect(await add('$i'), AddedPicture.added);
    }
    expect(await add('0'), AddedPicture.known);
    expect(await add('more'), AddedPicture.tooMany);
    expect(looks.pictures, hasLength(LookKind.mat.maxPictures));
    // The sleeves have room of their own.
    expect((await looks.add(file, .sleeve)).result, AddedPicture.added);
  });

  test('remembers which part of a picture shows', () async {
    final storage = MemoryAppStorage();
    final looks = open(storage);
    await looks.add(file, .mat, id: 'a');
    await looks.add(file, .mat, id: 'b');
    const crop = PictureCrop(x: 0.25, y: 1, zoom: 2);
    looks.crop('a', crop);
    expect(looks.cropOf('a'), crop);
    expect(open(storage).cropOf('a'), crop);
    expect(open(storage).cropOf('b'), const PictureCrop());
    // One that is gone meanwhile does not come back.
    looks
      ..remove('a')
      ..crop('a', crop);
    expect(open(storage).pictures.single.id, 'b');
    expect(
      PictureCrop.fromJson(const {'x': -3, 'y': 'top', 'zoom': 1e9}),
      const PictureCrop(x: 0, zoom: PictureCrop.maxZoom),
    );
    expect(PictureCrop.fromJson(7), const PictureCrop());
  });

  test('says when there is no room for a crop', () async {
    final storage = _FullStorage();
    final looks = open(storage);
    await looks.add(file, .mat, id: 'a');
    expect(looks.crop('a', const PictureCrop(zoom: 2)), isTrue);
    storage.full = 'look.pictures';
    expect(looks.crop('a', const PictureCrop(zoom: 3)), isFalse);
    expect(open(storage).cropOf('a').zoom, 2);
  });

  test('a picture always fills its place', () {
    const picture = Size(400, 200);
    for (final room in const [Size(100, 100), Size(900, 100), Size(10, 90)]) {
      for (final x in const [0.0, 0.3, 1.0]) {
        for (final zoom in const [1.0, 2.5, PictureCrop.maxZoom]) {
          final crop = PictureCrop(x: x, y: x, zoom: zoom);
          final part = crop.partOf(picture, room);
          expect(part.left, greaterThanOrEqualTo(-1e-6));
          expect(part.top, greaterThanOrEqualTo(-1e-6));
          expect(part.right, lessThanOrEqualTo(400 + 1e-6));
          expect(part.bottom, lessThanOrEqualTo(200 + 1e-6));
          expect(
            part.width / part.height,
            moreOrLessEquals(room.width / room.height, epsilon: 1e-6),
          );
        }
      }
    }
    expect(
      const PictureCrop().partOf(picture, const Size(100, 100)),
      const Rect.fromLTWH(100, 0, 200, 200),
    );
    final edge = const PictureCrop(x: 0).within(picture, const Size(100, 100));
    expect(edge.x, 0.25);
  });

  test('another tab does not lose its pictures', () async {
    final storage = MemoryAppStorage();
    final slow = _SlowFiles();
    final one = open(storage, slow);
    final two = open(storage);
    final adding = one.add(file, .mat, id: 'one');
    await two.add(file, .mat, id: 'two');
    slow.ready.complete();
    expect((await adding).result, AddedPicture.added);
    expect(open(storage).pictures.map((p) => p.id), ['two', 'one']);
    // It has not heard of the other one.
    two.look = const PlayerLook(mine: SideLook(mat: OwnPicture('two')));
    expect(open(storage).pictures, hasLength(2));
    two.remove('two');
    expect(open(storage).pictures.single.id, 'one');
  });

  group('the files of a computer', () {
    Future<Uint8List> png(int width, int height) async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const ui.Color(0xFF336699), .src);
      final image = await recorder.endRecording().toImage(width, height);
      return Uint8List.sublistView((await image.toByteData(format: .png))!);
    }

    test('are made small enough, and nothing else is a picture', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      Future<(int, int)> sizeOf(Uint8List bytes) async {
        final image = (await (await ui.instantiateImageCodec(
          bytes,
        )).getNextFrame()).image;
        return (image.width, image.height);
      }

      final large = await preparePicture(await png(3000, 1500), .mat);
      expect(await sizeOf(large!), (1920, 960));
      final high = await preparePicture(await png(700, 1280), .sleeve);
      expect(await sizeOf(high!), (350, 640));
      final small = await preparePicture(await png(40, 20), .mat);
      expect(await sizeOf(small!), (40, 20));
      expect(await preparePicture(file, .mat), isNull);

      // Noise is what a PNG file cannot make smaller.
      final random = Random(1);
      final noise = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        Uint8List.fromList([
          for (var i = 0; i < 640 * 640; i++) ...[
            for (var c = 0; c < 3; c++) random.nextInt(256),
            255,
          ],
        ]),
        640,
        640,
        .rgba8888,
        noise.complete,
      );
      final full = await (await noise.future).toByteData(format: .png);
      final less = await preparePicture(Uint8List.sublistView(full!), .sleeve);
      expect(less!.length, lessThanOrEqualTo(LookKind.sleeve.maxBytes * 10));
      expect((await sizeOf(less)).$1, lessThan(640));
      // For others, it is smaller still.
      final shared = await preparePicture(less, .sleeve, maxBytes: 300 * 1024);
      expect(shared!.length, lessThanOrEqualTo(300 * 1024));
    });

    test('are cut to the shape of a card', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      Future<(int, int)?> cut(Uint8List bytes, PictureCrop crop) async {
        final cut = await cutCardPicture(bytes, crop, cardPictureSize);
        if (cut == null) return null;
        final codec = await ui.instantiateImageCodec(cut);
        final image = (await codec.getNextFrame()).image;
        return (image.width, image.height);
      }

      const whole = PictureCrop();
      expect(await cut(await png(3000, 2000), whole), (744, 1039));
      expect(await cut(await png(3000, 400), whole), (286, 399));
      // One that is a card already stays as it is.
      final card = await png(630, 880);
      expect(await cutCardPicture(card, whole, cardPictureSize), same(card));
      expect(await cut(card, const PictureCrop(zoom: 2)), (315, 440));
      expect(await cut(file, whole), isNull);
    });

    test('are read where the player chose them', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final folder = Directory.systemTemp.createTempSync('pictures');
      addTearDown(() => folder.deleteSync(recursive: true));
      final chosen = File('${folder.path}/my sea.png')..writeAsBytesSync(file);
      Future<PictureFile?> pick(Future<Object?> Function() answer) {
        messenger.setMockMethodCallHandler(picturePicker, (call) {
          expect(call.method, 'pick');
          return answer();
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(picturePicker, null),
        );
        return pickPicture();
      }

      final found = await pick(() async => chosen.path);
      expect(found!.name, 'my sea.png');
      expect(found.bytes, file);
      final gone = await pick(() async => '${folder.path}/gone.png');
      expect(gone!.bytes, isNull);
      expect(await pick(() async => null), isNull);
      expect(await pick(() => throw PlatformException(code: 'no')), isNull);
      messenger.setMockMethodCallHandler(picturePicker, null);
      expect(await pickPicture(), isNull);
    });
  });
}
