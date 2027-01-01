import 'dart:io';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_preview.dart';
import 'package:corsair_table/src/ui/hand_row.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

const _p1Characters = ['a1', 'a2', 'a3', 'a4', 'a5'];
const _p2Characters = ['b1', 'b2', 'b3', 'b4', 'b5'];

/// The middle of a match: five Characters each, of which some are rested, a
/// Stage, Energy on cards, and cards in the trash.
ProjectedGameState midGame(
  CardCatalog catalog,
  String matchId, {
  ActiveBattle? battle,
  List<ProjectedLifeSlot> Function(PlayerSeat seat)? life,
  VisiblePrompt? prompt,
  int inHand = 4,
  List<String> trash = const ['EX01-004'],
}) {
  final start = projectGameState(
    GameEngine(catalog)
        .createMatch(
          matchId: matchId,
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 23,
        )
        .valueOrNull!,
    .p1,
  );
  CardInstance card(String id, int number, {bool rested = false, int on = 0}) =>
      CardInstance(
        instanceId: id,
        cardId: 'EX01-${'$number'.padLeft(3, '0')}',
        rested: rested,
        attachedEnergy: on,
      );
  ProjectedPlayerBoard board(
    ProjectedPlayerBoard base,
    List<CardInstance> characters,
    List<CardInstance>? hand,
  ) => ProjectedPlayerBoard(
    seat: base.seat,
    leader: CardInstance(
      instanceId: base.leader.instanceId,
      cardId: base.leader.cardId,
      rested: base.seat == .p1,
      attachedEnergy: 1,
    ),
    characters: characters,
    stage: base.seat == .p1 ? card('stage', 20) : null,
    activeEnergy: 3,
    restedEnergy: 2,
    energyDeck: 2,
    trash: [
      for (final (i, id) in trash.indexed)
        CardInstance(
          instanceId: '${base.seat.name}_trash${i == 0 ? '' : i}',
          cardId: id,
        ),
    ],
    deckCount: 31,
    handCount: hand?.length ?? 4,
    life:
        life?.call(base.seat) ??
        [
          for (var i = 0; i < 4; i++)
            ProjectedLifeSlot(
              instanceId: '${base.seat.name}_l$i',
              faceUp: false,
            ),
        ],
    visibleHand: hand,
  );
  return ProjectedGameState(
    matchId: start.matchId,
    turnNumber: 7,
    firstPlayer: .p1,
    activePlayer: battle?.attackerSeat ?? .p1,
    battle: battle,
    phase: .main,
    pendingPrompt: prompt,
    viewer: start.viewer,
    sequence: start.sequence + 1,
    p1: board(
      start.p1,
      [
        card('a1', 2),
        card('a2', 4, rested: true),
        card('a3', 9, on: 2),
        card('a4', 11, rested: true),
        card('a5', 14),
      ],
      [
        for (var i = 0; i < inHand; i++)
          card('h${i + 1}', const [4, 9, 11, 14][i % 4]),
      ],
    ),
    p2: board(start.p2, [
      card('b1', 30),
      card('b2', 31, rested: true),
      card('b3', 33, rested: true),
      card('b4', 37),
      card('b5', 40, rested: true),
    ], null),
  );
}

/// What a card does, in the look of a printed one.
Finder _cardText(String text) => find.byWidgetPredicate(
  (widget) => switch (widget) {
    EffectText(text: final shown) ||
    TriggerText(text: final shown) => shown == text,
    _ => false,
  },
);

void main() {
  final catalog = buildStarterCatalog();

  // The font of tests is twice as wide as ours, so nothing would fit.
  setUpAll(() async {
    final loader = FontLoader(RealmTexts.sans);
    for (final file in Directory('../realm_ui/fonts').listSync()) {
      if (file is File && file.path.contains('Sans')) {
        loader.addFont(file.readAsBytes().then(ByteData.sublistView));
      }
    }
    await loader.load();
  });

  Future<FakeMatchSessionRepository> pump(
    WidgetTester tester,
    Size size, {
    Brightness brightness = .light,
    double textScale = 1,
    CardArtBuilder? cardArtBuilder,
    String matchId = 'layout',
    List<ProjectedLifeSlot> Function(PlayerSeat seat)? life,
    int inHand = 4,
    VisiblePrompt? prompt,
    CardCatalog? cards,
    List<String> trash = const ['EX01-004'],
  }) async {
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: cards ?? catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: matchId);
    repo.emit(
      MatchSnapshotMessage(
        state: midGame(
          catalog,
          matchId,
          life: life,
          inHand: inHand,
          prompt: prompt,
          trash: trash,
        ),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
        turnClock: const TurnClockDto(seat: .p1, remainingMs: 50000),
      ),
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        brightness: brightness,
        home: BlocProvider.value(
          value: cubit,
          child: GameTableScreen(onBack: () {}, cardArtBuilder: cardArtBuilder),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return repo;
  }

  Rect rectOf(WidgetTester tester, String key) => tester.getRect(_key(key));

  /// What people see of a card: leaning to the side while it is rested.
  Rect faceOf(WidgetTester tester, String id) {
    final face = find.descendant(
      of: _key('corsair_card_$id'),
      matching: find.byType(ClipRRect),
    );
    return MatrixUtils.transformRect(
      tester.renderObject(face).getTransformTo(null),
      Offset.zero & tester.getSize(face),
    );
  }

  testWidgets('a phone shows both boards and the hand without scrolling', (
    tester,
  ) async {
    const phone = Size(390, 844);
    await pump(tester, phone);
    final hand = rectOf(tester, 'corsair_hand_sheet');
    final screen = Offset.zero & phone;
    final places = [
      for (final id in [..._p1Characters, ..._p2Characters, 'stage'])
        rectOf(tester, 'corsair_card_$id'),
      rectOf(tester, 'zone_empty_stage'),
      rectOf(tester, 'corsair_trash_p1'),
      rectOf(tester, 'corsair_trash_p2'),
      for (final life in _key('corsair_life_column').evaluate())
        tester.getRect(find.byWidget(life.widget)),
    ];
    for (final (i, place) in places.indexed) {
      expect(screen.expandToInclude(place), screen, reason: '$place');
      expect(place.overlaps(hand), isFalse, reason: '$place');
      for (final other in places.skip(i + 1)) {
        expect(place.overlaps(other), isFalse, reason: '$place $other');
      }
    }
  });

  /// The Life of [seat], from the top card to the bottom one.
  List<Rect> lifeOf(WidgetTester tester, PlayerSeat seat) {
    // The opponent is at the top of the table.
    final area = _key('corsair_life_column').at(seat == .p1 ? 1 : 0);
    final cards = find.descendant(of: area, matching: find.byType(CardFace));
    return [
      for (final card in cards.evaluate())
        tester.getRect(find.byWidget(card.widget)),
    ].reversed.toList(); // The top one is drawn last.
  }

  List<ProjectedLifeSlot> slots(int count, {Set<int> open = const {}}) => [
    for (var i = 0; i < count; i++)
      ProjectedLifeSlot(
        instanceId: 'life_$i',
        faceUp: open.contains(i),
        cardId: open.contains(i) ? 'EX01-00${i + 2}' : null,
      ),
  ];

  for (final size in const [
    Size(280, 653),
    Size(390, 844),
    Size(667, 375),
    Size(768, 1024),
    Size(1280, 800),
    Size(1920, 1080),
  ]) {
    for (final count in const [0, 1, 4, 5, 9]) {
      testWidgets('$count Life are stacked towards the opponent at $size', (
        tester,
      ) async {
        await pump(tester, size, life: (_) => slots(count));
        for (final seat in PlayerSeat.values) {
          final index = seat == .p1 ? 1 : 0;
          final area = tester.getRect(_key('corsair_life_column').at(index));
          final number = _key('corsair_life_count').at(index);
          expect(tester.widget<Text>(number).data, '$count');
          final cards = lifeOf(tester, seat);
          expect(cards, hasLength(count));
          for (final (i, card) in cards.indexed) {
            expect(
              area.inflate(0.01).expandToInclude(card).size,
              area.inflate(0.01).size,
            );
            expect(card.overlaps(tester.getRect(number)), isFalse);
            expect(card.width, greaterThan(area.width * 0.45));
            if (i == 0) continue;
            // Each lies closer to its owner than the one on top of it.
            final step = (card.top - cards[i - 1].top) * (seat == .p1 ? 1 : -1);
            expect(step, greaterThan(2));
          }
        }
      });
    }
  }

  testWidgets('the Life below stays where it is when the top one is taken', (
    tester,
  ) async {
    const size = Size(1920, 1080);
    await pump(tester, size, life: (_) => slots(5));
    final before = {
      for (final seat in PlayerSeat.values) seat: lifeOf(tester, seat),
    };
    await tester.pumpWidget(const SizedBox());
    await pump(tester, size, life: (_) => slots(4));
    for (final seat in PlayerSeat.values) {
      expect(lifeOf(tester, seat), before[seat]!.sublist(1));
    }
  });

  for (final size in const [Size(390, 844), Size(1920, 1080)]) {
    testWidgets('Life that is face up can be told and opened at $size', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, size, life: (_) => slots(5, open: {1, 3}));
      String nameOf(int i) => catalog.require('EX01-00${i + 2}').nameWithId;
      expect(
        find.bySemanticsLabel('Life: 5, face up: ${nameOf(1)}, ${nameOf(3)}'),
        findsNWidgets(2),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      for (final seat in PlayerSeat.values) {
        final cards = lifeOf(tester, seat);
        for (final i in [1, 3]) {
          // The part of it that sticks out from below the one on top.
          final edge = seat == .p1
              ? cards[i].bottomCenter - const Offset(0, 2)
              : cards[i].topCenter + const Offset(0, 2);
          await tester.tapAt(edge);
          await tester.pumpAndSettle();
          expect(find.byType(RealmDialog), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(RealmDialog),
              matching: find.textContaining(
                catalog.require('EX01-00${i + 2}').printedId,
              ),
            ),
            findsWidgets,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byType(RealmDialog), findsNothing);
        }
      }
      semantics.dispose();
    });
  }

  for (final size in const [
    Size(280, 653), // The outside of a phone that folds.
    Size(390, 844),
    Size(320, 568),
    Size(667, 375),
    Size(768, 1024),
    Size(1280, 800),
    Size(1920, 1080),
  ]) {
    testWidgets('a rested card stays in its place at $size', (tester) async {
      await pump(tester, size);
      for (final id in ['a2', 'a4', 'b2', 'b3', 'b5']) {
        final face = faceOf(tester, id);
        final place = rectOf(tester, 'corsair_card_$id').inflate(0.01);
        expect(place.expandToInclude(face), place);
        // It is hardly smaller, because its words have to be read, too.
        expect(face.height, greaterThan(place.height * 0.9));
      }
    });
  }

  for (final size in const [Size(1280, 800), Size(1920, 1080)]) {
    testWidgets('a line parts the Stage from the Characters at $size', (
      tester,
    ) async {
      await pump(tester, size);
      for (final (seat, stage, character) in [
        ('p1', 'corsair_card_stage', 'corsair_card_a1'),
        ('p2', 'zone_empty_stage', 'corsair_card_b1'),
      ]) {
        final line = rectOf(tester, 'corsair_zone_divider_$seat');
        final before = line.left - rectOf(tester, stage).right;
        final after = rectOf(tester, character).left - line.right;
        expect(before, greaterThanOrEqualTo(8));
        expect(after, closeTo(before, 0.01));
      }
      // It takes no room that the board does not have.
      final screen = Offset.zero & size;
      for (final trash in ['corsair_trash_p1', 'corsair_trash_p2']) {
        final place = rectOf(tester, trash);
        expect(screen.expandToInclude(place), screen);
      }
    });
  }

  testWidgets('no line is needed where the Characters have their own row', (
    tester,
  ) async {
    await pump(tester, const Size(390, 844));
    expect(_key('corsair_zone_divider_p1'), findsNothing);
  });

  for (final (size, textScale) in const [
    (Size(568, 320), 1.0),
    (Size(390, 844), 2.0),
    (Size(320, 568), 2.0),
    (Size(1280, 800), 2.0),
  ]) {
    testWidgets('everything can be reached at $size, text x$textScale', (
      tester,
    ) async {
      await pump(tester, size, textScale: textScale);
      for (final key in [
        'corsair_card_a5',
        'corsair_card_b5',
        'corsair_trash_p1',
        'corsair_trash_p2',
        'corsair_end_turn',
      ]) {
        await tester.ensureVisible(_key(key));
        await tester.pumpAndSettle();
        expect(_key(key).hitTestable(), findsOneWidget, reason: key);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [
    Size(320, 568),
    Size(390, 664), // An iPhone, with the bars of its browser.
    Size(844, 390),
    Size(1366, 650),
    Size(1920, 945), // A maximized browser on a 1080p monitor.
    Size(1920, 1080),
    Size(2560, 1440),
  ]) {
    testWidgets('nothing has to be scrolled at $size', (tester) async {
      await pump(tester, size);
      final hand = rectOf(tester, 'corsair_hand_sheet');
      final screen = Offset.zero & size;
      for (final key in [
        'corsair_card_b1',
        'corsair_card_a1',
        'corsair_trash_p1',
        'corsair_hand_h1',
        'corsair_end_turn',
      ]) {
        final place = rectOf(tester, key);
        expect(screen.expandToInclude(place), screen, reason: '$key $place');
      }
      expect(
        rectOf(tester, 'corsair_trash_p1').bottom,
        lessThanOrEqualTo(hand.top),
      );
    });
  }

  for (final (size, count) in const [
    (Size(1920, 1080), 5),
    (Size(1920, 1080), 12),
    (Size(1920, 1080), 20),
    (Size(1366, 650), 20),
    (Size(844, 390), 12),
    (Size(390, 844), 12),
    (Size(320, 568), 20),
    (Size(280, 653), 30),
  ]) {
    testWidgets('all $count cards of the hand are in sight at $size', (
      tester,
    ) async {
      await pump(tester, size, inHand: count);
      final screen = Offset.zero & size;
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      Rect card(int i) => rectOf(tester, 'corsair_hand_h$i');
      for (var i = 1; i <= count; i++) {
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(screen.expandToInclude(card(i)), screen);
        // What is in sight of it opens it, so that nothing covers it.
        await mouse.moveTo(card(i).centerLeft + const Offset(3, 0));
        await tester.pumpAndSettle();
        expect(screen.expandToInclude(card(i)), screen);
        for (final x in const [-0.95, 0.0, 0.95]) {
          expect(
            _key('corsair_hand_h$i').hitTestable(at: Alignment(x, 0)),
            findsOneWidget,
          );
        }
        // Its lower edge rises, but does not leave the pointer.
        await mouse.moveTo(card(i).bottomLeft + const Offset(3, 5));
        await tester.pumpAndSettle();
        expect(card(i).top, lessThan(rectOf(tester, 'corsair_hand_sheet').top));
      }
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      final step = card(2).left - card(1).left;
      expect(card(count).left - card(count - 1).left, closeTo(step, 0.01));
    });
  }

  for (final (still, target) in const [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets('a finger slides along the hand, still: $still, '
        'targets: $target', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      const size = Size(390, 844);
      await pump(
        tester,
        size,
        inHand: 12,
        prompt: target
            ? VisiblePrompt(
                SelectTargetsPrompt(
                  player: .p1,
                  sourceInstanceId: 'a1',
                  abilityId: 'example',
                  candidateInstanceIds: const ['h3', 'h7'],
                  minTargets: 1,
                  maxTargets: 1,
                  pendingEffect: const DrawCardsEffect(1),
                ),
              )
            : null,
      );
      TableActive now() =>
          tester.element(_key('corsair_hand_sheet')).read<TableCubit>().state
              as TableActive;
      Rect card(int i) => rectOf(tester, 'corsair_hand_h$i');
      bool isOpen(int i) => card(i + 1).left >= card(i).right - 0.01;
      final places = [for (var i = 1; i <= 12; i++) card(i).left + 8];
      final y = card(1).center.dy;

      final finger = await tester.startGesture(Offset(places[0], y));
      // One jump, there and back, and beyond the edge.
      for (final i in [7, 3, 11]) {
        await finger.moveTo(Offset(places[i - 1], y));
        await tester.pumpAndSettle();
        expect(isOpen(i), isTrue, reason: 'card $i');
        expect(card(i).left, lessThanOrEqualTo(places[i - 1]));
        expect(card(i).right, greaterThanOrEqualTo(places[i - 1]));
        expect(now().selectedHandInstanceId, target ? isNull : 'h$i');
      }
      await finger.moveTo(Offset(-20, y));
      await tester.pumpAndSettle();
      expect(isOpen(1), isTrue);
      await finger.moveTo(Offset(places[6], y));
      await finger.up();
      await tester.pumpAndSettle();
      // It stays open, to be used.
      expect(isOpen(7), isTrue);
      expect(now().selectedHandInstanceId, target ? isNull : 'h7');
      if (!target) {
        await tester.tapAt(card(2).centerLeft + const Offset(4, 0));
        await tester.pumpAndSettle();
        expect(isOpen(2), isTrue);
      }
      expect(tester.takeException(), isNull);
    });
  }

  test('the card that a finger opens lies below it', () {
    for (final room in [272.0, 382.0, 844.0, 1613.0]) {
      for (final width in [60.0, 115.0, 240.0]) {
        for (final count in [1, 2, 3, 5, 12, 20, 30]) {
          HandLayout layout(int? open) => HandLayout(
            room: room,
            cardWidth: width,
            count: count,
            open: open,
          );
          final resting = layout(null);
          if (!resting.isSqueezed || room < 2 * width) continue;
          for (var x = 0.0; x <= room; x += 2) {
            final open = resting.cardAt(x);
            final left = layout(open).lefts[open];
            final why = '$count of $width in $room at $x';
            expect(x, greaterThanOrEqualTo(left - 0.01), reason: why);
            expect(x, lessThanOrEqualTo(left + width + 5), reason: why);
          }
        }
      }
    }
  });

  testWidgets('a large card stays beside one that opens in a full hand', (
    tester,
  ) async {
    await pump(tester, const Size(1920, 1080), inHand: 12);
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    Rect card(int i) => rectOf(tester, 'corsair_hand_h$i');
    await mouse.moveTo(card(10).centerLeft + const Offset(3, 0));
    await tester.pump(CardPreviewHost.delay);
    await tester.pumpAndSettle();
    // The next one gets large while it is still on its way.
    for (final i in [11, 10, 9, 3]) {
      await mouse.moveTo(card(i).centerLeft + const Offset(3, 0));
      await tester.pump(CardPreviewHost.nextDelay);
      await tester.pump(CardPreviewHost.nextDelay);
      expect(_key('corsair_card_preview'), findsOneWidget);
      await tester.pumpAndSettle();
      final large = rectOf(tester, 'corsair_card_preview');
      expect(large.overlaps(card(i)), isFalse, reason: 'card $i');
    }
  });

  testWidgets('a card of a full hand that is asked about is seen whole', (
    tester,
  ) async {
    await pump(
      tester,
      const Size(1920, 1080),
      inHand: 20,
      prompt: const VisiblePrompt(
        ChooseOptionPrompt(
          player: .p1,
          sourceInstanceId: 'a1',
          abilityId: 'example',
          controller: .p1,
          labels: ['Top', 'Bottom'],
          options: [
            [DrawCardsEffect(1)],
            [DrawCardsEffect(2)],
          ],
          targetId: 'h8',
        ),
      ),
    );
    Rect card(int i) => rectOf(tester, 'corsair_hand_h$i');
    expect(card(9).left, greaterThanOrEqualTo(card(8).right));
    expect(card(8).top, lessThan(card(9).top));
    expect(card(20).right, lessThanOrEqualTo(1920));
  });

  testWidgets('cards are large on a monitor', (tester) async {
    await pump(tester, const Size(1920, 1080));
    expect(rectOf(tester, 'corsair_card_a1').width, greaterThan(190));
    expect(rectOf(tester, 'corsair_hand_h1').width, greaterThan(235));
  });

  for (final (size, picture) in const [
    (Size(1920, 945), 420),
    (Size(1366, 650), 300),
    (Size(844, 390), 160),
    (Size(620, 800), 240),
    (Size(390, 844), 200),
  ]) {
    testWidgets('a card gets large while the mouse rests on it at $size', (
      tester,
    ) async {
      await pump(tester, size);
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      for (final id in ['card_a1', 'card_b5', 'hand_h1', 'hand_h4']) {
        final card = rectOf(tester, 'corsair_$id');
        await mouse.moveTo(Offset.zero);
        await tester.pump(const Duration(seconds: 1));
        expect(_key('corsair_card_preview'), findsNothing);
        // Not while the pointer only passes.
        await mouse.moveTo(card.center);
        await tester.pump(const Duration(milliseconds: 100));
        expect(_key('corsair_card_preview'), findsNothing);
        await tester.pump(CardPreviewHost.delay);
        expect(tester.takeException(), isNull);

        final preview = rectOf(tester, 'corsair_card_preview');
        expect(
          (Offset.zero & size).expandToInclude(preview),
          Offset.zero & size,
        );
        final large = find.descendant(
          of: _key('corsair_card_preview'),
          matching: find.byType(LargeCard),
        );
        expect(tester.getSize(large).width, greaterThan(picture));
        // Beside the card that it is about, where there is room.
        if (size.width > 1300) expect(preview.overlaps(card), isFalse);
      }
      // The next card needs no wait.
      await mouse.moveTo(rectOf(tester, 'corsair_hand_h1').center);
      await tester.pump(CardPreviewHost.nextDelay);
      await tester.pump();
      expect(_key('corsair_card_preview'), findsOneWidget);
    });
  }

  for (final size in const [Size(1366, 650), Size(390, 844)]) {
    testWidgets('a large card shows its upgrades and a long text at $size', (
      tester,
    ) async {
      final long = 'A long rules text that goes on. ' * 40;
      final better = upgradedCard(
        CardDefinition(
          id: 'VOY-009',
          name: 'Example Captain',
          type: .character,
          colors: const {.red},
          cost: 4,
          power: 5000,
          effectText: long,
        ),
        [
          for (final upgrade in standardUpgrades)
            if (const {'power', 'cost', 'rush'}.contains(upgrade.id)) upgrade,
        ],
      );
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF0B6E4F,
          ),
          home: CardPreviewHost(
            child: Align(
              alignment: .topLeft,
              child: PreviewOnHover(
                card: PreviewedCard(
                  definition: better,
                  words: const GameWords(),
                ),
                child: const SizedBox(width: 100, height: 140),
              ),
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: Offset(size.width - 5, 600));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(const Offset(50, 70));
      await tester.pump(CardPreviewHost.delay);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final preview = _key('corsair_card_preview');
      Finder within(Finder finder) =>
          find.descendant(of: preview, matching: finder);
      expect(within(find.text('Cost 3 · Power 6000 · +Rush')), findsOneWidget);
      expect(within(find.text('+RUSH')), findsOneWidget);
      // The frame is around the picture, and covers nothing of it.
      final frame = tester.getRect(within(_key('corsair_preview_frame')));
      final picture = tester.getRect(within(find.byType(LargeCard)));
      expect(frame.deflate(5), rectMoreOrLessEquals(picture));
      expect((Offset.zero & size).contains(frame.topLeft), isTrue);
      expect((Offset.zero & size).contains(frame.bottomRight), isTrue);
      // The upgrades are apart from it, and all of them are to be seen.
      for (final part in [
        _cardText(long),
        for (final (:name, :text) in better.upgradeNotes) ...[
          find.text(name),
          _cardText(text),
        ],
      ]) {
        final text = within(part);
        expect(switch (tester.widget(text)) {
          Text(:final maxLines) || EffectText(:final maxLines) => maxLines,
          _ => 0,
        }, isNull);
        expect(tester.getRect(text).bottom, lessThanOrEqualTo(size.height));
      }
    });
  }

  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    Size(844, 390),
    Size(1366, 650),
    Size(1920, 1080),
    Size(2560, 1440),
  ]) {
    testWidgets('the deck and the trash show a whole card at $size', (
      tester,
    ) async {
      await pump(tester, size);
      final piles = find.byType(CardPile);
      expect(piles, findsNWidgets(4));
      for (final pile in piles.evaluate()) {
        final box = tester.getSize(find.byWidget(pile.widget));
        // The cards below the top one stick out by 4.
        expect(
          (box.height - 4) / (box.width - 4),
          closeTo(BoardCardTile.ratio, 0.001),
        );
      }
      // On top of each other, they are as high as a card in play.
      if (size.width >= 1920) {
        expect(
          rectOf(tester, 'corsair_trash_p1').bottom -
              tester.getRect(piles.at(2)).top,
          closeTo(rectOf(tester, 'corsair_card_a1').height, 6),
        );
      }
    });
  }

  // Reported on 2026-12-29: only the picture of the card was in the trash.
  group('a card of a voyage has its frame and its text', () {
    final printed = catalog.require('EX01-004');
    final own = CardDefinition(
      id: 'VOY-001',
      name: 'Example Giant',
      type: .character,
      colors: const {.red},
      cost: 7,
      power: 11000,
    ).asCustom(pictured: printed);
    final better = upgradedCard(printed, const [
      CardUpgrade(
        id: 'clever',
        name: 'Clever',
        text: 'Draw 1 card.',
        replacedText: 'Draw 1 card.',
      ),
    ]);
    final cards = CardCatalog.merge([
      ...catalog.packs,
      CardPackManifest(
        packId: 'voyage',
        name: 'Voyage',
        version: '1',
        cards: [own, better],
      ),
    ]);

    Finder inside(Finder place, String key) =>
        find.descendant(of: place, matching: _key(key));

    for (final size in const [
      Size(280, 653),
      Size(390, 844),
      Size(667, 375),
      Size(1920, 1080),
    ]) {
      for (final brightness in Brightness.values) {
        testWidgets('in the trash at $size in ${brightness.name}', (
          tester,
        ) async {
          Future<void> show(List<String> trash) => pump(
            tester,
            size,
            brightness: brightness,
            cards: cards,
            trash: trash,
          );
          await show(['EX01-004']);
          final plain = {
            for (final seat in PlayerSeat.values)
              seat: rectOf(tester, 'corsair_trash_${seat.name}'),
          };
          expect(_key('corsair_custom_border'), findsNothing);

          for (final (card, mark) in [
            (own, _key('corsair_tile_name')),
            (better, find.text('CLEVER')),
          ]) {
            await tester.pumpWidget(const SizedBox());
            await show(['EX01-009', card.id]);
            for (final seat in PlayerSeat.values) {
              final pile = _key('corsair_trash_${seat.name}');
              expect(tester.getRect(pile), plain[seat]);
              final frame = tester.getRect(
                inside(pile, 'corsair_custom_border'),
              );
              final face = tester.getRect(
                find.descendant(of: pile, matching: find.byType(CardFace)),
              );
              expect(frame.width, moreOrLessEquals(face.width, epsilon: 0.1));
              expect(frame.height, moreOrLessEquals(face.height, epsilon: 0.1));
              expect(find.descendant(of: pile, matching: mark), findsOneWidget);
            }
          }

          // Only the top one counts.
          await tester.pumpWidget(const SizedBox());
          await show([own.id, 'EX01-009']);
          expect(_key('corsair_custom_border'), findsNothing);
        });
      }
    }

    testWidgets('also in Life that is face up, and only there', (tester) async {
      await pump(
        tester,
        const Size(1920, 1080),
        cards: cards,
        life: (_) => [
          for (final (i, id) in [null, own.id, 'EX01-002', null].indexed)
            ProjectedLifeSlot(
              instanceId: 'life_$i',
              faceUp: id != null,
              cardId: id,
            ),
        ],
      );
      for (final i in [0, 1]) {
        final life = _key('corsair_life_column').at(i);
        expect(inside(life, 'corsair_custom_border'), findsOneWidget);
        expect(
          find.descendant(of: life, matching: _key('corsair_tile_name')),
          findsOneWidget,
        );
      }
    });
  });

  String shownName(WidgetTester tester) => tester
      .widget<CardPreview>(_key('corsair_card_preview'))
      .card
      .definition
      .id;

  for (final brightness in Brightness.values) {
    testWidgets('the top of a trash gets large, and so do the cards in it, in '
        '${brightness.name}', (tester) async {
      final repo = await pump(
        tester,
        const Size(1920, 1080),
        brightness: brightness,
        cardArtBuilder: (_, card, _) =>
            SizedBox.expand(key: ValueKey('art_${card.id}')),
      );
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      for (final seat in ['p2', 'p1']) {
        await mouse.moveTo(rectOf(tester, 'corsair_trash_$seat').center);
        await tester.pump(CardPreviewHost.delay);
        await tester.pump();
        expect(shownName(tester), 'EX01-004');
        // A click opens it, as always.
        final at = rectOf(tester, 'corsair_trash_$seat').center;
        await mouse.down(at);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(_key('corsair_trash_dialog'), findsOneWidget);
        expect(_key('corsair_trash_card_${seat}_trash'), findsOneWidget);
        await tester.tap(_key('corsair_trash_close'));
        await tester.pumpAndSettle();
        await mouse.moveTo(Offset.zero);
        await tester.pump(const Duration(seconds: 1));
        expect(_key('corsair_card_preview'), findsNothing);
      }

      // Another card gets on top while the pointer rests there.
      final at = rectOf(tester, 'corsair_trash_p1').center;
      await mouse.moveTo(at);
      await tester.pump(CardPreviewHost.delay);
      final state = midGame(catalog, 'layout');
      repo.emit(
        MatchSnapshotMessage(
          state: ProjectedGameState.fromJson({
            ...state.toJson(),
            'sequence': state.sequence + 1,
            'p1': {
              ...state.p1.toJson(),
              'trash': [
                for (final card in [
                  ...state.p1.trash,
                  CardInstance(instanceId: 'newer', cardId: 'EX01-009'),
                ])
                  card.toJson(),
              ],
            },
          }),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      expect(shownName(tester), 'EX01-009');

      // The cards in it get large, too.
      await mouse.down(at);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(_key('corsair_trash_dialog'), findsOneWidget);
      expect(_key('corsair_card_preview'), findsNothing);
      for (final (id, card) in [
        ('p1_trash', 'EX01-004'),
        ('newer', 'EX01-009'),
      ]) {
        await mouse.moveTo(rectOf(tester, 'corsair_trash_card_$id').center);
        await tester.pump(CardPreviewHost.delay);
        await tester.pump();
        expect(shownName(tester), card);
        expect(
          find.descendant(
            of: _key('corsair_card_preview'),
            matching: _key('art_$card'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }

      // It is in nobody's way: a click beside the trash still closes it.
      await mouse.moveTo(const Offset(5, 5));
      await mouse.down(const Offset(5, 5));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(_key('corsair_trash_dialog'), findsNothing);
      expect(_key('corsair_card_preview'), findsNothing);
    });
  }

  testWidgets('the first card in a trash gets large below the pointer, and is '
      'gone with it', (tester) async {
    final repo = await pump(tester, const Size(1280, 800));
    var sequence = midGame(catalog, 'layout').sequence;
    Future<void> trash(List<CardInstance> cards) async {
      final state = midGame(catalog, 'layout');
      repo.emit(
        MatchSnapshotMessage(
          state: ProjectedGameState.fromJson({
            ...state.toJson(),
            'sequence': ++sequence,
            'p1': {
              ...state.p1.toJson(),
              'trash': [for (final card in cards) card.toJson()],
            },
          }),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(CardPreviewHost.delay);
      await tester.pump();
    }

    await trash(const []);
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(rectOf(tester, 'corsair_trash_p1').center);
    await tester.pump(CardPreviewHost.delay * 2);
    expect(_key('corsair_card_preview'), findsNothing);
    await trash([CardInstance(instanceId: 'first', cardId: 'EX01-009')]);
    expect(shownName(tester), 'EX01-009');
    await trash(const []);
    expect(_key('corsair_card_preview'), findsNothing);
  });

  testWidgets('a card that is gone is no longer shown', (tester) async {
    final repo = await pump(tester, const Size(1280, 800));
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(rectOf(tester, 'corsair_hand_h4').center);
    await tester.pump(CardPreviewHost.delay);
    expect(_key('corsair_card_preview'), findsOneWidget);
    final state = midGame(catalog, 'layout');
    repo.emit(
      MatchSnapshotMessage(
        state: ProjectedGameState.fromJson({
          ...state.toJson(),
          'sequence': state.sequence + 1,
          'p1': {...state.p1.toJson(), 'visibleHand': const <Object?>[]},
        }),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.pumpAndSettle();
    expect(_key('corsair_hand_h4'), findsNothing);
    expect(_key('corsair_card_preview'), findsNothing);
  });

  testWidgets('a spectator sees who both players are at every size', (
    tester,
  ) async {
    for (final size in const [Size(390, 844), Size(844, 390)]) {
      final repo = await pump(tester, size);
      final state = midGame(catalog, 'layout');
      repo.emit(
        MatchSnapshotMessage(
          state: ProjectedGameState.fromJson({
            ...state.toJson(),
            'sequence': state.sequence + 1,
            'viewer': ViewerRole.spectator.name,
            'p1': {...state.p1.toJson(), 'visibleHand': null},
          }),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final text in ['Alpha', 'Beta']) {
        expect(find.text(text).hitTestable(), findsOneWidget, reason: text);
      }
      expect(find.bySemanticsLabel(RegExp('^Hand: ')), findsNWidgets(2));
      expect(_key('corsair_energy_p1'), findsOneWidget);
      expect(_key('corsair_end_turn'), findsNothing);
    }
  });

  testWidgets('a long card name has its two lines on a small phone', (
    tester,
  ) async {
    await pump(tester, const Size(360, 700));
    await tester.tap(_key('corsair_card_a1'));
    await tester.pumpAndSettle();
    final title = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: _key('corsair_prompt_step_title'),
        matching: find.byType(RichText),
        matchRoot: true,
      ),
    );
    expect(title.text.toPlainText(), contains('EX01'));
    expect(title.didExceedMaxLines, isFalse);
    expect(
      title.size.height,
      greaterThanOrEqualTo(title.getMaxIntrinsicHeight(title.size.width)),
    );
  });

  testWidgets('the size of the other hand is a number everywhere', (
    tester,
  ) async {
    for (final size in const [
      Size(1920, 945),
      Size(1366, 650),
      Size(844, 390),
      Size(390, 844),
      Size(320, 568),
    ]) {
      await pump(tester, size);
      final hand = find.bySemanticsLabel('Hand: 4');
      expect(hand, findsOneWidget);
      // The number is always there, and the word where there are no cards.
      expect(
        find.descendant(of: hand, matching: find.text('4')).hitTestable(),
        findsOneWidget,
        reason: '$size',
      );
      expect(
        find.text('Hand').hitTestable(),
        size.width > 1000 ? findsNothing : findsOneWidget,
        reason: '$size',
      );
      if (size.width > 1000) {
        // A back for each card, beside the ones that are elsewhere.
        final backs = find.descendant(
          of: find.bySemanticsLabel('Hand: 4'),
          matching: find.byType(CardBackTile),
        );
        expect(backs, findsNWidgets(4));
      }
    }
  });

  testWidgets('an extra turn is told before it starts', (tester) async {
    for (final size in const [Size(390, 844), Size(1920, 945)]) {
      final repo = await pump(tester, size);
      expect(_key('corsair_extra_turn'), findsNothing);
      final state = midGame(catalog, 'layout');
      repo.emit(
        MatchSnapshotMessage(
          state: ProjectedGameState.fromJson({
            ...state.toJson(),
            'sequence': state.sequence + 1,
            'nextTurnOf': state.activePlayer.name,
          }),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_key('corsair_extra_turn').hitTestable(), findsOneWidget);
    }
  });

  group('what went wrong on a phone', () {
    MatchActionRejectedMessage refusal([
      String message =
          'An effect keeps Example Captain (EX01-001) from attacking.',
    ]) => MatchActionRejectedMessage(
      code: .cannotAttackNow,
      message: message,
      currentSequence: midGame(catalog, 'layout').sequence,
    );
    final note = _key('corsair_error_banner');
    Map<String, Rect> places(WidgetTester tester) => {
      for (final name in [
        for (final id in [..._p1Characters, ..._p2Characters])
          'corsair_card_$id',
        'corsair_hand_sheet',
        'corsair_end_turn',
      ])
        name: rectOf(tester, name),
    };

    for (final (size, textScale) in const [
      (Size(280, 653), 1.0),
      (Size(390, 844), 1.0),
      (Size(390, 844), 1.3),
    ]) {
      testWidgets('is between the boards and moves nothing on $size with text '
          '× $textScale', (tester) async {
        final repo = await pump(tester, size, textScale: textScale);
        final before = places(tester);
        repo.emit(refusal());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(places(tester), before);
        final rect = tester.getRect(note);
        expect((Offset.zero & size).expandToInclude(rect), Offset.zero & size);
        // It covers the power of no own card, and not the opponent's Leader.
        final own = before['corsair_card_a1']!;
        final theirs = before['corsair_card_b1']!;
        expect(rect.bottom, lessThan(own.top + 6));
        expect(rect.top, greaterThan(theirs.center.dy));
        // A tap on its words is enough.
        await tester.tap(find.textContaining('An effect keeps'));
        await tester.pumpAndSettle();
        expect(note, findsNothing);
        expect(places(tester), before);
      });
    }

    testWidgets('goes away by itself, and a new one has all of its time', (
      tester,
    ) async {
      final repo = await pump(tester, const Size(390, 844));
      repo.emit(refusal('One.'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      repo.emit(refusal('Two.'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Two.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(note, findsNothing);
    });

    testWidgets('has all of its time again if the same thing is refused', (
      tester,
    ) async {
      // On a wide page, too.
      for (final size in const [Size(390, 844), Size(1280, 800)]) {
        final repo = await pump(tester, size);
        for (var i = 0; i < 2; i++) {
          repo.emit(refusal('No.'));
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 3));
          expect(note, findsOneWidget, reason: '$size');
        }
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(note, findsNothing, reason: '$size');
      }
    });

    testWidgets('is above a question, and moves nothing of it', (tester) async {
      final repo = await pump(
        tester,
        const Size(390, 844),
        prompt: const VisiblePrompt(
          ChooseOptionPrompt(
            player: .p1,
            sourceInstanceId: 'a1',
            abilityId: 'example',
            controller: .p1,
            labels: ['Top', 'Bottom'],
            options: [
              [DrawCardsEffect(1)],
              [DrawCardsEffect(2)],
            ],
          ),
        ),
      );
      final answers = [find.text('Top'), find.text('Bottom')];
      final before = [for (final answer in answers) tester.getRect(answer)];
      repo.emit(refusal());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect([for (final answer in answers) tester.getRect(answer)], before);
      expect(tester.getRect(note).bottom, lessThan(before.first.top));
      for (final answer in answers) {
        expect(answer.hitTestable(), findsOneWidget);
      }
      await tester.tap(_key('corsair_dismiss_error'));
      await tester.pumpAndSettle();
      expect(note, findsNothing);
    });

    testWidgets('stays for people who use a screen reader', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final repo = await pump(tester, const Size(390, 844));
      repo.emit(refusal());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      expect(note, findsOneWidget);
    });

    testWidgets('stays if the match cannot go on', (tester) async {
      final repo = await pump(tester, const Size(390, 844));
      // A refusal before it does not make it a short one.
      repo.emit(refusal());
      await tester.pumpAndSettle();
      repo.emit(const MatchClosedMessage());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      expect(note, findsOneWidget);
      expect(find.textContaining('has left the table'), findsOneWidget);
    });
  });

  testWidgets('a long error leaves the buttons in a low column', (
    tester,
  ) async {
    const size = Size(844, 390);
    final repo = await pump(tester, size);
    repo
      ..emit(const MatchPresenceMessage(seat: .p2, connected: false))
      ..emit(
        MatchActionRejectedMessage(
          code: .notYourTurn,
          message: 'This could not be sent, for a long reason. ' * 6,
          currentSequence: midGame(catalog, 'layout').sequence,
        ),
      );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_key('corsair_error_banner').hitTestable(), findsOneWidget);
    expect(_key('corsair_dismiss_error').hitTestable(), findsOneWidget);
    expect(_key('corsair_end_turn').hitTestable(), findsOneWidget);
  });

  for (final (size, scale) in const [
    (Size(667, 375), 2.0),
    (Size(844, 390), 2.0),
    (Size(320, 568), 2.0),
    (Size(1280, 800), 2.0),
  ]) {
    testWidgets('an error cuts off no button at $size with text x$scale', (
      tester,
    ) async {
      final repo = await pump(tester, size, textScale: scale);
      repo
        ..emit(const MatchPresenceMessage(seat: .p2, connected: false))
        ..emit(
          MatchActionRejectedMessage(
            code: .notYourTurn,
            message: 'This could not be sent, for a long reason. ' * 6,
            currentSequence: midGame(catalog, 'layout').sequence,
          ),
        );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final missed = await controlsOutOfReach(tester.pumpAndSettle);
      // The cards of a hand overlap on purpose, and have other names.
      for (final name in [
        'corsair_dismiss_error',
        'corsair_energy_pool',
        'corsair_end_turn',
        'corsair_table_menu',
      ]) {
        expect(_key(name), findsOneWidget);
        expect(missed, isNot(contains(name)));
      }
    });
  }

  testWidgets('a small phone with large text keeps the Energy in its bar', (
    tester,
  ) async {
    await pump(tester, const Size(320, 568), textScale: 2);
    // It was played this turn, so there is a note on why it can do nothing.
    await tester.tap(_key('corsair_card_a2'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_key('corsair_status_note'), findsOneWidget);
    expect(
      rectOf(tester, 'corsair_energy_p1').right,
      lessThan(rectOf(tester, 'corsair_energy_pool').left),
    );
  });

  testWidgets('a phone tells what waits, and keeps the Energy in sight', (
    tester,
  ) async {
    final repo = await pump(tester, const Size(390, 844));
    // A Character that was played this turn can do nothing.
    await tester.tap(_key('corsair_card_a2'));
    await tester.pumpAndSettle();
    expect(_key('corsair_status_note').hitTestable(), findsOneWidget);
    // Both lines can be read: nothing is cut off, or made much smaller to fit.
    for (final text in [
      _key('corsair_status_note'),
      _key('corsair_prompt_step_title'),
      _key('corsair_energy_p1'),
    ]) {
      final box = tester.renderObject<RenderBox>(text);
      expect(tester.getRect(text).width, greaterThan(box.size.width * 0.85));
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.descendant(
                of: text,
                matching: find.byType(RichText),
                matchRoot: true,
              ),
            )
            .didExceedMaxLines,
        isFalse,
      );
    }

    final state = midGame(catalog, 'layout');
    repo.emit(
      MatchSnapshotMessage(
        state: ProjectedGameState.fromJson({
          ...state.toJson(),
          'sequence': state.sequence + 1,
          'pendingTriggers': [
            const ProjectedPendingTrigger(
              controller: .p2,
              abilityId: 'hidden',
              trigger: .onPlay,
            ).toJson(),
          ],
        }),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_show_triggers'));
    await tester.pumpAndSettle();
    expect(_key('corsair_trigger_chip_0'), findsOneWidget);
  });

  for (final size in const [
    Size(844, 390),
    Size(1366, 650),
    Size(1920, 945),
    Size(390, 664),
  ]) {
    testWidgets('nothing covers a card, also while a player speaks, at $size', (
      tester,
    ) async {
      final repo = await pump(tester, size);
      for (final seat in PlayerSeat.values) {
        repo.emit(
          MatchEmoteMessage(seat: seat, emote: .wellPlayed, sentAtMs: 1),
        );
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final cards = [
        for (final id in [..._p1Characters, ..._p2Characters])
          rectOf(tester, 'corsair_card_$id'),
        rectOf(tester, 'corsair_hand_sheet'),
      ];
      for (final key in [
        'corsair_emote_pill_p1',
        'corsair_emote_pill_p2',
        'corsair_turn_status',
        'corsair_end_turn',
        'corsair_combat_log',
      ]) {
        final place = rectOf(tester, key);
        for (final card in cards) {
          expect(place.overlaps(card), isFalse, reason: '$key $place $card');
        }
      }
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  }

  for (final size in const [Size(1366, 650), Size(390, 844)]) {
    testWidgets('the hand and a trash can be sorted at $size', (tester) async {
      final repo = await pump(tester, size);
      Future<void> tap(String key) async {
        await tester.tap(_key(key));
        await tester.pumpAndSettle();
      }

      List<int> costs() {
        final hand = midGame(catalog, 'layout').p1.visibleHand!.toList()
          ..sort((a, b) {
            double left(CardInstance card) =>
                rectOf(tester, 'corsair_hand_${card.instanceId}').left;
            return left(a).compareTo(left(b));
          });
        return [for (final card in hand) catalog.require(card.cardId).cost!];
      }

      final drawn = costs();
      final sorted = [...drawn]..sort();
      expect(drawn, isNot(sorted));
      await tap(size.width > 600 ? 'corsair_hand_sort' : 'corsair_table_menu');
      await tap('corsair_hand_sort_cost');
      expect(costs(), sorted);
      if (size.width > 600) expect(find.text('Cost'), findsOneWidget);

      // It stays on for a card that comes later: the cheapest goes first.
      final state = midGame(catalog, 'layout');
      final cheapest = catalog.search().where(
        (card) => card.type != .leader && card.cost! <= sorted.first,
      );
      final cheap = cheapest.reduce(
        (a, b) => a.cost! < b.cost! || a.name.compareTo(b.name) < 0 ? a : b,
      );
      repo.emit(
        MatchSnapshotMessage(
          state: ProjectedGameState.fromJson({
            ...state.toJson(),
            'sequence': state.sequence + 1,
            'p1': {
              ...state.p1.toJson(),
              'visibleHand': [
                for (final card in [
                  ...state.p1.visibleHand!,
                  CardInstance(instanceId: 'drawn', cardId: cheap.id),
                ])
                  card.toJson(),
              ],
            },
          }),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      expect(costs(), sorted);
      expect(
        rectOf(tester, 'corsair_hand_drawn').left,
        lessThan(
          state.p1.visibleHand!
              .map((c) => rectOf(tester, 'corsair_hand_${c.instanceId}').left)
              .reduce(math.min),
        ),
      );
      // Nobody else learns of it.
      expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);

      // The next trash opens as the last one was left.
      await tap('corsair_trash_p2');
      await tap('corsair_trash_sort_type');
      await tap('corsair_trash_close');
      await tap('corsair_trash_p1');
      expect(
        tester.widget<RealmChip>(_key('corsair_trash_sort_type')).selected,
        isTrue,
      );
    });
  }

  for (final size in const [
    Size(1920, 1080),
    Size(1280, 560),
    Size(390, 844),
    Size(844, 390),
  ]) {
    testWidgets('a chosen card can be let go without using it at $size', (
      tester,
    ) async {
      final repo = await pump(tester, size);
      bool isChosen(String key) =>
          tester.widget<BoardCardTile>(_key(key)).selected;
      final ground = rectOf(tester, 'corsair_table_ground');
      // Not at the top, where the way back reaches into the corner of the page.
      final ways = <String, Future<void> Function(String card)>{
        'beside the cards': (_) =>
            tester.tapAt(ground.bottomLeft + const Offset(1, -1)),
        'right-click beside the cards': (_) => tester.tapAt(
          ground.bottomLeft + const Offset(1, -1),
          buttons: kSecondaryButton,
        ),
        'right-click on it': (card) =>
            tester.tap(_key(card), buttons: kSecondaryButton),
        'button': (card) => tester.tap(
          // On a small page, a card on the board has no such button.
          _key('corsair_unselect').evaluate().isEmpty
              ? _key(card)
              : _key('corsair_unselect'),
        ),
        // The button is gone then, and the keys still have to work.
        'Esc': (_) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      };
      for (final card in ['corsair_hand_h2', 'corsair_card_a1']) {
        for (final MapEntry(key: way, value: letGo) in ways.entries) {
          await tester.tap(_key(card));
          await tester.pumpAndSettle();
          expect(isChosen(card), isTrue, reason: '$card, $way');
          if (size.height >= 600 && size.width > size.height ||
              card == 'corsair_hand_h2') {
            expect(_key('corsair_unselect').hitTestable(), findsOneWidget);
          }
          await letGo(card);
          await tester.pumpAndSettle();
          expect(isChosen(card), isFalse, reason: '$card, $way');
          expect(_key('corsair_unselect'), findsNothing);
        }
      }
      expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
    });
  }

  // A panel that jumps is clumsy to read, and its button is easy to miss.
  for (final size in const [Size(1920, 1080), Size(1280, 720)]) {
    testWidgets('the panel stays in place while cards are chosen at $size', (
      tester,
    ) async {
      final repo = await pump(tester, size);
      // The one button beside the table.
      Rect button() => tester.getRect(
        find.byWidgetPredicate(
          (widget) => const [
            ValueKey('corsair_end_turn'),
            ValueKey('corsair_pass_counter'),
          ].contains(widget.key),
        ),
      );
      Future<void> expectStill(List<String> cards) async {
        final before = button();
        for (final card in cards) {
          await tester.tap(_key(card));
          await tester.pumpAndSettle();
          final unselect = _key('corsair_unselect');
          expect(unselect.hitTestable(), findsOneWidget, reason: card);
          expect(button(), before, reason: card);
          expect(
            tester.getRect(unselect).right,
            lessThan(before.left),
            reason: card,
          );
          await tester.tap(unselect);
          await tester.pumpAndSettle();
          expect(button(), before, reason: card);
        }
      }

      await expectStill([
        'corsair_hand_h2',
        'corsair_card_a1',
        'corsair_card_a2',
        'corsair_card_a3',
      ]);

      repo.emit(
        MatchSnapshotMessage(
          state: midGame(
            catalog,
            'layout',
            battle: const ActiveBattle(
              attackerSeat: .p2,
              attackerInstanceId: 'b2',
              defenderSeat: .p1,
              targetInstanceId: 'a2',
              step: .counter,
            ),
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      final pass = rectOf(tester, 'corsair_pass_counter');
      await tester.tap(_key('corsair_hand_h2'));
      await tester.pumpAndSettle();
      expect(_key('corsair_play_counter').hitTestable(), findsOneWidget);
      expect(rectOf(tester, 'corsair_pass_counter'), pass);
      await tester.tap(_key('corsair_unselect'));
      await tester.pumpAndSettle();
      await expectStill(['corsair_hand_h2']);
    });
  }

  // It may cover the player's own board, where nothing can be chosen for it.
  for (final size in const [
    Size(320, 568),
    Size(390, 664),
    Size(667, 375),
    Size(844, 390),
  ]) {
    testWidgets('a chosen card of the hand can be read and played at $size', (
      tester,
    ) async {
      await pump(tester, size);
      expect(_key('corsair_selection_tray'), findsNothing);
      await tester.tap(_key('corsair_hand_h2'));
      await tester.pumpAndSettle();
      final tray = rectOf(tester, 'corsair_selection_tray');
      expect(tray.overlaps(rectOf(tester, 'corsair_hand_h2')), isFalse);
      expect(tray.top, greaterThan(0));
      expect(_key('corsair_play_card').hitTestable(), findsOneWidget);
    });
  }

  for (final size in const [
    Size(320, 568),
    Size(390, 664),
    Size(390, 844),
    Size(844, 390),
  ]) {
    testWidgets('a chosen card on the board leaves the others free at $size', (
      tester,
    ) async {
      await pump(tester, size);
      final p1Leader = midGame(catalog, 'layout').p1.leader.instanceId;
      for (final chosen in ['a1', 'a3', 'a5', p1Leader]) {
        await tester.tap(_key('corsair_card_$chosen'));
        await tester.pumpAndSettle();
        final tray = rectOf(tester, 'corsair_selection_tray');
        for (final id in [..._p2Characters, ..._p1Characters, p1Leader]) {
          final card = rectOf(tester, 'corsair_card_$id');
          expect(
            tray.overlaps(card),
            isFalse,
            reason: '$chosen $id $card $tray',
          );
        }
        expect(tray.overlaps(rectOf(tester, 'corsair_end_turn')), isFalse);
        await tester.tap(_key('corsair_card_$chosen'));
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets('Energy can be counted, and is told to screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, const Size(390, 844));
    // Active, of all in play: also the rested and what cards have.
    expect(tester.widget<Text>(_key('corsair_energy_p1')).data, '3/8');
    expect(
      tester.widget<Text>(_key('corsair_energy_p2')).data,
      matches(r'^3/\d+$'),
    );
    expect(
      find.byTooltip(
        'Energy: 3 active, 2 rested, 3 attached to cards, 2 left in its deck',
      ),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(
        find.ancestor(
          of: _key('corsair_energy_p1'),
          matching: find.byType(RealmTooltip),
        ),
      ),
      isSemantics(
        tooltip:
            'Energy: 3 active, 2 rested, 3 attached to cards, '
            '2 left in its deck',
      ),
    );
    expect(find.text('Your turn'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
    'cards that can be chosen have a sign, and the others step back',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, const Size(390, 844));
      BoardCardTile tileOf(String key) => tester.widget(_key(key));
      SignStyle? signOf(String key) => tester
          .widgetList<SignArt>(
            find.descendant(of: _key(key), matching: _key('corsair_tile_cue')),
          )
          .firstOrNull
          ?.style;
      String labelOf(String key) => tester.getSemantics(_key(key)).label;
      // What can be done at any time covers no picture.
      expect(tileOf('corsair_hand_h2').highlighted, isTrue);
      expect(labelOf('corsair_hand_h2'), contains('playable'));
      expect(signOf('corsair_hand_h2'), isNull);
      expect(tileOf('corsair_hand_h4').highlighted, isFalse);
      expect(tileOf('corsair_card_a1').highlighted, isTrue);
      expect(labelOf('corsair_card_a1'), contains('can attack'));
      expect(tileOf('corsair_card_a2').highlighted, isFalse);

      await tester.tap(_key('corsair_card_a1'));
      await tester.pumpAndSettle();
      expect(signOf('corsair_card_a1'), SignStyle.stickerChosen);
      expect(signOf('corsair_card_b1'), isNull);
      expect(tileOf('corsair_card_b1').faded, isTrue);
      expect(signOf('corsair_card_b2'), SignStyle.stickerTarget);
      expect(tileOf('corsair_card_b2').faded, isFalse);
      expect(labelOf('corsair_card_b2'), contains('legal target'));
      semantics.dispose();
    },
  );

  testWidgets(
    'cards that cannot be played are dark, but only in the own turn',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final repo = await pump(tester, const Size(1920, 1080));
      Set<String> handWhere(bool Function(BoardCardTile tile) isSo) => {
        for (final id in ['h1', 'h2', 'h3', 'h4'])
          if (isSo(tester.widget(_key('corsair_hand_$id')))) id,
      };
      Future<void> show(ActiveBattle? battle, {int? energy}) async {
        final state = midGame(catalog, 'layout', battle: battle).toJson();
        if (energy != null) {
          (state['p1']! as Map<String, Object?>)['activeEnergy'] = energy;
        }
        repo.emit(
          MatchSnapshotMessage(
            state: ProjectedGameState.fromJson(state),
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
          ),
        );
        await tester.pumpAndSettle();
      }

      // They cost 2, 1, 3, and 7, and there are 3 Energy.
      expect(handWhere((tile) => tile.dimmed), {'h4'});
      expect(handWhere((tile) => tile.lacksEnergy), {'h4'});
      expect(
        tester.getSemantics(_key('corsair_hand_h4')).label,
        contains('not enough Energy'),
      );

      await show(null, energy: 1);
      expect(handWhere((tile) => tile.dimmed), {'h1', 'h3', 'h4'});
      expect(handWhere((tile) => tile.lacksEnergy), {'h1', 'h3', 'h4'});

      // The own attack changes nothing about what is too expensive.
      ActiveBattle attackOf(PlayerSeat seat, BattleStep step) => ActiveBattle(
        attackerSeat: seat,
        attackerInstanceId: seat == .p1 ? 'a1' : 'b1',
        defenderSeat: seat.opponent,
        targetInstanceId: seat == .p1 ? 'b2' : 'a2',
        step: step,
      );
      await show(attackOf(.p1, .block), energy: 1);
      expect(handWhere((tile) => tile.dimmed), {'h1', 'h3', 'h4'});

      // In the turn of the opponent, cards are for defending.
      for (final step in [BattleStep.block, BattleStep.counter]) {
        await show(attackOf(.p2, step), energy: 0);
        expect(handWhere((tile) => tile.dimmed), isEmpty, reason: '$step');
        expect(handWhere((tile) => tile.lacksEnergy), isEmpty, reason: '$step');
      }
      semantics.dispose();
    },
  );

  testWidgets(
    'Characters that cannot attack in their turn are as grey as rested ones',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final repo = await pump(tester, const Size(1920, 1080));
      final p2Leader = midGame(catalog, 'layout').p2.leader.instanceId;
      Set<String> greyOnes() => {
        for (final id in [
          ..._p1Characters,
          ..._p2Characters,
          'stage',
          p2Leader,
        ])
          if (find
              .descendant(
                of: _key('corsair_card_$id'),
                matching: _key('corsair_tile_cannot_attack'),
              )
              .evaluate()
              .isNotEmpty)
            id,
      };
      Future<void> show(
        PlayerSeat turnOf,
        Set<String> justPlayed, {
        String? keywordOn,
        CardKeyword keyword = .rush,
        bool areFoesUpright = false,
      }) async {
        final state = midGame(catalog, 'layout').toJson();
        state['activePlayer'] = turnOf.name;
        for (final seat in ['p1', 'p2']) {
          final board = state[seat]! as Map<String, Object?>;
          board['characters'] = [
            for (final card in board['characters']! as List<Object?>)
              {
                ...card! as Map<String, Object?>,
                if (justPlayed.contains((card as Map)['instanceId']))
                  'turnPlayed': 7,
                if (areFoesUpright && seat == 'p2') 'rested': false,
              },
          ];
        }
        if (keywordOn != null) {
          state['keywordModifiers'] = [
            KeywordModifier(
              targetInstanceId: keywordOn,
              keyword: keyword,
              duration: .thisTurn,
              sourceSeat: .p1,
            ).toJson(),
          ];
        }
        repo.emit(
          MatchSnapshotMessage(
            state: ProjectedGameState.fromJson(state),
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
          ),
        );
        await tester.pumpAndSettle();
      }

      expect(greyOnes(), isEmpty);

      // a2 is rested, which says it already.
      await show(.p1, {'a1', 'a2', 'a5'});
      expect(greyOnes(), {'a1', 'a5'});
      expect(
        tester.getSemantics(_key('corsair_card_a1')).label,
        contains('cannot attack now'),
      );
      // It stays upright.
      expect(
        faceOf(tester, 'a1').width,
        moreOrLessEquals(faceOf(tester, 'a3').width),
      );

      await show(.p1, {'a1', 'a5'}, keywordOn: 'a1');
      expect(greyOnes(), {'a5'});

      // One that may only attack Characters needs a rested one.
      await show(.p1, {'a1'}, keywordOn: 'a1', keyword: .rushCharacters);
      expect(greyOnes(), isEmpty);
      await show(
        .p1,
        {'a1'},
        keywordOn: 'a1',
        keyword: .rushCharacters,
        areFoesUpright: true,
      );
      expect(greyOnes(), {'a1'});

      // An effect can forbid it, too. A Leader looks as always even then.
      await show(.p1, {}, keywordOn: 'a3', keyword: .cannotAttack);
      expect(greyOnes(), {'a3'});
      await show(.p2, {}, keywordOn: p2Leader, keyword: .cannotAttack);
      expect(greyOnes(), isEmpty);

      // The same in the turn of the opponent, where the own ones only block.
      await show(.p2, {'b1', 'b4'});
      expect(greyOnes(), {'b1', 'b4'});
      await show(.p2, {});
      expect(greyOnes(), isEmpty);
      await show(.p2, {'a1'});
      expect(greyOnes(), isEmpty);
      semantics.dispose();
    },
  );

  testWidgets('shows the artwork of the app, and its own where there is none', (
    tester,
  ) async {
    await pump(
      tester,
      const Size(1280, 800),
      cardArtBuilder: (_, card, fallback) => card.id == 'EX01-004'
          ? const SizedBox.expand(key: ValueKey('art'))
          : fallback,
    );
    Finder inside(String key, Finder what) =>
        find.descendant(of: _key(key), matching: what);
    final drawn = find.byType(CardFallbackArt);
    expect(inside('corsair_card_a2', _key('art')), findsOneWidget);
    expect(inside('corsair_card_a2', drawn), findsNothing);
    expect(inside('corsair_card_a1', drawn), findsOneWidget);

    // Dialogs are not below the table, but show the same.
    await tester.tap(_key('corsair_trash_p1'));
    await tester.pumpAndSettle();
    expect(inside('corsair_trash_dialog', _key('art')), findsOneWidget);
  });

  testWidgets('without artwork from the app, cards draw their own', (
    tester,
  ) async {
    await pump(tester, const Size(390, 844));
    expect(
      find.descendant(
        of: _key('corsair_card_a1'),
        matching: find.byType(CardFallbackArt),
      ),
      findsOneWidget,
    );
  });

  for (final (brightness, size) in const [
    (Brightness.light, Size(390, 844)),
    (Brightness.dark, Size(1280, 800)),
  ]) {
    testWidgets('controls are large and named in ${brightness.name} at $size', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, size, brightness: brightness);
      // game_table_screen_test.dart checks the contrast: with a real font, the
      // guideline takes the border beside a thin word for the word.
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
