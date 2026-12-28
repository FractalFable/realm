import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

final _carried = _key('corsair_carried_card');
final _aim = _key('corsair_attack_aim');
final _landing = _key('corsair_landing');

void main() {
  final catalog = buildStarterCatalog();

  Future<TableCubit> pumpTurn3(
    WidgetTester tester, {
    Size size = const Size(1920, 1000),
    Brightness brightness = .dark,
    int seed = 0xFF6B2D5C,
  }) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
    await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
    await cubit.submitAction(const MulliganAction(keepHand: true));
    await cubit.endTurn();
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(
          value: cubit,
          child: GameTableScreen(
            cardArtBuilder: (_, card, _) => Text('picture of ${card.id}'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  TableActive now(TableCubit cubit) => cubit.state as TableActive;

  /// A Character of the hand that can be played.
  CardInstance playable(TableCubit cubit) =>
      now(cubit).bottomBoard.visibleHand!.firstWhere(
        (card) =>
            now(cubit).legalHints!.playableHandIds.contains(card.instanceId) &&
            catalog.require(card.cardId).type == .character,
      );

  bool isInHand(TableCubit cubit, CardInstance card) =>
      now(cubit).bottomBoard.visibleHand!
          .any((c) => c.instanceId == card.instanceId);

  for (final (kind, size, brightness, seed) in const [
    (PointerDeviceKind.mouse, Size(1920, 1000), Brightness.dark, 0xFF6B2D5C),
    (PointerDeviceKind.touch, Size(390, 844), Brightness.light, 0xFF1B5E20),
  ]) {
    testWidgets('a card of the hand is carried to its place (${kind.name})', (
      tester,
    ) async {
      final cubit = await pumpTurn3(
        tester,
        size: size,
        brightness: brightness,
        seed: seed,
      );
      final card = playable(cubit);
      final inHand = _key('corsair_hand_${card.instanceId}');
      await tester.ensureVisible(inHand);
      await tester.pumpAndSettle();
      final home = tester.getRect(inHand);

      final drag = await tester.startGesture(home.center, kind: kind);
      await drag.moveBy(const Offset(0, -30));
      await tester.pumpAndSettle();
      // The real picture, and where it would go.
      expect(
        find.descendant(
          of: _carried,
          matching: find.text('picture of ${card.cardId}'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _landing, matching: _key('zone_empty_char_0')),
        findsOneWidget,
      );

      // Let go beside the table, it goes back.
      await drag.up();
      await tester.pump(const Duration(milliseconds: 16));
      expect(_carried, findsOneWidget);
      await tester.pumpAndSettle();
      expect(_carried, findsNothing);
      expect(_landing, findsNothing);
      expect(isInHand(cubit, card), isTrue);

      // Anywhere on the table is good enough.
      final again = await tester.startGesture(home.center, kind: kind);
      await again.moveBy(const Offset(0, -30));
      await again.moveTo(
        tester.getRect(_key('corsair_drop_zone')).topCenter +
            const Offset(0, 40),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await again.up();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(_carried, findsNothing);
      expect(isInHand(cubit, card), isFalse);
      expect(
        now(cubit).bottomBoard.characters.single.instanceId,
        card.instanceId,
      );
    });

    testWidgets('an attack is an arrow that finds its target (${kind.name})', (
      tester,
    ) async {
      final cubit = await pumpTurn3(
        tester,
        size: size,
        brightness: brightness,
        seed: seed,
      );
      final own = now(cubit).bottomBoard.leader.instanceId;
      final other = now(cubit).topBoard.leader.instanceId;
      final from = tester.getCenter(_key('corsair_card_$own'));
      final target = tester.getRect(_key('corsair_card_$other'));
      BoardCardTile tile(String id) => tester.widget(_key('corsair_card_$id'));

      final drag = await tester.startGesture(from, kind: kind);
      await drag.moveBy(const Offset(0, -30));
      await tester.pumpAndSettle();
      expect(_aim, findsOneWidget);
      expect(_carried, findsNothing);
      expect(tile(other).highlighted, isTrue);
      expect(tile(other).inBattle, isFalse);

      // A little beside it counts, too.
      await drag.moveTo(target.bottomCenter + const Offset(0, 3));
      await tester.pumpAndSettle();
      expect(tile(other).inBattle, isTrue);

      // Away from it again, nothing happens.
      await drag.moveTo(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(tile(other).inBattle, isFalse);
      await drag.up();
      await tester.pumpAndSettle();
      expect(_aim, findsNothing);
      expect(now(cubit).bottomBoard.leader.rested, isFalse);

      final again = await tester.startGesture(from, kind: kind);
      await again.moveBy(const Offset(0, -30));
      await again.moveTo(target.center);
      await again.up();
      await tester.pumpAndSettle();
      expect(_aim, findsNothing);
      expect(now(cubit).bottomBoard.leader.rested, isTrue);
    });
  }

  testWidgets('a mouse drags sideways, and Escape puts the card back', (
    tester,
  ) async {
    final cubit = await pumpTurn3(tester);
    final card = playable(cubit);
    final at = tester.getCenter(_key('corsair_hand_${card.instanceId}'));
    final drag = await tester.startGesture(at, kind: .mouse);
    await drag.moveBy(const Offset(20, 0));
    await tester.pumpAndSettle();
    expect(_carried, findsOneWidget);
    await drag.moveTo(tester.getCenter(_key('corsair_drop_zone')));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_carried, findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(isInHand(cubit, card), isTrue);
  });

  testWidgets('a mouse that shakes a little still clicks', (tester) async {
    final cubit = await pumpTurn3(tester);
    final own = now(cubit).bottomBoard.leader.instanceId;
    final click = await tester.startGesture(
      tester.getCenter(_key('corsair_card_$own')),
      kind: .mouse,
    );
    await click.moveBy(const Offset(3, 2));
    await click.up();
    await tester.pumpAndSettle();
    expect(now(cubit).selectedAttackerInstanceId, own);
  });

  testWidgets('a card goes back if the turn ends while it is held', (
    tester,
  ) async {
    final cubit = await pumpTurn3(tester);
    final card = playable(cubit);
    final inHand = _key('corsair_hand_${card.instanceId}');
    final drag = await tester.startGesture(
      tester.getCenter(inHand),
      kind: .mouse,
    );
    await drag.moveTo(tester.getCenter(_key('corsair_drop_zone')));
    await tester.pumpAndSettle();
    expect(_carried, findsOneWidget);
    await cubit.concede();
    await tester.pumpAndSettle();
    expect(_carried, findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
