import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

const _open = MatchRematchMessage(
  asked: false,
  opponentAsked: false,
  opponentHere: true,
  wasRated: false,
);

void main() {
  final catalog = buildStarterCatalog();
  late FakeMatchSessionRepository server;
  late TableCubit cubit;

  MatchSnapshotMessage end({ViewerRole viewer = .p1}) {
    final match = GameEngine(catalog)
        .createMatch(
          matchId: 'online-1',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 5,
        )
        .valueOrNull!;
    return MatchSnapshotMessage(
      state: projectGameState(
        match.copyWith(
          phase: .gameOver,
          clearPrompt: true,
          winner: .p1,
          endReason: .zeroLifeDamage,
        ),
        viewer,
      ),
      p1Handle: 'Captain',
      p2Handle: 'TheLongestHandleOfAll',
    );
  }

  setUp(() {
    server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    cubit = TableCubit(
      catalog: catalog,
      onlineRepository: server,
      reconnectDelay: (_) async {},
    );
    addTearDown(cubit.close);
  });

  TableActive table() => cubit.state as TableActive;

  group('cubit', () {
    test('asks only where the server knows rematches', () async {
      await cubit.joinOnlineMatch(matchId: 'online-1');
      server.emit(end());
      await pumpEventQueue();
      await cubit.askForRematch();
      expect(server.sentMessages, isEmpty);

      server.emit(_open);
      await pumpEventQueue();
      expect(table().rematch, _open);
      await cubit.askForRematch();
      expect(server.sentMessages.single, isA<AskForRematchMessage>());
    });

    test('says that a question did not arrive', () async {
      await cubit.joinOnlineMatch(matchId: 'online-1');
      server
        ..emit(end())
        ..emit(_open);
      await pumpEventQueue();
      server.sendError = Exception('gone');
      await cubit.askForRematch();
      expect(table().errorBanner, contains('You did not ask'));
      expect(table().rematch, _open);
    });

    test('there is no rematch once the connection is lost for good', () async {
      await cubit.joinOnlineMatch(matchId: 'online-1');
      server
        ..emit(end())
        ..emit(_open);
      await pumpEventQueue();
      server
        ..connectError = Exception('gone')
        ..emitDisconnect();
      await pumpEventQueue();
      expect(table().errorBanner, contains('The connection is lost'));
      expect(table().rematch, isNull);
    });
  });

  test('leaves only the match that is still at the table', () async {
    await cubit.joinOnlineMatch(matchId: 'online-1');
    await cubit.joinOnlineMatch(matchId: 'online-2');
    await cubit.leaveOnlineMatch('online-1');
    expect(server.isConnected, isTrue);
    await cubit.leaveOnlineMatch('online-2');
    expect(server.isConnected, isFalse);
    expect(cubit.state, isA<TableIdle>());

    // A match that begins while the old one closes stays.
    await cubit.joinOnlineMatch(matchId: 'online-2');
    final leaving = cubit.leaveOnlineMatch('online-2');
    await cubit.startSoloBot(playerDeck: buildStarterDeck(.red));
    await leaving;
    expect(table().mode, TableMode.soloBot);

    // Somebody who leaves at once never connects.
    server.connectedMatchIds.clear();
    final joining = cubit.joinOnlineMatch(matchId: 'online-3');
    await cubit.leaveOnlineMatch('online-3');
    await joining;
    expect(server.connectedMatchIds, isEmpty);
    expect(server.isConnected, isFalse);
  });

  var timesLeft = 0;
  setUp(() => timesLeft = 0);

  Future<void> pumpTable(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await cubit.joinOnlineMatch(matchId: 'online-1');
    server.emit(end());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(
          value: cubit,
          child: GameTableScreen(onBack: () => timesLeft++),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (size, textScale, brightness, seed) in const [
    (Size(320, 568), 1.0, Brightness.light, 0xFF6B2D5C),
    (Size(390, 844), 2.0, Brightness.dark, 0xFF0B6E4F),
    (Size(844, 390), 1.0, Brightness.light, 0xFF0B6E4F),
    (Size(1920, 1080), 1.0, Brightness.dark, 0xFF6B2D5C),
  ]) {
    testWidgets('leads from the end to the next match at $size, text '
        'x$textScale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpTable(tester, size: size, brightness: brightness, seed: seed);
      expect(_key('corsair_rematch'), findsNothing);

      Future<void> hear(MatchRematchMessage message) async {
        server.emit(message);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await hear(_open);
      expect(find.text('Rematch'), findsOneWidget);
      final hidden = await controlsOutOfReach(tester.pumpAndSettle);
      expect(hidden.join(), isNot(contains('Rematch')));
      await tester.ensureVisible(_key('corsair_rematch'));
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_rematch'));
      expect(server.sentMessages.single, isA<AskForRematchMessage>());

      await hear(
        const MatchRematchMessage(
          asked: true,
          opponentAsked: false,
          opponentHere: true,
          wasRated: false,
        ),
      );
      expect(_key('corsair_rematch'), findsNothing);
      expect(
        find.text('Waiting for TheLongestHandleOfAll to accept.'),
        findsOneWidget,
      );

      await hear(
        const MatchRematchMessage(
          asked: false,
          opponentAsked: true,
          opponentHere: true,
          wasRated: true,
        ),
      );
      expect(find.text('Accept Rematch'), findsOneWidget);
      expect(
        find.text('TheLongestHandleOfAll wants a rematch, without ratings.'),
        findsOneWidget,
      );

      await hear(
        const MatchRematchMessage(
          asked: false,
          opponentAsked: false,
          opponentHere: false,
          wasRated: true,
        ),
      );
      expect(_key('corsair_rematch'), findsNothing);
      expect(find.text('TheLongestHandleOfAll has left.'), findsOneWidget);

      // On a phone, only the arrow leaves.
      final close = _key('corsair_close_match');
      expect(close, size.width < 640 ? findsNothing : findsOneWidget);
      if (size.width >= 640) {
        await tester.ensureVisible(close);
        await tester.pumpAndSettle();
        await tester.tap(close);
        expect(timesLeft, 1);
      }

      await hear(
        const MatchRematchMessage(
          asked: false,
          opponentAsked: false,
          opponentHere: true,
          wasRated: true,
          problem: 'One of you is in another match already.',
        ),
      );
      expect(_key('corsair_rematch'), findsOneWidget);
      expect(
        find.text('One of you is in another match already.'),
        findsOneWidget,
      );
    });
  }
}
