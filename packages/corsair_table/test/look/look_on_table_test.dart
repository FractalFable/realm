import 'dart:async';
import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/look/design_paint.dart';
import 'package:corsair_table/src/ui/attack_arrow.dart';
import 'package:corsair_table/src/ui/edge_shapes.dart';
import 'package:corsair_table/src/ui/match_end_dialog.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

const _myMat = DrawnDesign(.waves, .ocean);
const _mySleeve = DrawnDesign(.stars, .violet);
const _theirMat = DrawnDesign(.planks, .amber);
const _theirSleeve = DrawnDesign(.rays, .crimson);
const _look = PlayerLook(
  mine: SideLook(mat: _myMat, sleeve: _mySleeve),
  theirs: SideLook(mat: _theirMat, sleeve: _theirSleeve),
);

Finder _key(String name) => find.byKey(ValueKey(name));

Finder _paint(LookDesign design, {Finder? inside}) {
  final found = find.byWidgetPredicate(
    (widget) => widget is DesignPaint && widget.design == design,
  );
  return inside == null ? found : find.descendant(of: inside, matching: found);
}

void main() {
  final catalog = buildStarterCatalog();
  late PlayerLooks looks;
  late FakeMatchSessionRepository repo;
  late TableCubit cubit;
  final pictures = FakeMatchPictureRepository();

  /// A table in the first main phase, seen by [viewer].
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1920, 945),
    ViewerRole viewer = .p1,
    Brightness brightness = .light,
    GameState Function(GameState state)? change,
    Map<PlayerSeat, MatchLook>? online,
  }) async {
    final engine = GameEngine(catalog);
    var state = engine
        .createMatch(
          matchId: 'look',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 23,
        )
        .valueOrNull!;
    while (state.phase != .main) {
      final action = switch (state.pendingPrompt) {
        ChooseTurnOrderPrompt() => const ChooseTurnOrderAction(goFirst: true),
        _ => const MulliganAction(keepHand: true),
      };
      state = engine
          .applyAction(state, state.pendingPrompt!.player, action)
          .valueOrNull!;
    }
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    cubit = TableCubit(
      catalog: catalog,
      onlineRepository: repo,
      matchPictures: pictures,
    );
    addTearDown(cubit.close);
    if (online == null) {
      // Against the bot, this has the look that the player chose for it.
      cubit.emit(
        TableActive(
          mode: .soloBot,
          projectedState: projectGameState(
            change?.call(state) ?? state,
            viewer,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
    } else {
      await cubit.joinOnlineMatch(matchId: 'look');
      repo
        ..emit(MatchLooksMessage(looks: online))
        ..emit(
          MatchSnapshotMessage(
            state: projectGameState(change?.call(state) ?? state, viewer),
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
          ),
        );
    }
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    looks = PlayerLooks(MemoryAppStorage(), files: FakePictureFiles())
      ..look = _look;
    addTearDown(looks.dispose);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF6B2D5C),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(
              onOpenSettings: (context) =>
                  unawaited(showLooksPage(context, looks)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  for (final viewer in const [ViewerRole.p1, ViewerRole.p2]) {
    testWidgets('mine is at the bottom for ${viewer.name}', (tester) async {
      await pump(tester, viewer: viewer);
      final mine = tester.getRect(_paint(_myMat));
      final theirs = tester.getRect(_paint(_theirMat));
      expect(mine.top, theirs.bottom);
      expect(mine.size, theirs.size);
      final decks = find.byType(CardPile);
      final (top, bottom) = (decks.at(0), decks.at(2));
      expect(_paint(_theirSleeve, inside: top), findsOneWidget);
      expect(_paint(_mySleeve, inside: bottom), findsOneWidget);
      final life = _key('corsair_life_column');
      expect(_paint(_theirSleeve, inside: life.first), findsWidgets);
      expect(_paint(_mySleeve, inside: life.last), findsWidgets);
      // The other hand is of the other side.
      final hand = find.bySemanticsLabel(RegExp(r'^Hand: \d$'));
      expect(_paint(_theirSleeve, inside: hand), findsNWidgets(5));
    });
  }

  const other = MatchLook(
    mat: MatchDesign(pattern: 'rays', color: 'teal'),
    sleeve: MatchDesign(pattern: 'compass', color: 'rose'),
  );
  const otherMat = DrawnDesign(.rays, .teal);
  const otherSleeve = DrawnDesign(.compass, .rose);

  for (final viewer in const [ViewerRole.p1, ViewerRole.p2]) {
    testWidgets('online, ${viewer.name} sees the look of the opponent', (
      tester,
    ) async {
      await pump(
        tester,
        viewer: viewer,
        online: {viewer.seat!.opponent: other},
      );
      expect(
        tester.getRect(_paint(_myMat)).top,
        tester.getRect(_paint(otherMat)).bottom,
      );
      final decks = find.byType(CardPile);
      expect(_paint(otherSleeve, inside: decks.at(0)), findsOneWidget);
      expect(_paint(_mySleeve, inside: decks.at(2)), findsOneWidget);
      expect(_paint(_theirMat), findsNothing);
      expect(_paint(_theirSleeve), findsNothing);

      // Each has their own mat, so the own one does not cover the other.
      looks.look = _look.copyWith(isOneMat: true);
      await tester.pumpAndSettle();
      expect(_paint(otherMat), findsOneWidget);
      expect(_paint(_myMat), findsOneWidget);

      // The opponent changes it during the match, to one that is not known.
      repo.emit(
        MatchLooksMessage(
          looks: {
            viewer.seat!.opponent: const MatchLook(
              mat: MatchDesign(pattern: 'planks', color: 'forest'),
              sleeve: MatchDesign(pattern: 'hologram', color: 'rose'),
              arrow: 'laser',
            ),
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_paint(const DrawnDesign(.planks, .forest)), findsOneWidget);
      expect(_paint(otherSleeve), findsNothing);
    });
  }

  const flame = LeaderLook(
    side: SideLook(mat: DrawnDesign(.stars, .amber)),
    arrow: .fire,
    arrowColor: .orange,
  );
  PlayerLook shown(WidgetTester tester) =>
      LookScope.of(tester.element(find.byType(CardPile).first));

  GameState attacked(GameState state) => state.copyWith(
    battle: ActiveBattle(
      attackerSeat: .p1,
      attackerInstanceId: state.p1.leader.instanceId,
      defenderSeat: .p2,
      targetInstanceId: state.p2.leader.instanceId,
      step: .counter,
    ),
  );

  /// Expects one arrow, from the card at the bottom to the one at the top, and
  /// below all that [TableEffects] shows.
  void expectArrow(WidgetTester tester) {
    final found = find.descendant(
      of: find.byType(MatchEndNotice),
      matching: find.byType(AttackArrow),
    );
    expect(found, findsOneWidget);
    final arrow = tester.widget<AttackArrow>(found);
    final corner = tester.getTopLeft(found);
    final (from, to) = (arrow.from()!, arrow.to()!);
    final places = [
      for (final card in find.byType(BoardCardTile).evaluate())
        tester.getCenter(find.byWidget(card.widget)),
    ];
    for (final rect in [from, to]) {
      expect(
        places.any((place) => (place - corner - rect.center).distance < 1),
        isTrue,
      );
    }
    expect(to.center.dy, lessThan(from.center.dy));
  }

  testWidgets('the arrow of an attack leaves the powers readable, or not', (
    tester,
  ) async {
    await pump(tester, change: attacked);

    // Whether the arrow is painted before the bar with the powers.
    bool isBelow() {
      final types = [
        for (final widget in tester.allWidgets) widget.runtimeType,
      ];
      expect(types.where((type) => type == AttackArrow), hasLength(1));
      return types.indexOf(AttackArrow) < types.indexOf(BattlePlate);
    }

    expect(find.byType(BattlePlate), findsOneWidget);
    expect(isBelow(), isTrue);
    expectArrow(tester);
    looks.look = _look.copyWith(isArrowAbove: true);
    await tester.pumpAndSettle();
    expect(isBelow(), isFalse);
    expectArrow(tester);
  });

  testWidgets('every kind of page has the arrow of an attack', (tester) async {
    /// Without a bar between the cards, there is nothing to be over or below.
    Future<void> expectSame() async {
      for (final isAbove in const [false, true]) {
        looks.look = _look.copyWith(isArrowAbove: isAbove);
        await tester.pumpAndSettle();
        expectArrow(tester);
      }
    }

    // Beside a column, and on a phone. There is no bar between the cards.
    for (final size in const [Size(844, 390), Size(390, 844)]) {
      await pump(tester, size: size, change: attacked);
      expect(find.byType(BattlePlate), findsNothing);
      await expectSame();
    }
    // While only the cards can be seen.
    await pump(tester, viewer: .spectator, online: const {}, change: attacked);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('corsair_watch_view_close')),
      findsOneWidget,
    );
    await expectSame();
  });

  testWidgets('a Leader has its own look on both sides', (tester) async {
    for (final viewer in const [ViewerRole.p1, ViewerRole.p2]) {
      await pump(tester, viewer: viewer);
      final before = tester.getRect(_paint(_myMat));
      final leader = buildStarterDeck(.red).leaderId;
      looks.look = _look.withLeader(PlayerLook.leaderNumber(leader), flame);
      await tester.pumpAndSettle();
      // The first player has the red Leader.
      final isMine = viewer == .p1;
      expect(shown(tester).sideLook(isMine: isMine), flame);
      expect(
        shown(tester).sideLook(isMine: !isMine),
        _look.sideLook(isMine: !isMine),
      );
      final mat = tester.getRect(_paint(flame.side.mat!));
      expect(mat == before, isMine);
      expect(_paint(isMine ? _myMat : _theirMat), findsNothing);

      // One playmat for both sides is that of the own Leader, but does not
      // cover that of the other one.
      looks.look = looks.look.copyWith(isOneMat: true);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(_paint(flame.side.mat!)).height,
        isMine ? greaterThan(before.height) : mat.height,
      );
      expect(_paint(_myMat), isMine ? findsNothing : findsOneWidget);
    }
  });

  testWidgets('online, only the own Leader has the look for it', (
    tester,
  ) async {
    for (final viewer in const [ViewerRole.p1, ViewerRole.p2]) {
      await pump(
        tester,
        viewer: viewer,
        online: {viewer.seat!.opponent: other},
      );
      looks.look = _look.copyWith(
        leaders: {
          for (final color in const [CardColor.red, CardColor.blue])
            PlayerLook.leaderNumber(buildStarterDeck(color).leaderId): flame,
        },
      );
      await tester.pumpAndSettle();
      expect(shown(tester).sideLook(isMine: true), flame);
      expect(shown(tester).theirs.mat, otherMat);
      expect(shown(tester).theirArrow, ArrowStyle.map);
    }
  });

  testWidgets('an opponent who says nothing looks as the app comes', (
    tester,
  ) async {
    await pump(tester, online: const {});
    expect(_paint(_myMat), findsOneWidget);
    expect(_paint(_theirMat), findsNothing);
    expect(_paint(_theirSleeve), findsNothing);
  });

  testWidgets('the opponent has a picture of their own, unless it is hidden', (
    tester,
  ) async {
    late final Uint8List file;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
          .drawPaint(ui.Paint()..color = const Color(0xFFFF0000));
      final image = await recorder.endRecording().toImage(40, 20);
      file = Uint8List.sublistView(
        (await image.toByteData(format: ui.ImageByteFormat.png))!,
      );
      image.dispose();
    });
    pictures.onFetch = (_) async => file;
    await pump(
      tester,
      online: const {
        .p2: MatchLook(
          matPicture: MatchPicture(id: 'm', zoom: 2),
          sleevePicture: MatchPicture(id: 's'),
        ),
      },
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final mat = _paint(SharedPicture(file, const PictureCrop(zoom: 2)));
    final sleeve = _paint(SharedPicture(file, const PictureCrop()));
    expect(tester.getRect(mat).bottom, tester.getRect(_paint(_myMat)).top);
    expect(
      _paint(
        SharedPicture(file, const PictureCrop()),
        inside: find.byType(CardPile).at(0),
      ),
      findsOneWidget,
    );
    looks.look = _look.copyWith(showsOthersPictures: false);
    await tester.pumpAndSettle();
    expect(mat, findsNothing);
    expect(sleeve, findsNothing);
    expect(_paint(_myMat), findsOneWidget);
  });

  testWidgets('who only watches sees the looks of both players', (
    tester,
  ) async {
    await pump(
      tester,
      viewer: .spectator,
      online: const {
        .p1: MatchLook(
          mat: MatchDesign(pattern: 'plain', color: 'night'),
        ),
        .p2: other,
      },
    );
    expect(
      tester.getRect(_paint(const DrawnDesign(.plain, .night))).top,
      tester.getRect(_paint(otherMat)).bottom,
    );
    expect(_paint(_myMat), findsNothing);
    expect(_paint(_mySleeve), findsNothing);
  });

  for (final (arrow, style, color) in const [
    ('powerIce', ArrowStyle.powerIce, ArrowColor.own),
    ('ray', ArrowStyle.ray, ArrowColor.red),
    ('powerOfTomorrow', ArrowStyle.map, ArrowColor.red),
  ]) {
    testWidgets('an opponent online attacks with the arrow $arrow', (
      tester,
    ) async {
      await pump(
        tester,
        online: {.p2: MatchLook(arrow: arrow, arrowColor: 'own')},
      );
      final look = LookScope.of(tester.element(find.byType(CardPile).first));
      expect((look.theirArrow, look.theirArrowColor), (style, color));
    });
  }

  testWidgets('the arrow of an attack is that of the player who attacks', (
    tester,
  ) async {
    await pump(
      tester,
      online: const {.p2: MatchLook(arrow: 'fire', arrowColor: 'blue')},
    );
    looks.look = _look.copyWith(
      arrow: .ray,
      arrowColor: .green,
      theirArrow: .brush,
      theirArrowColor: .pink,
    );
    final look = LookScope.of(tester.element(find.byType(CardPile).first));
    expect((look.arrow, look.arrowColor), (ArrowStyle.ray, ArrowColor.green));
    expect(
      (look.theirArrow, look.theirArrowColor),
      (ArrowStyle.fire, ArrowColor.blue),
    );
  });

  testWidgets('one playmat can lie below both sides', (tester) async {
    for (final size in const [Size(1920, 945), Size(390, 844)]) {
      await pump(tester, size: size, brightness: .dark);
      final half = tester.getSize(_paint(_myMat));
      looks.look = _look.copyWith(isOneMat: true);
      await tester.pumpAndSettle();
      expect(_paint(_theirMat), findsNothing);
      expect(tester.getSize(_paint(_myMat)), Size(half.width, half.height * 2));
      expect(tester.takeException(), isNull);
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('the line before the Characters shows on ${brightness.name}', (
      tester,
    ) async {
      await pump(tester, brightness: brightness);
      final colors = tester.element(find.byType(ZoneDivider).first).colors;
      Set<Color> lines() => {
        for (final paint in tester.widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(ZoneDivider),
            matching: find.byType(CustomPaint),
          ),
        ))
          (paint.painter! as ZoneDividerPainter).color,
      };
      expect(find.byType(ZoneDivider), findsNWidgets(2));
      expect(lines(), {colors.ink});
      looks.look = const PlayerLook();
      await tester.pumpAndSettle();
      expect(find.byType(ZoneDivider), findsNWidgets(2));
      expect(lines(), {colors.inkSoft});
    });
  }

  testWidgets('cards stay where they are, whatever the table looks like', (
    tester,
  ) async {
    await pump(tester);
    List<Rect> places() => [
      for (final type in const [BoardCardTile, CardPile, EmptySlot])
        for (final found in find.byType(type).evaluate())
          tester.getRect(find.byWidget(found.widget)),
    ];
    final before = places();
    for (final look in [
      const PlayerLook(),
      _look.copyWith(isOneMat: true),
      _look.copyWith(showsPlaces: false, matStrength: 0),
    ]) {
      looks.look = look;
      await tester.pumpAndSettle();
      expect(places(), before);
    }
    expect(
      find.descendant(of: find.byType(EmptySlot), matching: find.byType(Icon)),
      findsNothing,
    );
    // Screen readers still know them.
    expect(find.bySemanticsLabel(RegExp('^Empty .* slot')), findsWidgets);
  });

  testWidgets('a picture that is gone leaves a plain table', (tester) async {
    await pump(tester);
    looks.look = const PlayerLook(
      mine: SideLook(mat: OwnPicture('gone'), sleeve: OwnPicture('gone')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Two decks, and five Life on each side.
    expect(find.byIcon(RealmIcons.sailboat), findsNWidgets(2 + 2 * 5));
  });

  for (final seat in PlayerSeat.values) {
    testWidgets('hidden cards that ${seat.name} chooses from have the sleeves '
        'of their side', (tester) async {
      late List<String> mine;
      late List<String> theirs;
      await pump(
        tester,
        viewer: seat == .p1 ? .p1 : .p2,
        change: (state) {
          final (own, other) = (
            state.boardOf(seat),
            state.boardOf(seat.opponent),
          );
          mine = [own.life.first.instanceId, own.deck.first.instanceId];
          theirs = [
            other.life.first.instanceId,
            other.deck.first.instanceId,
            other.hand.first.instanceId,
          ];
          return state.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: seat,
              sourceInstanceId: own.leader.instanceId,
              abilityId: 'a',
              candidateInstanceIds: [...mine, ...theirs],
              minTargets: 0,
              maxTargets: 1,
              pendingEffect: const MoveCardsEffect(
                target: TargetFilter(owner: .any, zone: .life),
                to: .hand,
              ),
            ),
          );
        },
      );
      Finder card(String id) => _key('corsair_pick_$id');
      for (final id in mine) {
        expect(_paint(_mySleeve, inside: card(id)), findsOneWidget);
      }
      for (final id in theirs) {
        expect(_paint(_theirSleeve, inside: card(id)), findsOneWidget);
      }
    });
  }

  testWidgets('the table follows a change during a match', (tester) async {
    await pump(tester);
    await tester.tap(_key('corsair_table_menu'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_table_settings'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_look_mat_default'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_looks_back'));
    await tester.pumpAndSettle();
    expect(_paint(_myMat), findsNothing);
    expect(_paint(_theirMat), findsOneWidget);
  });
}
