import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

/// One pixel.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9'
  'awAAAABJRU5ErkJggg==',
);

Finder _key(String name) => find.byKey(ValueKey('corsair_look_$name'));

void main() {
  setUpAll(loadRealmFonts);

  late FakePictureFiles files;
  late PlayerLooks looks;
  final catalog = buildStarterCatalog();
  final leader = catalog[buildStarterDeck(.red).leaderId]!;
  final number = PlayerLook.leaderNumber(leader.id);

  /// What the player picks when asked for a Leader.
  String? picked;
  late List<CardDefinition> offered;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double textScale = 1,
    Brightness brightness = .light,
    int color = 0xFF1565C0,
  }) async {
    files = FakePictureFiles()
      ..picked = PictureFile(name: 'sea.png', bytes: _png);
    looks = PlayerLooks(MemoryAppStorage(), files: files);
    addTearDown(looks.dispose);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example',
          branding: AppBranding(name: 'Example', primaryColorArgb: color),
          brightness: brightness,
          home: Builder(
            builder: (context) => Center(
              child: RealmButton(
                onPressed: () => showLooksPage(
                  context,
                  looks,
                  catalog: catalog,
                  pickLeader: (_, leaders) async {
                    offered = leaders;
                    return picked;
                  },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
    // An own picture is cropped at once.
    final done = find.byKey(const ValueKey('corsair_crop_done'));
    if (name.endsWith('_add') && done.evaluate().isNotEmpty) {
      await tester.tap(done);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('each side gets its own playmat and sleeves', (tester) async {
    await open(tester);
    await tap(tester, 'mat_waves');
    await tap(tester, 'mat_color_crimson');
    await tap(tester, 'sleeve_stars');
    await tap(tester, 'theirs');
    // The other side is still as it comes.
    expect(_key('mat_color_crimson'), findsNothing);
    await tap(tester, 'sleeve_rays');
    expect(
      looks.look,
      const PlayerLook(
        mine: SideLook(
          mat: DrawnDesign(.waves, .crimson),
          sleeve: DrawnDesign(.stars, .ocean),
        ),
        theirs: SideLook(sleeve: DrawnDesign(.rays, .ocean)),
      ),
    );
    await tap(tester, 'one_mat');
    expect(_key('mat_waves'), findsNothing);
    expect(find.textContaining('covers the whole table.'), findsOneWidget);
    await tap(tester, 'mine');
    await tap(tester, 'mat_default');
    await tap(tester, 'sleeve_default');
    expect(looks.look.mine, const SideLook());
  });

  for (final size in const [Size(1920, 1080), Size(390, 844)]) {
    testWidgets('a Leader that is added shows its first choices at $size', (
      tester,
    ) async {
      await open(tester, size: size);
      picked = leader.id;
      final add = tester.widget<RealmChip>(_key('add_leader')).onPressed!;
      await tester.ensureVisible(_key('sparks_ribbons'));
      await tester.pumpAndSettle();
      expect(_key('mat_waves').hitTestable(), findsNothing);
      add();
      await tester.pumpAndSettle();
      expect(_key('leader_$number').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('a Leader gets a look of its own', (tester) async {
    await open(tester);
    await tap(tester, 'mat_waves');
    picked = null;
    await tap(tester, 'add_leader');
    expect(looks.look.leaders, isEmpty);
    expect(offered, isNotEmpty);
    expect(offered.every((card) => card.type == .leader), isTrue);

    picked = leader.id;
    await tap(tester, 'add_leader');
    expect(find.text(leader.nameWithId), findsOneWidget);
    // The page was scrolled to the button, and shows the start of the look.
    final page = find.descendant(
      of: find.byKey(const ValueKey('corsair_looks_page')),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(page.first).position;
    expect((position.maxScrollExtent > 0, position.pixels), (true, 0));
    // It begins as the own side is, and has only what belongs to it.
    expect(looks.look.leaders, {
      number: const LeaderLook(
        side: SideLook(mat: DrawnDesign(.waves, .ocean)),
      ),
    });
    expect(_key('glow_flames'), findsNothing);
    await tap(tester, 'mat_color_crimson');
    await tap(tester, 'sleeve_add');
    await tap(tester, 'arrow_fire');
    await tap(tester, 'arrow_color_orange');
    final [picture] = looks.picturesFor(.sleeve);
    final own = LeaderLook(
      side: SideLook(
        mat: const DrawnDesign(.waves, .crimson),
        sleeve: OwnPicture(picture.id),
      ),
      arrow: .fire,
      arrowColor: .orange,
    );
    const mine = PlayerLook(mine: SideLook(mat: DrawnDesign(.waves, .ocean)));
    expect(looks.look, mine.withLeader(number, own));
    // The preview has it, too.
    final preview = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byWidgetPredicate(
              (widget) => widget is AttackArrow && widget.sample == null,
            ),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((paint) => paint.painter)
        .whereType<AttackArrowPainter>()
        .single;
    expect(
      (preview.style, preview.color),
      (ArrowStyle.fire, ArrowColor.orange),
    );

    // The sides stay as they were, and so does a Leader that is added again.
    await tap(tester, 'mine');
    expect(_key('glow_flames'), findsOneWidget);
    expect(_key('remove_leader'), findsNothing);
    await tap(tester, 'add_leader');
    expect(looks.look, mine.withLeader(number, own));

    await tap(tester, 'remove_leader');
    expect(looks.look, mine);
    expect(_key('leader_$number'), findsNothing);
    expect(_key('glow_flames'), findsOneWidget);
  });

  testWidgets('each side gets its own arrow', (tester) async {
    await open(tester);
    AttackArrowPainter painterOf(Finder place) => tester
        .widgetList<CustomPaint>(
          find.descendant(of: place, matching: find.byType(CustomPaint)),
        )
        .map((paint) => paint.painter)
        .whereType<AttackArrowPainter>()
        .single;
    AttackArrowPainter preview() => painterOf(
      find.byWidgetPredicate(
        (widget) => widget is AttackArrow && widget.sample == null,
      ),
    );
    expect(find.text('For your own attacks.'), findsOneWidget);
    await tap(tester, 'arrow_ray');
    await tap(tester, 'arrow_color_pink');
    await tap(tester, 'theirs');
    expect(find.text("For the bot's attacks."), findsOneWidget);
    // The other side is still as it comes.
    expect(
      (preview().style, preview().color),
      (ArrowStyle.map, ArrowColor.red),
    );
    expect(painterOf(_key('arrow_fire')).color, ArrowColor.red);
    // How the opponent aims is not seen.
    expect(_key('aim_color_blue'), findsNothing);
    await tap(tester, 'arrow_fire');
    await tap(tester, 'arrow_color_blue');
    expect(
      (preview().style, preview().color),
      (ArrowStyle.fire, ArrowColor.blue),
    );
    await tap(tester, 'mine');
    expect(
      (preview().style, preview().color),
      (ArrowStyle.ray, ArrowColor.pink),
    );
    expect(painterOf(_key('arrow_fire')).color, ArrowColor.pink);
    expect(
      looks.look,
      const PlayerLook(
        arrow: .ray,
        arrowColor: .pink,
        theirArrow: .fire,
        theirArrowColor: .blue,
      ),
    );
  });

  testWidgets('every glow can be chosen, and each sample has its own', (
    tester,
  ) async {
    await open(tester);
    expect(looks.look.borderOf(.waiting), const BorderLook(style: .lights));
    for (final style in [...GlowStyle.values.skip(1), GlowStyle.lights]) {
      await tap(tester, 'glow_${style.name}');
      final look = BorderLook(style: style);
      expect(looks.look, const PlayerLook().withBorder(.waiting, look));
      expect(
        tester
            .widget<WaitingRing>(
              find.descendant(
                of: _key('glow_${style.name}'),
                matching: find.byType(WaitingRing),
              ),
            )
            .sample,
        look,
      );
    }
  });

  testWidgets('each place has its own border', (tester) async {
    await open(tester);
    // A border that moves all the time never settles.
    Future<void> press(String name) async {
      await tester.ensureVisible(_key(name));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(_key(name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    // What waits always glows.
    expect(_key('glow_plain'), findsNothing);
    await press('border_usable');
    expect(find.text('Thin line'), findsOneWidget);
    // A thin line has no color and does not move.
    expect(_key('border_steady'), findsNothing);
    await press('glow_petals');
    await press('border_steady');
    await press('border_counter');
    expect(find.text('Short bolts'), findsOneWidget);
    await press('border_color_own');
    await press('glow_quake');
    await press('border_waiting');
    await press('border_color_pink');
    expect(
      looks.look,
      const PlayerLook(
        borders: {
          .usable: BorderLook(style: .petals, isSteady: true),
          .counter: BorderLook(style: .quake),
          .waiting: BorderLook(style: .lights, color: .pink),
        },
      ),
    );
    // And back to how the app comes.
    await press('border_color_own');
    await press('border_counter');
    await press('glow_plain');
    await press('border_usable');
    // Its color and motion go with the style.
    await press('glow_plain');
    expect(looks.look, const PlayerLook());
  });

  testWidgets('what is held is a card once it has a border', (tester) async {
    await open(tester);
    Future<void> press(String name) async {
      await tester.ensureVisible(_key(name));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(_key(name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await press('border_energy');
    expect(find.text('Loose pieces'), findsOneWidget);
    expect(_key('border_steady'), findsNothing);
    await press('glow_ice');
    await press('border_color_blue');
    expect(
      looks.look,
      const PlayerLook(
        borders: {
          .energy: BorderLook(style: .ice, color: .blue, isSteady: true),
        },
      ),
    );
    await press('glow_plain');
    expect(looks.look, const PlayerLook());
    // Nothing is held where a button gives it.
    looks.look = const PlayerLook(energyGiving: .button);
    await tester.pumpAndSettle();
    expect(_key('border_energy'), findsNothing);
    // What waits is shown instead, which has no loose pieces.
    expect(_key('glow_plain'), findsNothing);
    expect(_key('border_usable'), findsOneWidget);
  });

  testWidgets('who has to act can be shown in every style', (tester) async {
    await open(tester);
    expect(looks.look.priority, PriorityStyle.spotlight);
    PriorityMark mark() => tester.widget(find.byType(PriorityMark));
    for (final style in [
      ...PriorityStyle.values.skip(1),
      PriorityStyle.spotlight,
    ]) {
      final tile = _key('priority_${style.name}');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump();
      expect(looks.look, PlayerLook(priority: style));
      // The preview shows how it goes over, and back.
      expect(mark().seat, PlayerSeat.p2);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(mark().seat, PlayerSeat.p1);
    }
    // A second choice at once is seen, too.
    await tester.tap(_key('priority_spotlight'));
    await tester.pump();
    expect(mark().seat, PlayerSeat.p2);
    await tester.tap(_key('priority_lights'));
    await tester.pump();
    expect(mark().seat, PlayerSeat.p1);
    await tester.pumpAndSettle();
    // It is on the side that is shown.
    await tap(tester, 'theirs');
    expect(mark().seat, PlayerSeat.p2);
  });

  testWidgets('a blocker has a shield until another shape is chosen', (
    tester,
  ) async {
    await open(tester);
    expect(looks.look.blockShape, BlockShape.shield);
    for (final shape in const [BlockShape.card, BlockShape.shield]) {
      await tap(tester, 'block_${shape.name}');
      expect(looks.look, PlayerLook(blockShape: shape));
    }
    // The samples have the glow that the player chose.
    await tap(tester, 'glow_flames');
    for (final shape in BlockShape.values) {
      final sample = tester.widget<WaitingRing>(
        find.descendant(
          of: _key('block_${shape.name}'),
          matching: find.byType(WaitingRing),
        ),
      );
      expect(
        (sample.shape, sample.sample),
        (shape, const BorderLook(style: .flames)),
      );
    }
  });

  testWidgets('every sign on cards can be chosen', (tester) async {
    await open(tester);
    // That of a Blocker only once it is on.
    final blockSigns = [
      for (final style in CardSign.block.styles) _key('sign_${style.name}'),
    ];
    for (final sign in blockSigns) {
      expect(sign, findsNothing);
    }
    await tap(tester, 'block_sign');
    var look = const PlayerLook(showsBlockSign: true);
    expect(looks.look, look);
    for (final style in [
      ...SignStyle.values.where((style) => style != .picture),
      SignStyle.letters,
    ]) {
      await tap(tester, 'sign_${style.name}');
      look = look.withSign(style);
      expect(looks.look, look);
    }
    for (final labels in [...LabelStyle.values.skip(1), LabelStyle.sticker]) {
      await tap(tester, 'labels_${labels.name}');
      look = look.copyWith(labels: labels);
      expect(looks.look, look);
    }
    // There is no picture for it.
    expect(_key('sign_picture'), findsNothing);
    await tap(tester, 'block_sign');
    expect(looks.look, look.copyWith(showsBlockSign: false));
    expect(blockSigns.first, findsNothing);
  });

  testWidgets('a whole set of signs can be chosen', (tester) async {
    await open(tester);
    bool isChosen(SignSet set) => tester
        .widget<LookTile>(
          find.byWidgetPredicate(
            (tile) =>
                tile is LookTile && tile.id == 'corsair_look_set_${set.name}',
          ),
        )
        .isChosen!;
    expect(SignSet.values.where(isChosen), [SignSet.sticker]);
    for (final set in [...SignSet.values.skip(1), SignSet.sticker]) {
      await tap(tester, 'set_${set.name}');
      expect(looks.look, const PlayerLook().withSet(set));
      expect(SignSet.values.where(isChosen), [set]);
    }
    await tap(tester, 'block_sign');
    await tap(tester, 'sign_rogerBlock');
    expect(SignSet.values.where(isChosen), isEmpty);
  });

  testWidgets('every kind of particles can be chosen', (tester) async {
    await open(tester);
    expect(looks.look.sparks, SparkStyle.colors);
    for (final style in [...SparkStyle.values.skip(1), SparkStyle.colors]) {
      await tap(tester, 'sparks_${style.name}');
      expect(looks.look, PlayerLook(sparks: style));
      final sample = find.descendant(
        of: _key('sparks_${style.name}'),
        matching: find.byType(CardSparks),
      );
      expect(tester.widget<CardSparks>(sample).sample, style);
    }
  });

  testWidgets('every arrow can be chosen', (tester) async {
    expect(customFrameClock.isRunning, isFalse);
    await open(tester);
    expect(looks.look.arrow, ArrowStyle.map);
    // That of the preview moves.
    expect(customFrameClock.isRunning, isTrue);
    for (final style in [...ArrowStyle.values.skip(1), ArrowStyle.map]) {
      await tap(tester, 'arrow_${style.name}');
      expect(
        looks.look,
        PlayerLook(arrow: style, arrowColor: style.power == null ? .red : .own),
      );
      final chosen = tester
          .widgetList<RealmPressable>(find.byType(RealmPressable))
          .where(
            (tile) =>
                (tile.selected ?? false) &&
                '${tile.key}'.contains('corsair_look_arrow_') &&
                !'${tile.key}'.contains('_color_'),
          );
      expect(chosen.single.key, ValueKey('corsair_look_arrow_${style.name}'));
    }
  });

  testWidgets('an arrow of a power has its own colors, or another one', (
    tester,
  ) async {
    await open(tester);
    ArrowColor sampleOf(String name) => tester
        .widget<AttackArrow>(
          find.descendant(
            of: _key('arrow_$name'),
            matching: find.byType(AttackArrow),
          ),
        )
        .sampleColor!;
    await tap(tester, 'arrow_color_pink');
    expect(_key('arrow_color_own'), findsNothing);
    // Each tile shows what comes when it is chosen.
    expect(sampleOf('powerIce'), ArrowColor.own);
    expect(sampleOf('ray'), ArrowColor.pink);
    await tap(tester, 'arrow_powerIce');
    expect(looks.look.arrowColor, ArrowColor.own);
    await tap(tester, 'arrow_color_blue');
    expect(looks.look.arrowColor, ArrowColor.blue);
    await tap(tester, 'arrow_powerSmoke');
    expect(looks.look.arrowColor, ArrowColor.blue);
    await tap(tester, 'arrow_color_own');
    expect(looks.look.arrowColor, ArrowColor.own);
    expect(_key('aim_color_own'), findsNothing);
    expect(sampleOf('ray'), ArrowColor.red);
    await tap(tester, 'arrow_ray');
    expect(looks.look.arrowColor, ArrowColor.red);
    expect(_key('arrow_color_own'), findsNothing);
  });

  testWidgets('the arrow has a color on a target and one before', (
    tester,
  ) async {
    await open(tester);
    AttackArrow preview() => tester
        .widgetList<AttackArrow>(find.byType(AttackArrow))
        .singleWhere((arrow) => arrow.sample == null);
    expect(preview().isSure, isTrue);
    for (final color in ArrowColor.forAll) {
      await tap(tester, 'aim_color_${color.name}');
      expect(looks.look.aimColor, color);
      expect(looks.look.arrowColor, ArrowColor.red);
      // The preview shows what is chosen.
      expect(preview().isSure, isFalse);
    }
    for (final color in ArrowColor.forAll) {
      await tap(tester, 'arrow_color_${color.name}');
      expect(looks.look.arrowColor, color);
      expect(looks.look.aimColor, ArrowColor.forAll.last);
      expect(preview().isSure, isTrue);
    }
    await tap(tester, 'aim_color_blue');
    await tap(tester, 'arrow_fire');
    expect(preview().isSure, isTrue);
  });

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets('the arrow comes from the side that is changed at $size', (
      tester,
    ) async {
      await open(tester, size: size);
      void expectAttack({required bool ofMine, required bool isSure}) {
        final arrow = tester
            .widgetList<AttackArrow>(find.byType(AttackArrow))
            .singleWhere((arrow) => arrow.sample == null);
        final (from, to) = (arrow.from()!, arrow.to()!);
        // The own side is the lower one.
        expect(from.top > to.bottom, ofMine);
        expect(to.top > from.bottom, !ofMine);
        // A character attacks the Leader.
        expect(from.left, greaterThan(to.right));
        expect(arrow.isSure, isSure);
      }

      expectAttack(ofMine: true, isSure: true);
      await tap(tester, 'theirs');
      expectAttack(ofMine: false, isSure: true);
      await tap(tester, 'arrow_ray');
      await tap(tester, 'arrow_color_pink');
      expectAttack(ofMine: false, isSure: true);
      await tap(tester, 'mine');
      await tap(tester, 'aim_color_blue');
      expectAttack(ofMine: true, isSure: false);
      await tap(tester, 'theirs');
      expectAttack(ofMine: false, isSure: true);
      await tap(tester, 'mine');
      expectAttack(ofMine: true, isSure: true);
    });
  }

  testWidgets('an own picture is added and deleted', (tester) async {
    await open(tester);
    await tap(tester, 'mat_add');
    final id = looks.picturesFor(.mat).single.id;
    expect(looks.look.mine.mat, OwnPicture(id));
    await tap(tester, 'mat_crop');
    expect(find.byKey(const ValueKey('corsair_crop')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('corsair_crop_cancel')));
    await tester.pumpAndSettle();
    await tap(tester, 'mat_delete');
    await tap(tester, 'keep_picture');
    expect(looks.pictures, hasLength(1));
    await tap(tester, 'mat_delete');
    await tap(tester, 'delete_picture_yes');
    expect(looks.pictures, isEmpty);
    expect(looks.look, const PlayerLook());
    expect(_key('mat_picture_0'), findsNothing);
  });

  testWidgets('says what is wrong with a picture', (tester) async {
    await open(tester);
    files.isReadable = false;
    await tap(tester, 'sleeve_add');
    expect(find.textContaining('"sea.png" is not a picture'), findsOneWidget);
    expect(_key('mat_problem'), findsNothing);
    files
      ..isReadable = true
      ..picked = null;
    // Nothing chosen is no mistake.
    await tap(tester, 'sleeve_add');
    expect(_key('sleeve_problem'), findsNothing);
    files.picked = PictureFile(name: 'sea.png', bytes: _png);
    for (var i = 0; i < LookKind.sleeve.maxPictures; i++) {
      await tap(tester, 'sleeve_add');
    }
    expect(_key('sleeve_problem'), findsNothing);
    await tap(tester, 'sleeve_add');
    expect(find.textContaining('You can keep 6 pictures'), findsOneWidget);
    expect(looks.pictures, hasLength(6));
  });

  testWidgets('every design can be drawn at any size', (tester) async {
    for (final size in const [Size(7, 10), Size(1600, 360), Size(390, 280)]) {
      for (final pattern in LookPattern.values) {
        for (final kind in LookKind.values) {
          await tester.pumpWidget(
            Center(
              child: SizedBox.fromSize(
                size: size,
                child: DesignPaint(
                  design: DrawnDesign(pattern, .teal),
                  kind: kind,
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull, reason: '$pattern $size');
        }
      }
    }
  });

  for (final (size, textScale, brightness, color) in const [
    (Size(1920, 1080), 1.0, Brightness.dark, 0xFF6B2D5C),
    (Size(390, 844), 1.0, Brightness.light, 0xFF1565C0),
    (Size(320, 568), 2.0, Brightness.dark, 0xFF1565C0),
    (Size(568, 320), 2.0, Brightness.light, 0xFF6B2D5C),
  ]) {
    testWidgets('can be used at $size, ${brightness.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(
        tester,
        size: size,
        textScale: textScale,
        brightness: brightness,
        color: color,
      );
      await tap(tester, 'mat_add');
      await tap(tester, 'sleeve_waves');
      // From the top, because the guidelines count what is scrolled away by half.
      Scrollable.of(tester.element(_key('mine'))).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      semantics.dispose();
    });
  }
}
