import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_arrange_$name'));

void main() {
  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'arrange',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  final pool = start.p2.deck;
  final ids = [for (final card in pool) card.instanceId];

  // The font of tests is twice as wide as ours.
  setUpAll(() async {
    final loader = FontLoader(RealmTexts.sans);
    for (final file in Directory('../realm_ui/fonts').listSync()) {
      if (file is File && file.path.contains('Sans')) {
        loader.addFont(file.readAsBytes().then(ByteData.sublistView));
      }
    }
    await loader.load();
  });

  /// The table while p1 looks at the first [count] of the [inPile] cards.
  Future<ArrangeCardsAction Function()> pump(
    WidgetTester tester, {
    required int count,
    required int inPile,
    bool toBottom = true,
    bool firstToDeck = false,
    bool life = true,
    PlayerSeat owner = .p2,
    Size size = const Size(1920, 1080),
    Brightness brightness = .light,
    double textScale = 1,
    int seed = 0xFF6B2D5C,
  }) async {
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'arrange');
    final pile = pool.take(inPile).toList();
    final board = start.boardOf(owner);
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(
          start
              .withBoard(
                owner,
                life ? board.copyWith(life: pile) : board.copyWith(deck: pile),
              )
              .copyWith(
                phase: .main,
                turnNumber: 3,
                activePlayer: .p1,
                pendingPrompt: ArrangeCardsPrompt(
                  player: .p1,
                  sourceInstanceId: start.p1.leader.instanceId,
                  abilityId: 'a',
                  owner: owner,
                  life: life,
                  cards: pile.take(count).toList(),
                  toBottom: toBottom,
                  firstToDeck: firstToDeck,
                ),
              ),
          .p1,
        ),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        // Each call shows a table of its own.
        key: UniqueKey(),
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return () =>
        repo.sentMessages.whereType<SubmitMatchActionMessage>().single.action
            as ArrangeCardsAction;
  }

  for (final owner in PlayerSeat.values) {
    testWidgets('one tap says where a single card of $owner goes', (
      tester,
    ) async {
      final top = await pump(tester, count: 1, inPile: 4, owner: owner);
      expect(
        find.text(owner == .p1 ? 'Your Life' : "Opponent's Life"),
        findsOneWidget,
      );
      expect(find.text('The top card of 4'), findsOneWidget);
      for (final part in ['done', 'other_end']) {
        expect(_key(part), findsNothing);
      }
      await tester.tap(_key('top'));
      await tester.pumpAndSettle();
      expect(top().top, [ids.first]);
      expect(top().bottom, isEmpty);

      final bottom = await pump(tester, count: 1, inPile: 4, owner: owner);
      await tester.tap(_key('bottom'));
      await tester.pumpAndSettle();
      expect(bottom().top, isEmpty);
      expect(bottom().bottom, [ids.first]);
    });
  }

  testWidgets('the only card of a pile has nowhere to go', (tester) async {
    for (final toBottom in [true, false]) {
      final sent = await pump(tester, count: 1, inPile: 1, toBottom: toBottom);
      expect(
        find.text('The only card, so it stays where it is'),
        findsOneWidget,
      );
      for (final part in ['top', 'bottom', 'other_end']) {
        expect(_key(part), findsNothing);
      }
      expect(find.text('OK'), findsOneWidget);
      await tester.tap(_key('done'));
      await tester.pumpAndSettle();
      expect(sent().top, [ids.first]);
      expect(sent().bottom, isEmpty);
    }
  });

  testWidgets('a single card says so if it stays, or goes to the deck', (
    tester,
  ) async {
    await pump(tester, count: 1, inPile: 9, toBottom: false, life: false);
    expect(find.text('The top card of 9. It stays there'), findsOneWidget);
    await pump(
      tester,
      count: 1,
      inPile: 1,
      toBottom: false,
      firstToDeck: true,
      owner: .p1,
    );
    expect(
      find.text('The only card. It goes on top of the deck'),
      findsOneWidget,
    );
  });

  testWidgets('a whole pile has only an order', (tester) async {
    final sent = await pump(tester, count: 3, inPile: 3);
    for (final word in ['Top', '2nd', 'Bottom']) {
      expect(find.text(word), findsOneWidget);
    }
    for (final part in ['top', 'bottom', 'other_end']) {
      expect(_key(part), findsNothing);
    }
    await tester.tap(_key(ids[0]));
    await tester.pump();
    expect(find.text('Now tap its new place'), findsOneWidget);
    await tester.tap(_key(ids[2]));
    await tester.pumpAndSettle();
    await tester.tap(_key('done'));
    await tester.pumpAndSettle();
    expect(sent().top, [ids[1], ids[2], ids[0]]);
    expect(sent().bottom, isEmpty);
  });

  testWidgets('all cards go to one end, and then they have an order', (
    tester,
  ) async {
    Future<void> tap(String name) async {
      await tester.tap(_key(name));
      await tester.pumpAndSettle();
    }

    var sent = await pump(tester, count: 3, inPile: 9, life: false);
    expect(_key('done'), findsNothing);
    expect(find.text('2nd'), findsNothing);
    expect(
      tester.getTopLeft(find.byType(CardPanel)).dy,
      greaterThan(1080 * 0.35),
      reason: 'The table stays in sight above a few cards.',
    );
    await tap('bottom');
    expect(find.text("Bottom of Opponent's Deck"), findsOneWidget);
    for (final place in ['3rd from bottom', '2nd from bottom', 'Bottom']) {
      expect(find.text(place), findsOneWidget);
    }
    await tap(ids[2]);
    await tap(ids[0]);
    await tap('done');
    expect(sent().top, isEmpty);
    expect(sent().bottom, [ids[2], ids[0], ids[1]]);

    // The order stays if the player wants the other end after all.
    sent = await pump(tester, count: 3, inPile: 9, life: false);
    await tap('bottom');
    await tap(ids[2]);
    await tap(ids[0]);
    await tap('other_end');
    expect(find.text("Top of Opponent's Deck"), findsOneWidget);
    for (final place in ['Top', '2nd', '3rd']) {
      expect(find.text(place), findsOneWidget);
    }
    await tap('done');
    expect(sent().top, [ids[2], ids[0], ids[1]]);
    expect(sent().bottom, isEmpty);
  });

  for (final size in const [
    Size(280, 653),
    Size(390, 844),
    Size(844, 390),
    Size(1280, 800),
    Size(1920, 945),
  ]) {
    testWidgets('all of it can be reached at $size', (tester) async {
      for (final brightness in Brightness.values) {
        for (final textScale in [1.0, 2.0]) {
          await pump(
            tester,
            count: 1,
            inPile: 4,
            size: size,
            brightness: brightness,
            textScale: textScale,
          );
          for (final part in [ids.first, 'top', 'bottom']) {
            expect(
              _key(part).hitTestable(),
              findsOneWidget,
              reason: '$part at $textScale',
            );
          }
          await pump(
            tester,
            count: 5,
            inPile: 9,
            size: size,
            brightness: brightness,
            textScale: textScale,
          );
          for (final part in [ids.first, 'top', 'bottom']) {
            expect(
              _key(part).hitTestable(),
              findsOneWidget,
              reason: '$part of five at $textScale',
            );
          }
          await tester.tap(_key('bottom'));
          await tester.pumpAndSettle();
          for (final part in [ids.first, 'other_end', 'done']) {
            expect(
              _key(part).hitTestable(),
              findsOneWidget,
              reason: '$part at the bottom at $textScale',
            );
          }
          await pump(
            tester,
            count: 5,
            inPile: 5,
            size: size,
            brightness: brightness,
            textScale: textScale,
            seed: 0xFF1B5E20,
          );
          expect(_key('done').hitTestable(), findsOneWidget);
          expect(
            _key(ids.first).hitTestable(),
            findsOneWidget,
            reason: 'at $textScale',
          );
        }
      }
    });
  }
}
