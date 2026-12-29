import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/cubit/coach_cubit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../fake_coach.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

/// The coach in an online match, which the server asks.
void main() {
  final catalog = buildDefaultCorsairCatalog();
  late GameState match;
  late PlayerSeat mover;
  late FakeMatchSessionRepository server;
  late MemoryAppStorage storage;
  late TableCubit table;

  setUp(() {
    match = GameEngine(catalog)
        .createMatch(
          matchId: 'online-1',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 5,
        )
        .valueOrNull!;
    mover = match.waitsFor!;
    storage = MemoryAppStorage();
    server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    table = TableCubit(
      catalog: catalog,
      onlineRepository: server,
      reconnectDelay: (_) async {},
    );
    addTearDown(table.close);
  });

  MatchSnapshotMessage snapshot({
    PlayerSeat? viewer,
    bool allowsCoach = true,
    Set<PlayerSeat> coachedSeats = const {},
  }) => MatchSnapshotMessage(
    state: projectGameState(
      match,
      (viewer ?? mover) == .p1 ? ViewerRole.p1 : ViewerRole.p2,
    ),
    p1Handle: 'Ann',
    p2Handle: 'Ben',
    allowsCoach: allowsCoach,
    coachedSeats: coachedSeats,
  );

  Iterable<int> asked() => server.sentMessages.whereType<AskCoachMessage>().map(
    (message) => message.sequence,
  );

  Future<void> sit(MatchSnapshotMessage first) async {
    await table.joinOnlineMatch(matchId: 'online-1');
    server.emit(first);
    await pumpEventQueue();
  }

  void play() {
    match = GameEngine(catalog)
        .applyAction(match, mover, const ChooseTurnOrderAction(goFirst: true))
        .valueOrNull!;
  }

  group('cubit', () {
    late CoachCubit coach;

    CoachCubit open() {
      final cubit = CoachCubit(table: table, storage: storage);
      addTearDown(cubit.close);
      return cubit;
    }

    TableActive shown() => table.state as TableActive;

    test('asks the server once for each choice of the player', () async {
      storage.write('coach_online', 'on');
      coach = open();
      await sit(snapshot());
      expect(coach.canCoach(shown()), isTrue);
      expect(asked(), [match.sequence]);
      expect(coach.state, isA<CoachThinks>());

      // Everybody hears that the player has asked.
      server
        ..emit(snapshot(coachedSeats: {mover}))
        ..emit(
          CoachAnswerMessage(
            sequence: match.sequence,
            advice: adviceTo('go first'),
          ),
        );
      await pumpEventQueue();
      expect(asked(), hasLength(1));
      expect(shown().coachedSeats, {mover});
      expect(coach.state.adviceFor(shown())!.best.move, 'go first');
    });

    test('does not ask about the choice of the opponent', () async {
      storage.write('coach_online', 'on');
      coach = open();
      await sit(snapshot(viewer: mover.opponent));
      expect(asked(), isEmpty);
      expect(coach.state, isA<CoachWaits>());
    });

    test('the coach of matches on the device does not start here', () async {
      storage.write('coach', 'on');
      coach = open();
      await sit(snapshot());
      expect(coach.state, isA<CoachOff>());
      expect(asked(), isEmpty);

      coach.toggle();
      expect(asked(), hasLength(1));
      expect(storage.read('coach_online'), 'on');
      coach.toggle();
      expect(storage.read('coach_online'), 'off');
      expect(storage.read('coach'), 'on');
      expect(coach.state, isA<CoachOff>());
    });

    test('is not there where the host or the server has none', () async {
      storage.write('coach_online', 'on');
      coach = open();
      await sit(snapshot(allowsCoach: false));
      expect(coach.canCoach(shown()), isFalse);
      expect(asked(), isEmpty);
    });

    test(
      'says that there is no advice, and asks for the next choice',
      () async {
        final errors = <Object>[];
        Bloc.observer = _Errors(errors);
        addTearDown(() => Bloc.observer = _Errors([]));
        storage.write('coach_online', 'on');
        coach = open();
        await sit(snapshot());
        server.emit(CoachAnswerMessage(sequence: match.sequence, failed: true));
        await pumpEventQueue();
        expect(coach.state, isA<CoachFailed>());
        expect(errors, hasLength(1));

        play();
        server.emit(snapshot(viewer: match.waitsFor));
        await pumpEventQueue();
        expect(asked(), hasLength(2));
        expect(asked().last, match.sequence);
      },
    );

    test('asks again after the connection was lost', () async {
      storage.write('coach_online', 'on');
      coach = open();
      await sit(snapshot());
      server.emitDisconnect();
      await pumpEventQueue();
      server.emit(snapshot());
      await pumpEventQueue();
      expect(asked(), [match.sequence, match.sequence]);
      server.emit(
        CoachAnswerMessage(sequence: match.sequence, advice: adviceTo('again')),
      );
      await pumpEventQueue();
      expect(coach.state.adviceFor(shown())!.best.move, 'again');
    });

    test('is still when the connection is lost for good', () async {
      final errors = <Object>[];
      Bloc.observer = _Errors(errors);
      addTearDown(() => Bloc.observer = _Errors([]));
      storage.write('coach_online', 'on');
      coach = open();
      await sit(snapshot());
      expect(asked(), hasLength(1));
      server
        ..connectError = Exception('gone')
        ..emitDisconnect();
      await pumpEventQueue(times: 100);
      expect(shown().reconnecting, isFalse);
      expect(shown().errorBanner, contains('The connection is lost'));
      expect(asked(), hasLength(1));
      expect(coach.state, isA<CoachWaits>());
      expect(errors, isEmpty);
    });

    test('an answer that comes too late is no error', () async {
      final errors = <Object>[];
      Bloc.observer = _Errors(errors);
      addTearDown(() => Bloc.observer = _Errors([]));
      storage.write('coach_online', 'on');
      coach = open();
      await sit(snapshot());
      final before = match.sequence;
      play();
      server.emit(snapshot(viewer: mover.opponent));
      await pumpEventQueue();
      server.emit(CoachAnswerMessage(sequence: before, failed: true));
      await pumpEventQueue();
      expect(errors, isEmpty);
      expect(coach.state, isNot(isA<CoachFailed>()));
    });
  });

  test('what the player has chosen stays when the opponent asks', () async {
    // On to a turn with cards to choose.
    final engine = GameEngine(catalog);
    while (match.phase != .main || match.pendingPrompt != null) {
      final seat = match.waitsFor!;
      match = engine
          .applyAction(match, seat, SoloBot(catalog).chooseAction(match, seat))
          .valueOrNull!;
    }
    mover = match.waitsFor!;
    await sit(snapshot());
    final card = match.boardOf(mover).hand.first.instanceId;
    table.selectHandCard(card);
    expect((table.state as TableActive).selectedHandInstanceId, card);
    server.emit(snapshot(coachedSeats: {mover.opponent}));
    await pumpEventQueue();
    final after = table.state as TableActive;
    expect(after.coachedSeats, {mover.opponent});
    expect(after.selectedHandInstanceId, card);
  });

  for (final (name, size) in [
    ('phone', const Size(390, 844)),
    ('phone on its side', const Size(844, 390)),
    ('laptop', const Size(1280, 720)),
    ('full HD', const Size(1920, 1080)),
  ]) {
    testWidgets('$name: the button is there, and a mark at the opponent', (
      tester,
    ) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        BlocProvider.value(
          value: table,
          child: RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF00695C,
            ),
            home: GameTableScreen(onBack: () {}, storage: storage),
          ),
        ),
      );
      await table.joinOnlineMatch(matchId: 'online-1');
      server.emit(snapshot());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final mark = _key('corsair_coached_${mover.opponent.name}');
      expect(mark, findsNothing);
      expect(tester.takeException(), isNull);

      server.emit(snapshot(coachedSeats: {mover.opponent}));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(mark, findsOneWidget);
      expect(tester.takeException(), isNull);

      if (_key('corsair_coach').evaluate().isEmpty) {
        await tester.tap(_key('corsair_table_menu'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('the others see it'), findsOneWidget);
      }
      await tester.tap(_key('corsair_coach'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(asked(), [match.sequence]);
      server.emit(
        CoachAnswerMessage(
          sequence: match.sequence,
          advice: adviceTo('Go first'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Go first', findRichText: true), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}

class _Errors(final List<Object> _errors) extends BlocObserver {
  @override
  void onError(BlocBase<Object?> bloc, Object error, StackTrace stackTrace) {
    _errors.add(error);
    super.onError(bloc, error, stackTrace);
  }
}
