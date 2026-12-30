import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/edge_shapes.dart';
import 'package:corsair_table/src/ui/energy_pool_art.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../with_energy_button.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

final _open = _key('corsair_watch_view');
final _close = _key('corsair_watch_view_close');

class _Screen extends ChangeNotifier implements WholeScreen {
  _Screen({this.isFilled = false, this.canFill = true});

  final bool canFill;
  final asked = <bool>[];

  @override
  bool isFilled;

  @override
  Future<void> fill({required bool isFilled}) async {
    asked.add(isFilled);
    if (canFill) change(isFilled);
  }

  void change(bool value) {
    isFilled = value;
    notifyListeners();
  }
}

/// Is built again when the screen changes, as the app is on Windows.
class const _Listener({required final _Screen screen, required super.child})
    extends InheritedNotifier<_Screen> {
  this : super(notifier: screen);
}

void main() {
  setUpAll(loadRealmFonts);

  const phone = Size(390, 844);
  const sideways = Size(844, 390);
  const desktop = Size(1920, 1080);

  Future<void> show(
    WidgetTester tester,
    TableCubit cubit, {
    required Size size,
    WholeScreen? screen,
    double textScale = 1,
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
    bool hasEnergyButton = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = WholeScreenScope(
      screen: screen,
      child: RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        brightness: brightness,
        home: BlocProvider.value(
          value: cubit,
          child: GameTableScreen(
            onBack: () {},
            reviewBuilder: (_, _, {required isCompact}) =>
                const Text('The review'),
          ),
        ),
      ),
    );
    final page = screen is _Screen
        ? _Listener(screen: screen, child: app)
        : app;
    await tester.pumpWidget(hasEnergyButton ? withEnergyButton(page) : page);
    await tester.pumpAndSettle();
  }

  Future<TableCubit> bots(WidgetTester tester) async {
    final cubit = TableCubit(catalog: buildDefaultCorsairCatalog());
    addTearDown(cubit.close);
    await tester.runAsync(
      () => cubit.watchBots(
        p1: BotPlayer(deck: buildStarterDeck(.red)),
        p2: BotPlayer(deck: buildStarterDeck(.blue)),
        p1Handle: 'Red Raiders of the Long Name (EX01-001)',
        p2Handle: 'Blue Wardens (EX01-025)',
        seed: 7,
      ),
    );
    cubit.pauseReplay();
    return cubit;
  }

  /// A match of others, as the server shows it to somebody who sits at [viewer].
  Future<(TableCubit, FakeMatchSessionRepository)> online(
    WidgetTester tester, {
    ViewerRole viewer = .spectator,
    int? handOfP2,
  }) async {
    final catalog = buildDefaultCorsairCatalog();
    final server = FakeMatchSessionRepository();
    final cubit = TableCubit(catalog: catalog, onlineRepository: server);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'watched');
    final match = GameEngine(catalog)
        .createMatch(
          matchId: 'watched',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 5,
        )
        .valueOrNull!;
    server.emit(
      MatchSnapshotMessage(
        state: projectGameState(
          handOfP2 == null
              ? match
              : match.copyWith(
                  p2: match.p2.copyWith(
                    hand: match.p2.deck.take(handOfP2).toList(),
                  ),
                ),
          viewer,
        ),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.pump();
    return (cubit, server);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  double cardWidth(WidgetTester tester, TableCubit cubit) => tester
      .getSize(
        _key('corsair_card_${table(cubit).bottomBoard.leader.instanceId}'),
      )
      .width;

  for (final (name, size) in const [
    ('a phone', phone),
    ('a phone on its side', sideways),
    ('a small phone', Size(320, 568)),
    ('a small phone on its side', Size(667, 354)),
    ('full HD', desktop),
  ]) {
    testWidgets('on $name, bots have the page for themselves', (tester) async {
      final cubit = await bots(tester);
      await show(tester, cubit, size: size);
      for (var i = 0; i < 6; i++) {
        cubit.stepReplayTurn();
      }
      await tester.pumpAndSettle();
      final before = tester.getSize(_key('corsair_drop_zone'));
      final card = cardWidth(tester, cubit);
      await tap(tester, _open);
      expect(tester.takeException(), isNull);
      expect(_key('corsair_replay_bar'), findsNothing);
      expect(_key('corsair_back'), findsNothing);
      expect(_key('corsair_combat_log'), findsNothing);
      final after = tester.getSize(_key('corsair_drop_zone'));
      expect(
        after.height * after.width,
        greaterThan(before.height * before.width),
      );
      expect(cardWidth(tester, cubit), greaterThanOrEqualTo(card));
      final scroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: _key('corsair_drop_zone'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scroll.position.maxScrollExtent, 0);
      // What the cards do not say is still there.
      expect(find.textContaining('(EX01-001)').hitTestable(), findsOneWidget);
      expect(find.textContaining('(EX01-025)').hitTestable(), findsOneWidget);
      expect(_key('corsair_energy_p1'), findsOneWidget);
      expect(_key('corsair_energy_p2'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Hand: ')), findsNWidgets(2));

      await tap(tester, _key('corsair_replay_play_pause'));
      expect(table(cubit).replayPlaying, isTrue);
      await tap(tester, _key('corsair_replay_play_pause'));
      expect(table(cubit).replayPlaying, isFalse);

      await tap(tester, _close);
      expect(_key('corsair_replay_bar'), findsOneWidget);
      expect(tester.getSize(_key('corsair_drop_zone')), before);
    });

    testWidgets('on $name, so has the match of others', (tester) async {
      final (cubit, _) = await online(tester);
      await show(tester, cubit, size: size);
      await tap(tester, _open);
      expect(tester.takeException(), isNull);
      expect(_key('corsair_combat_log'), findsNothing);
      expect(_key('corsair_replay_play_pause'), findsNothing);
      for (final text in const ['Alpha', 'Beta']) {
        expect(find.text(text).hitTestable(), findsOneWidget);
      }
      final zone = tester.getRect(_key('corsair_drop_zone'));
      for (final board in [table(cubit).topBoard, table(cubit).bottomBoard]) {
        final leader = tester.getRect(
          _key('corsair_card_${board.leader.instanceId}'),
        );
        expect(zone.expandToInclude(leader), zone);
      }
      await tap(tester, _close);
      expect(_key('corsair_combat_log'), findsOneWidget);
    });
  }

  for (final (brightness, color) in const [
    (Brightness.light, 0xFF1565C0),
    (Brightness.dark, 0xFFB71C1C),
  ]) {
    testWidgets('large text fits, ${brightness.name}', (tester) async {
      for (final size in const [phone, sideways, desktop]) {
        await show(
          tester,
          await bots(tester),
          size: size,
          textScale: 2,
          brightness: brightness,
          color: color,
        );
        await tap(tester, _open);
        expect(tester.takeException(), isNull);
        expect(_close.hitTestable(), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('beside the cards, the hand and the Energy are pictures, '
        '${brightness.name}', (tester) async {
      final cubit = await bots(tester);
      for (var i = 0; i < 6; i++) {
        cubit.stepReplayTurn();
      }
      await show(tester, cubit, size: desktop, brightness: brightness);
      await tap(tester, _open);
      for (final board in [table(cubit).topBoard, table(cubit).bottomBoard]) {
        final isTop = board == table(cubit).topBoard;
        final fan = find.byWidgetPredicate(
          (widget) => widget is HandFan && widget.isMine != isTop,
        );
        expect(tester.widget<HandFan>(fan).count, board.handCount);
        final pool = find.byWidgetPredicate(
          (widget) =>
              widget is EnergyPoolArt && widget.count == board.activeEnergy,
        );
        expect(pool, findsAtLeastNWidgets(1));
        // All of it is in the column, and on the half of its player.
        final cards = tester.getRect(_key('corsair_drop_zone'));
        for (final what in [fan, _key('corsair_energy_${board.seat.name}')]) {
          final place = tester.getRect(what);
          expect(place.left, greaterThanOrEqualTo(cards.right));
          expect(place.right, lessThanOrEqualTo(desktop.width));
          expect(place.center.dy < desktop.height / 2, isTop);
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('who takes Energy with a button sees its number and its name', (
    tester,
  ) async {
    await show(
      tester,
      await bots(tester),
      size: desktop,
      hasEnergyButton: true,
    );
    await tap(tester, _open);
    expect(find.byType(EnergyPoolArt), findsNothing);
    expect(find.byType(HandFan), findsNWidgets(2));
    expect(find.text('Energy'), findsNWidgets(2));
    expect(_key('corsair_energy_p1').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a hand of no cards and one of many fit', (tester) async {
    for (final count in const [0, 1, 30]) {
      final (cubit, _) = await online(tester, handOfP2: count);
      await show(tester, cubit, size: desktop);
      await tap(tester, _open);
      expect(tester.takeException(), isNull);
      final fan = find.byWidgetPredicate(
        (widget) => widget is HandFan && !widget.isMine,
      );
      expect(
        find.descendant(of: fan, matching: find.text('$count')).hitTestable(),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('who plays has no such button, and F does nothing', (
    tester,
  ) async {
    final (cubit, _) = await online(tester, viewer: .p1);
    final screen = _Screen();
    await show(tester, cubit, size: desktop, screen: screen);
    expect(_open, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(_close, findsNothing);
    expect(screen.asked, isEmpty);
  });

  testWidgets('who sits down gets the buttons and the window back', (
    tester,
  ) async {
    final (cubit, server) = await online(tester);
    final screen = _Screen();
    await show(tester, cubit, size: desktop, screen: screen);
    await tap(tester, _open);
    final seated = await online(tester, viewer: .p1);
    server.emit(
      MatchSnapshotMessage(
        state: table(seated.$1).projectedState,
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_close, findsNothing);
    expect(screen.asked, [true, false]);
  });

  testWidgets('F and Esc work, and the screen goes with them', (tester) async {
    final screen = _Screen();
    await show(tester, await bots(tester), size: desktop, screen: screen);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(_close, findsOneWidget);
    expect(screen.isFilled, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_open, findsOneWidget);
    expect(screen.asked, [true, false]);
  });

  testWidgets('a browser that leaves by itself brings the controls back', (
    tester,
  ) async {
    final screen = _Screen();
    await show(tester, await bots(tester), size: desktop, screen: screen);
    await tap(tester, _open);
    screen.change(false);
    await tester.pumpAndSettle();
    expect(_open, findsOneWidget);
    expect(screen.asked, [true]);
  });

  testWidgets('a screen that was full before stays full', (tester) async {
    final screen = _Screen(isFilled: true);
    await show(tester, await bots(tester), size: desktop, screen: screen);
    await tap(tester, _open);
    await tap(tester, _close);
    expect(screen.asked, isEmpty);
    expect(screen.isFilled, isTrue);
  });

  testWidgets('without the screen, the cards still get the page', (
    tester,
  ) async {
    final screen = _Screen(canFill: false);
    await show(tester, await bots(tester), size: phone, screen: screen);
    await tap(tester, _open);
    screen.change(false);
    await tester.pumpAndSettle();
    expect(_close, findsOneWidget);
  });

  testWidgets('the card that comes below the pointer stays small until the '
      'pointer goes to one', (tester) async {
    final cubit = await bots(tester);
    cubit
      ..stepReplayTurn()
      ..stepReplayTurn();
    await show(tester, cubit, size: desktop);
    final hand = table(cubit).bottomBoard.visibleHand!;
    Offset place(CardInstance card) =>
        tester.getCenter(_key('corsair_open_hand_${card.instanceId}'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    final (first, second) = (place(hand[0]), place(hand[1]));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: first);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(_key('corsair_card_preview'), findsNothing);
    await mouse.moveTo(first + const Offset(2, 0));
    await tester.pump();
    await mouse.moveTo(second);
    await tester.pump(const Duration(seconds: 1));
    expect(_key('corsair_card_preview'), findsOneWidget);
    await mouse.removePointer();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('who leaves the table gives the screen back', (tester) async {
    final screen = _Screen();
    await show(tester, await bots(tester), size: desktop, screen: screen);
    await tap(tester, _open);
    await tester.pumpWidget(_Listener(screen: screen, child: const SizedBox()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(screen.isFilled, isFalse);
  });

  testWidgets('a lost connection shows without moving a card', (tester) async {
    final (cubit, server) = await online(tester);
    await show(tester, cubit, size: phone);
    await tap(tester, _open);
    final before = tester.getRect(_key('corsair_drop_zone'));
    server.emitDisconnect();
    await tester.pump();
    await tester.pump();
    expect(_key('corsair_reconnecting_banner'), findsOneWidget);
    expect(tester.getRect(_key('corsair_drop_zone')), before);
    // It tries to connect again.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the end says who has won', (tester) async {
    final cubit = await bots(tester);
    await tester.runAsync(() async {
      while (table(cubit).replayGoesOn) {
        cubit.stepReplayTurn();
      }
    });
    await show(tester, cubit, size: phone);
    await tap(tester, _open);
    final winner = table(cubit).projectedState.winner!;
    expect(_key('corsair_watch_result_${winner.name}'), findsOneWidget);
    expect(_key('corsair_watch_result_${winner.opponent.name}'), findsNothing);
  });

  testWidgets('a replay also plays at half the speed', (tester) async {
    final cubit = await bots(tester);
    await show(tester, cubit, size: phone);
    final speed = _key('corsair_replay_speed');
    for (final label in const ['1x', '2x', '0.5x', '1x', '2x']) {
      expect(
        find.descendant(of: speed, matching: find.text(label)),
        findsOneWidget,
      );
      await tap(tester, speed);
    }
    expect(table(cubit).replaySpeed, 0.5);
    cubit.toggleReplayAutoPlay();
    await tester.pump(cubit.replayStepInterval * 1.9);
    expect(table(cubit).replayStep, 0);
    await tester.pump(cubit.replayStepInterval * 0.2);
    expect(table(cubit).replayStep, 1);
    cubit.pauseReplay();
    await tester.pumpAndSettle();
  });
}
