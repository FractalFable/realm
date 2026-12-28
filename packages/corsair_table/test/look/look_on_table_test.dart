import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/look/design_paint.dart';
import 'package:corsair_table/src/ui/card_picker.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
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

  /// A table in the first main phase, seen by [viewer].
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1920, 945),
    ViewerRole viewer = .p1,
    Brightness brightness = .light,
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
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'look');
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, viewer),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    looks = PlayerLooks(MemoryAppStorage())..look = _look;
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
            child: const GameTableScreen(),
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

  testWidgets('hidden cards to choose from have the sleeves of their side', (
    tester,
  ) async {
    await pump(tester);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF6B2D5C),
          home: CardPicker(
            title: 'Take a card',
            catalog: catalog,
            cards: const {'mine': null, 'theirs': null},
            isMine: (id) => id == 'mine',
            eligible: const {'mine', 'theirs'},
            min: 1,
            max: 1,
            onConfirm: (_) {},
          ),
        ),
      ),
    );
    Finder card(String id) => _key('corsair_pick_$id');
    expect(_paint(_mySleeve, inside: card('mine')), findsOneWidget);
    expect(_paint(_theirSleeve, inside: card('theirs')), findsOneWidget);
    await tester.tap(card('mine'));
    await tester.pumpAndSettle();
    // The mark of a chosen one can be read on any sleeve.
    expect(
      find.descendant(of: card('mine'), matching: find.text('✓')),
      findsOneWidget,
    );
  });

  testWidgets('the menu of the table opens the page', (tester) async {
    await pump(tester);
    await tester.tap(_key('corsair_table_menu'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_table_look'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_look_mat_default'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_looks_back'));
    await tester.pumpAndSettle();
    expect(_paint(_myMat), findsNothing);
    expect(_paint(_theirMat), findsOneWidget);
  });
}
