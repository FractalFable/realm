import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/banner_letters.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

const _red = 'Red Raiders (EX01-001)';
const _blue = 'Blue Wardens (EX01-025)';
const _step = Duration(milliseconds: 900);

void main() {
  final catalog = buildDefaultCorsairCatalog();

  Future<TableCubit> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cubit = TableCubit(catalog: catalog, opponentStepInterval: _step);
    addTearDown(cubit.close);
    await tester.runAsync(
      () => cubit.startBothSides(
        firstDeck: buildStarterDeck(.red),
        secondDeck: buildStarterDeck(.blue),
        firstHandle: _red,
        secondHandle: _blue,
        seed: 7,
      ),
    );
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        brightness: brightness,
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(_step);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    // In the middle, where no edge of what scrolls covers it.
    await Scrollable.ensureVisible(tester.element(_key(name)), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await settle(tester);
  }

  /// Deals, and goes on to the third turn, the first one with attacks.
  Future<void> toThirdTurn(WidgetTester tester) async {
    await tap(tester, 'corsair_go_first');
    await tap(tester, 'corsair_keep_hand');
    await tap(tester, 'corsair_keep_hand');
    await tap(tester, 'corsair_end_turn');
    await tap(tester, 'corsair_end_turn');
  }

  testWidgets('names the side that is asked, never "you"', (tester) async {
    final cubit = await open(tester);
    for (final (button, words) in [
      ('corsair_go_first', 'won the roll'),
      ('corsair_keep_hand', 'goes first'),
      ('corsair_keep_hand', 'goes second'),
      ('corsair_end_turn', null),
      ('corsair_end_turn', null),
    ]) {
      final who = table(cubit).bottomHandle;
      expect(
        find.text(words == null ? "$who's turn" : '$who $words'),
        findsOne,
      );
      expect(find.textContaining(RegExp(r'\b[Yy]ou(r)?\b')), findsNothing);
      await tap(tester, button);
    }
    expect(_key('corsair_react'), findsNothing);
  });

  testWidgets('the end of a turn is seen first, and then the table turns', (
    tester,
  ) async {
    final cubit = await open(tester);
    await tap(tester, 'corsair_go_first');
    await tap(tester, 'corsair_keep_hand');
    await tap(tester, 'corsair_keep_hand');
    final first = table(cubit).bottomSeat;
    await tester.tap(_key('corsair_end_turn'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(table(cubit).bottomSeat, first);
    // Its own words, and not those of the side at the bottom.
    expect(
      find.text("${table(cubit).handleOf(first.opponent)}'s turn"),
      findsWidgets,
    );
    await tester.tap(_key('corsair_skip_opponent'));
    await tester.pump();
    expect(table(cubit).bottomSeat, first.opponent);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('attacks with one side and defends with the other', (
    tester,
  ) async {
    final cubit = await open(tester);
    await toThirdTurn(tester);
    final attacker = table(cubit).bottomSeat;
    final view = table(cubit).projectedState;
    final life = view.boardOf(attacker.opponent).life.length;
    unawaited(
      cubit.submitAction(
        DeclareAttackAction(
          attackerInstanceId: view.boardOf(attacker).leader.instanceId,
          targetInstanceId: view.boardOf(attacker.opponent).leader.instanceId,
        ),
      ),
    );
    await tester.pump();
    expect(table(cubit).bottomSeat, attacker);
    expect(_key('corsair_pass_counter'), findsNothing);
    await settle(tester);
    expect(table(cubit).bottomSeat, attacker.opponent);
    expect(table(cubit).isViewerDefending, isTrue);
    await tap(tester, 'corsair_pass_counter');
    // A card with a trigger asks the side that took the damage.
    while (table(cubit).bottomSeat != attacker) {
      unawaited(
        cubit.submitAction(
          const ResolveLifeTriggerAction(activateTrigger: false),
        ),
      );
      await settle(tester);
    }
    expect(
      table(cubit).projectedState.boardOf(attacker.opponent).life.length,
      life - 1,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('says which side concedes, and who has won', (tester) async {
    final cubit = await open(tester);
    await toThirdTurn(tester);
    await tester.tap(_key('corsair_end_turn'));
    await tester.pump();
    // The table is about to turn, and turns before it asks.
    await tester.tap(_key('corsair_table_menu'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(_key('corsair_concede'));
    await tester.pumpAndSettle();
    final loser = table(cubit).bottomSeat;
    final (who, winner) = (
      table(cubit).handleOf(loser),
      table(cubit).handleOf(loser.opponent),
    );
    expect(find.text('$who concedes, and the other side wins.'), findsOne);
    await tester.tap(_key('corsair_concede_confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(table(cubit).projectedState.winner, loser.opponent);
    expect(
      tester.widget<BannerLetters>(_key('corsair_match_end_title')).text,
      '$winner won',
    );
    expect(find.text('$who conceded.'), findsOne);
    expect(_key('corsair_match_end_play_again'), findsOne);
  });

  testWidgets('the log and the checkpoints name both sides', (tester) async {
    final cubit = await open(tester);
    await toThirdTurn(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(find.text(_red), findsWidgets);
    expect(find.text('Opponent'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tap(tester, 'corsair_end_turn');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pumpAndSettle();
    unawaited(cubit.concede());
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_match_end_close'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_back_to_checkpoint'));
    await tester.pumpAndSettle();
    expect(find.textContaining('$_red 5, $_blue 5'), findsNWidgets(2));

    // The checkpoints are in the replay too, and name the sides there.
    await tester.tap(_key('corsair_checkpoint_cancel'));
    await tester.pumpAndSettle();
    await cubit.openLocalReplay();
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_replay_checkpoints'));
    await tester.pumpAndSettle();
    expect(find.text('Go to which checkpoint?'), findsOne);
    expect(find.textContaining('$_red 5, $_blue 5'), findsNWidgets(2));
  });

  for (final (size, textScale, brightness, color) in const [
    (Size(1280, 800), 1.0, Brightness.light, 0xFF6B2D5C),
    (Size(390, 844), 1.0, Brightness.dark, 0xFF1D4ED8),
    (Size(320, 568), 1.0, Brightness.light, 0xFF1D4ED8),
    (Size(844, 390), 2.0, Brightness.dark, 0xFF6B2D5C),
  ]) {
    testWidgets('fits $size with text x$textScale in ${brightness.name}', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final cubit = await open(
        tester,
        size: size,
        textScale: textScale,
        brightness: brightness,
        color: color,
      );
      for (final button in const [
        'corsair_go_first',
        'corsair_keep_hand',
        'corsair_keep_hand',
        'corsair_end_turn',
      ]) {
        expect(tester.takeException(), isNull);
        // Sideways, a name in large letters has no room beside the hand. The
        // words of the turn have it.
        if (textScale == 1) {
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        }
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        // The cards of a hand lie on each other.
        final inHand = {
          for (final tile in tester.widgetList<BoardCardTile>(
            find.byType(BoardCardTile),
          ))
            if (!tile.inPlay) tile.definition.name,
        };
        expect(
          (await controlsOutOfReach(tester.pumpAndSettle))
              .where((name) => !inHand.contains(name)),
          isEmpty,
        );
        await tap(tester, button);
      }
      expect(table(cubit).projectedState.turnNumber, 2);
      handle.dispose();
    });
  }
}
