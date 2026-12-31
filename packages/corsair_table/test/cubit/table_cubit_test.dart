import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bloc_test/bloc_test.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:web_socket/web_socket.dart';

class _FakeWebSocket implements WebSocket {
  final StreamController<WebSocketEvent> controller =
      StreamController<WebSocketEvent>.broadcast();
  final List<String> sentTexts = [];
  bool closed = false;

  @override
  Stream<WebSocketEvent> get events => controller.stream;

  @override
  String get protocol => '';

  @override
  void sendBytes(Uint8List b) {}

  @override
  void sendText(String s) {
    sentTexts.add(s);
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    if (!controller.isClosed) {
      await controller.close();
    }
  }
}

Future<void> _finishSetup(TableCubit cubit) async {
  for (var i = 0; i < 6; i++) {
    final current = cubit.state;
    if (current is! TableActive) {
      return;
    }
    final prompt = current.projectedState.pendingPrompt;
    if (prompt == null) {
      return;
    }
    if (prompt is VisiblePrompt) {
      switch (prompt.prompt) {
        case ChooseTurnOrderPrompt():
          await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
        case MulliganPrompt():
          await cubit.submitAction(const MulliganAction(keepHand: true));
        case LifeTriggerPrompt():
          await cubit.submitAction(
            const ResolveLifeTriggerAction(activateTrigger: false),
          );
        case SelectTargetsPrompt(
          :final minTargets,
          :final candidateInstanceIds,
        ):
          await cubit.submitAction(
            SelectTargetsAction(
              targetInstanceIds: candidateInstanceIds.take(minTargets).toList(),
            ),
          );
        case SelectFromRevealedPrompt():
          await cubit.submitAction(const SelectRevealedCardAction());
        case ArrangeCardsPrompt(:final cards):
          await cubit.submitAction(
            ArrangeCardsAction(top: [for (final c in cards) c.instanceId]),
          );
        case ChooseOptionPrompt():
          await cubit.submitAction(const ChooseOptionAction(0));
        case ConfirmAbilityPrompt():
          await cubit.submitAction(const ConfirmAbilityAction(use: false));
      }
    }
  }
}

void main() {
  late CardCatalog catalog;
  late DeckList redDeck;
  late DeckList blueDeck;

  setUp(() {
    catalog = buildStarterCatalog();
    redDeck = buildStarterDeck(.red);
    blueDeck = buildStarterDeck(.blue);
  });

  group('WebSocketMatchRepository', () {
    test('derives ws and wss URIs from ClientEndpointConfig', () {
      final httpConfig = ClientEndpointConfig(
        apiBaseUrl: Uri.parse('http://localhost:8080/corsair'),
        allowInsecureHttp: true,
      );
      final httpsConfig = ClientEndpointConfig(
        apiBaseUrl: Uri.parse('https://example.com/realm'),
      );

      final httpRepo = WebSocketMatchRepository(httpConfig);
      final httpsRepo = WebSocketMatchRepository(httpsConfig);
      addTearDown(() async {
        await httpRepo.dispose();
        await httpsRepo.dispose();
      });

      expect(
        httpRepo.socketUriFor('match-1'),
        Uri.parse('ws://localhost:8080/corsair/api/v1/matches/match-1/ws'),
      );
      expect(
        httpsRepo.socketUriFor('match-2'),
        Uri.parse('wss://example.com/realm/api/v1/matches/match-2/ws'),
      );
    });

    test(
      'connects, sends client messages, and decodes server messages',
      () async {
        final socket = _FakeWebSocket();
        Uri? connectedUri;
        final repo = WebSocketMatchRepository(
          ClientEndpointConfig(apiBaseUrl: Uri.parse('https://example.com')),
          connectSocket: (uri) async {
            connectedUri = uri;
            return socket;
          },
        );
        addTearDown(repo.dispose);

        final received = <MatchServerMessage>[];
        final sub = repo.messages.listen(received.add);
        addTearDown(sub.cancel);

        await repo.connect('m42');
        expect(
          connectedUri,
          Uri.parse('wss://example.com/api/v1/matches/m42/ws'),
        );

        await repo.send(const PingMatchMessage());
        expect(socket.sentTexts, [
          jsonEncode({'type': 'ping'}),
        ]);

        socket.controller.add(
          TextDataReceived(jsonEncode(const MatchPongMessage().toJson())),
        );
        await pumpEventQueue();
        expect(received, [isA<MatchPongMessage>()]);

        await repo.disconnect();
        expect(socket.closed, isTrue);
      },
    );
  });

  group('a silent connection', () {
    const quiet = Duration(seconds: 10);
    final config = ClientEndpointConfig(
      apiBaseUrl: Uri.parse('https://example.com'),
    );

    test('is asked for a word, and lost without one', () {
      fakeAsync((time) {
        final socket = _FakeWebSocket();
        final repository = WebSocketMatchRepository(
          config,
          connectSocket: (_) async => socket,
        );
        var losses = 0;
        repository.disconnects.listen((_) => losses++);
        unawaited(repository.connect('m1'));
        time.elapse(quiet - const Duration(seconds: 1));
        expect(socket.sentTexts, isEmpty);
        time.elapse(const Duration(seconds: 1));
        expect(socket.sentTexts, [
          jsonEncode(const PingMatchMessage().toJson()),
        ]);

        // The answer counts, and then it starts again.
        socket.controller.add(
          TextDataReceived(jsonEncode(const MatchPongMessage().toJson())),
        );
        time.elapse(quiet * 2 - const Duration(seconds: 1));
        expect(socket.sentTexts, hasLength(2));
        expect((losses, socket.closed), (0, false));
        time.elapse(const Duration(seconds: 1));
        expect((losses, socket.closed), (1, true));
        time.elapse(quiet * 5);
        expect(losses, 1);
        unawaited(repository.dispose());
        time.flushMicrotasks();
        expect(time.pendingTimers, isEmpty);
      });
    });

    test('that does not even open is given up, also when it opens later', () {
      fakeAsync((time) {
        final late = Completer<WebSocket>();
        final repository = WebSocketMatchRepository(
          config,
          connectSocket: (_) => late.future,
        );
        Object? error;
        unawaited(
          repository
              .connect('m1')
              .then((_) {}, onError: (Object e) => error = e),
        );
        time.elapse(quiet);
        expect(error, isA<TimeoutException>());
        final socket = _FakeWebSocket();
        late.complete(socket);
        time.flushMicrotasks();
        expect(socket.closed, isTrue);
        unawaited(repository.dispose());
        time.flushMicrotasks();
      });
    });
  });

  test('a match does not open if the check before it fails', () async {
    var sockets = 0;
    final repository = WebSocketMatchRepository(
      ClientEndpointConfig.resolve(webOrigin: Uri.parse('http://localhost')),
      beforeConnect: () async => throw const FormatException('Reload.'),
      connectSocket: (_) async {
        sockets++;
        return _FakeWebSocket();
      },
    );
    addTearDown(repository.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repository);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'm1');
    expect((cubit.state as TableError).message, contains('Reload.'));
    expect(sockets, 0);
  });

  group('TableCubit soloBot mode', () {
    test(
      'plays setup, attaches Energy, and advances through bot turn',
      () async {
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);

        await cubit.startSoloBot(
          playerDeck: redDeck,
          botDeck: blueDeck,
          seed: 7,
        );
        expect(cubit.state, isA<TableActive>());

        await _finishSetup(cubit);
        final mainState = cubit.state as TableActive;
        expect(mainState.mode, TableMode.soloBot);
        expect(mainState.projectedState.phase, TurnPhase.main);
        expect(mainState.projectedState.activePlayer, PlayerSeat.p1);
        expect(mainState.bottomBoard.activeEnergy, greaterThan(0));

        final initialEnergy = mainState.bottomBoard.activeEnergy;
        cubit.toggleAttachEnergyMode();
        expect((cubit.state as TableActive).attachingEnergy, isTrue);

        await cubit.tapBoardTarget(mainState.bottomBoard.leader.instanceId);
        final afterAttach = cubit.state as TableActive;
        expect(afterAttach.attachingEnergy, isFalse);
        expect(afterAttach.bottomBoard.activeEnergy, initialEnergy - 1);
        expect(afterAttach.bottomBoard.leader.attachedEnergy, 1);

        final turnBeforeEnd = afterAttach.projectedState.turnNumber;
        await cubit.endTurn();

        // If the bot attacked on its turn, pass defense steps so play returns to P1.
        for (var i = 0; i < 12; i++) {
          final s = cubit.state as TableActive;
          if (s.projectedState.isGameOver) {
            break;
          }
          if (s.projectedState.pendingPrompt case VisiblePrompt(
            prompt: LifeTriggerPrompt(),
          )) {
            await cubit.submitAction(
              const ResolveLifeTriggerAction(activateTrigger: false),
            );
            continue;
          }
          final battle = s.projectedState.battle;
          if (battle != null && battle.defenderSeat == .p1) {
            if (battle.step == .block) {
              await cubit.submitAction(const DeclareBlockerAction());
            } else if (battle.step == .counter) {
              await cubit.submitAction(const PassCounterStepAction());
            }
            continue;
          }
          break;
        }

        final nextTurnState = cubit.state as TableActive;
        expect(
          nextTurnState.projectedState.turnNumber,
          greaterThan(turnBeforeEnd),
        );
        expect(nextTurnState.projectedState.activePlayer, PlayerSeat.p1);
        expect(cubit.localReplayRecord, isNotNull);
        expect(cubit.localReplayRecord!.actions, isNotEmpty);
      },
    );

    test('concede ends local match immediately', () async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);

      await cubit.startSoloBot(playerDeck: redDeck, botDeck: blueDeck, seed: 3);
      await cubit.concede();

      final active = cubit.state as TableActive;
      expect(active.projectedState.isGameOver, isTrue);
      expect(active.projectedState.winner, PlayerSeat.p2);
      expect(active.projectedState.endReason, EndReason.concede);
    });

    test('configures BotDifficulty per solo match and resets to standard by default', () async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);

      expect(cubit.botDifficulty, BotDifficulty.standard);

      await cubit.startSoloBot(
        playerDeck: redDeck,
        botDeck: blueDeck,
        difficulty: .tactical,
        seed: 9,
      );
      expect(cubit.botDifficulty, BotDifficulty.tactical);

      await cubit.startSoloBot(
        playerDeck: redDeck,
        botDeck: blueDeck,
        difficulty: .novice,
        seed: 10,
      );
      expect(cubit.botDifficulty, BotDifficulty.novice);

      await cubit.startSoloBot(
        playerDeck: redDeck,
        botDeck: blueDeck,
        seed: 11,
      );
      expect(cubit.botDifficulty, BotDifficulty.standard);
    });
  });

  group('TableCubit goldfish mode', () {
    test('passively skips P2 turns and combat defense for smooth deck testing', () async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);

      await cubit.startGoldfish(playerDeck: redDeck, seed: 11);
      await _finishSetup(cubit);

      final turn1 = cubit.state as TableActive;
      expect(turn1.mode, TableMode.goldfish);
      expect(turn1.projectedState.turnNumber, 1);
      expect(turn1.projectedState.activePlayer, PlayerSeat.p1);
      expect(turn1.bottomBoard.activeEnergy, 1);

      // End Turn 1 -> Goldfish P2 immediately passes Turn 2 -> P1 starts Turn 3!
      await cubit.endTurn();
      final turn3 = cubit.state as TableActive;
      expect(turn3.projectedState.turnNumber, 3);
      expect(turn3.projectedState.activePlayer, PlayerSeat.p1);
      expect(turn3.bottomBoard.activeEnergy, 3);

      // Turn 3 allows attacks; tap our Leader then opponent Leader.
      final oppLifeBefore = turn3.topBoard.life.length;
      await cubit.tapBoardTarget(turn3.bottomBoard.leader.instanceId);
      expect(
        (cubit.state as TableActive).selectedAttackerInstanceId,
        turn3.bottomBoard.leader.instanceId,
      );
      await cubit.tapBoardTarget(turn3.topBoard.leader.instanceId);

      // Goldfish passively declines block & passes counter so damage resolves.
      final afterAttack = cubit.state as TableActive;
      expect(afterAttack.projectedState.battle, isNull);
      expect(afterAttack.topBoard.life.length, oppLifeBefore - 1);
    });
  });

  group('TableCubit online mode', () {
    late FakeMatchSessionRepository repo;
    late ProjectedGameState sampleSnapshot;

    setUp(() {
      repo = FakeMatchSessionRepository();
      final engine = GameEngine(catalog);
      var state = engine
          .createMatch(
            matchId: 'online-99',
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 42,
          )
          .valueOrNull!;
      final decider = state.firstPlayer;
      state = engine
          .applyAction(
            state,
            decider,
            const ChooseTurnOrderAction(goFirst: true),
          )
          .valueOrNull!;
      state = engine
          .applyAction(
            state,
            state.firstPlayer,
            const MulliganAction(keepHand: true),
          )
          .valueOrNull!;
      state = engine
          .applyAction(
            state,
            state.firstPlayer.opponent,
            const MulliganAction(keepHand: true),
          )
          .valueOrNull!;
      sampleSnapshot = projectGameState(state, .p1);
    });

    tearDown(() => repo.dispose());

    blocTest<TableCubit, TableState>(
      'connects, receives snapshot, submits actions, handles rejections and presence',
      build: () => TableCubit(catalog: catalog, onlineRepository: repo),
      act: (cubit) async {
        await cubit.joinOnlineMatch(matchId: 'online-99');
        repo.emit(
          MatchSnapshotMessage(
            state: sampleSnapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await pumpEventQueue();
        await cubit.endTurn();
        repo.emit(
          MatchActionRejectedMessage(
            code: .notYourTurn,
            message: 'Wait for your turn.',
            currentSequence: sampleSnapshot.sequence,
          ),
        );
        await pumpEventQueue();
        repo.emit(const MatchPresenceMessage(seat: .p2, connected: false));
        await pumpEventQueue();
        repo.emit(const MatchPresenceMessage(seat: .p2, connected: true));
        await pumpEventQueue();
      },
      verify: (cubit) {
        expect(repo.connectedMatchIds, ['online-99']);
        expect(repo.sentMessages, hasLength(1));
        final sent = repo.sentMessages.single as SubmitMatchActionMessage;
        expect(sent.expectedSequence, sampleSnapshot.sequence);
        expect(sent.action, isA<EndMainPhaseAction>());

        final finalState = cubit.state as TableActive;
        expect(finalState.mode, TableMode.online);
        expect(finalState.p1Handle, 'Captain');
        expect(finalState.p2Handle, 'Rival');
        expect(finalState.errorBanner, 'Wait for your turn.');
        expect(finalState.opponentConnected, isTrue);
      },
      expect: () => [
        const TableConnecting(matchId: 'online-99'),
        isA<TableActive>().having(
          (s) => s.opponentConnected,
          'opponentConnected',
          isTrue,
        ),
        isA<TableActive>().having(
          (s) => s.errorBanner,
          'errorBanner',
          'Wait for your turn.',
        ),
        isA<TableActive>().having(
          (s) => s.opponentConnected,
          'opponentConnected',
          isFalse,
        ),
        isA<TableActive>().having(
          (s) => s.opponentConnected,
          'opponentConnected',
          isTrue,
        ),
      ],
    );

    test('goes on after a card that the match remembers', () async {
      final repository = FakeMatchSessionRepository();
      addTearDown(repository.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repository);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'm1');
      final state = GameEngine(catalog)
          .createMatch(matchId: 'm1', seed: 1, p1Deck: redDeck, p2Deck: redDeck)
          .valueOrNull!;
      repository.emit(
        MatchSnapshotMessage(
          state: projectGameState(
            state.copyWith(
              remembered: {
                (
                  what: TurnEvent.values.first,
                  seat: .p2,
                  cardId: state.p2.leader.instanceId,
                  cost: 1,
                ),
              },
            ),
            .p1,
          ),
          p1Handle: 'A',
          p2Handle: 'B',
        ),
      );
      await pumpEventQueue();
      expect(cubit.state, isA<TableActive>());
    });

    test('asks for a reload when the server has other cards', () async {
      final own = CardDefinition(
        id: 'OWN-001',
        name: 'Example Leader',
        type: .leader,
        colors: const {.red},
        power: 5000,
        life: 5,
      );
      final serverCatalog = CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'server',
          name: 'Server',
          version: '1',
          cards: [...catalog.manifest.cards, own],
        ),
      );
      final created = GameEngine(serverCatalog).createMatch(
        matchId: 'own',
        seed: 1,
        p1Deck: DeckList(
          name: 'Own',
          leaderId: own.id,
          mainDeck: redDeck.mainDeck,
        ),
        p2Deck: redDeck,
      );
      final snapshot = MatchSnapshotMessage(
        state: projectGameState(
          (created as EngineOk<GameState>).value,
          .spectator,
        ),
        p1Handle: 'A',
        p2Handle: 'B',
      );
      for (final (cards, matcher) in [
        (
          catalog,
          isA<TableError>().having(
            (s) => s.message,
            'message',
            contains('Open the app again'),
          ),
        ),
        (serverCatalog, isA<TableActive>()),
      ]) {
        final transport = FakeMatchSessionRepository();
        final cubit = TableCubit(catalog: cards, onlineRepository: transport);
        await cubit.joinOnlineMatch(matchId: 'own');
        transport.emit(snapshot);
        await pumpEventQueue();
        expect(cubit.state, matcher);
        await cubit.close();
        await transport.dispose();
      }
    });

    blocTest<TableCubit, TableState>(
      'emits TableError when connection fails',
      build: () {
        repo.connectError = Exception('Socket refused');
        return TableCubit(catalog: catalog, onlineRepository: repo);
      },
      act: (cubit) => cubit.joinOnlineMatch(matchId: 'bad-match'),
      expect: () => [
        const TableConnecting(matchId: 'bad-match'),
        isA<TableError>().having(
          (s) => s.message,
          'message',
          contains('Socket refused'),
        ),
      ],
    );
  });

  group('TableCubit replay mode', () {
    test('steps, seeks, switches viewer perspective, and blocks mutations', () async {
      // Record a real deterministic match in goldfish mode first.
      final recorder = TableCubit(catalog: catalog);
      addTearDown(recorder.close);
      await recorder.startGoldfish(playerDeck: redDeck, seed: 19);
      await _finishSetup(recorder);
      await recorder.endTurn();
      final record = recorder.localReplayRecord!;
      expect(record.actions.length, greaterThanOrEqualTo(4));

      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);

      await cubit.loadReplay(
        record: record,
        p1Handle: 'Alice',
        p2Handle: 'Bob',
      );
      final atStart = cubit.state as TableActive;
      expect(atStart.mode, TableMode.replay);
      expect(atStart.replayStep, 0);
      expect(atStart.replayTotalSteps, record.actions.length);
      expect(atStart.projectedState.viewer, ViewerRole.spectator);
      expect(atStart.bottomBoard.visibleHand, isNull);

      cubit.stepReplay(1);
      expect((cubit.state as TableActive).replayStep, 1);

      cubit.seekReplay(record.actions.length);
      final atEnd = cubit.state as TableActive;
      expect(atEnd.replayStep, record.actions.length);
      expect(atEnd.projectedState.turnNumber, greaterThanOrEqualTo(3));

      // Switch perspective to P1 -> P1 hand becomes visible.
      cubit.setReplayViewer(.p1);
      final asP1 = cubit.state as TableActive;
      expect(asP1.projectedState.viewer, ViewerRole.p1);
      expect(asP1.bottomBoard.visibleHand, isNotNull);
      expect(asP1.topBoard.visibleHand, isNull);

      // Switch perspective to P2 -> P2 board moves to bottom with visible hand.
      cubit.setReplayViewer(.p2);
      final asP2 = cubit.state as TableActive;
      expect(asP2.bottomSeat, PlayerSeat.p2);
      expect(asP2.bottomBoard.visibleHand, isNotNull);

      // Rewind one step.
      cubit.stepReplay(-1);
      expect(
        (cubit.state as TableActive).replayStep,
        record.actions.length - 1,
      );

      // Submitting gameplay actions is a no-op in replay mode.
      final beforeSubmit = cubit.state;
      await cubit.endTurn();
      expect(cubit.state, beforeSubmit);
    });
  });
}
