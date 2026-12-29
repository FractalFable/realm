import 'dart:async';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:web_socket/web_socket.dart';

class _FakeWebSocket implements WebSocket {
  final StreamController<WebSocketEvent> controller =
      StreamController<WebSocketEvent>.broadcast();
  bool closed = false;

  @override
  Stream<WebSocketEvent> get events => controller.stream;

  @override
  String get protocol => '';

  @override
  void sendText(String s) {}

  @override
  void sendBytes(Uint8List b) {}

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    if (!controller.isClosed) {
      await controller.close();
    }
  }
}

class _FlakyMatchSessionRepository extends FakeMatchSessionRepository {
  int failNextConnects = 0;
  int disconnectCount = 0;
  final Map<String, Completer<void>> connectGates = {};

  @override
  Future<void> connect(String matchId) async {
    final gate = connectGates.remove(matchId);
    if (gate != null) await gate.future;
    if (failNextConnects > 0) {
      failNextConnects--;
      throw Exception('Transient socket failure');
    }
    await super.connect(matchId);
  }

  @override
  Future<void> disconnect() async {
    disconnectCount++;
    await super.disconnect();
  }
}

void main() {
  late CardCatalog catalog;
  late ProjectedGameState p1Snapshot;
  late ProjectedGameState p2Snapshot;
  late ProjectedGameState spectatorSnapshot;

  setUp(() {
    catalog = buildStarterCatalog();
    final engine = GameEngine(catalog);
    var state = engine
        .createMatch(
          matchId: 'online-rc',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 7,
        )
        .valueOrNull!;
    state = engine
        .applyAction(
          state,
          state.firstPlayer,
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
    p1Snapshot = projectGameState(state, .p1);
    p2Snapshot = projectGameState(state, .p2);
    spectatorSnapshot = projectGameState(state, .spectator);
  });

  group('WebSocketMatchRepository disconnects', () {
    test(
      'emits once on unexpected CloseReceived and ignores manual disconnect',
      () async {
        final sockets = <_FakeWebSocket>[];
        final repo = WebSocketMatchRepository(
          ClientEndpointConfig(apiBaseUrl: Uri.https('example.com')),
          connectSocket: (_) async {
            final socket = _FakeWebSocket();
            sockets.add(socket);
            return socket;
          },
        );
        addTearDown(repo.dispose);
        var dropCount = 0;
        final sub = repo.disconnects.listen((_) => dropCount++);
        addTearDown(sub.cancel);

        await repo.connect('m1');
        sockets.single.controller.add(CloseReceived());
        await sockets.single.controller.close();
        await pumpEventQueue();
        expect(dropCount, 1);

        await repo.connect('m1');
        await repo.disconnect();
        await pumpEventQueue();
        expect(dropCount, 1);
      },
    );
  });

  group('TableCubit auto-reconnect and presence deadline', () {
    test(
      'retries with bounded exponential backoff and sends RequestResyncMessage',
      () async {
        final repo = _FlakyMatchSessionRepository();
        addTearDown(repo.dispose);
        final recordedDelays = <Duration>[];
        final cubit = TableCubit(
          catalog: catalog,
          onlineRepository: repo,
          reconnectDelay: (d) async => recordedDelays.add(d),
        );
        addTearDown(cubit.close);

        await cubit.joinOnlineMatch(matchId: 'online-rc');
        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await pumpEventQueue();

        repo
          ..failNextConnects = 2
          ..emitDisconnect();
        await pumpEventQueue();

        expect(recordedDelays, [
          const Duration(milliseconds: 500),
          const Duration(seconds: 1),
          const Duration(seconds: 2),
        ]);
        expect(repo.sentMessages.single, isA<RequestResyncMessage>());
        expect((cubit.state as TableActive).reconnecting, isTrue);

        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await pumpEventQueue();
        expect((cubit.state as TableActive).reconnecting, isFalse);
      },
    );

    test('tries for longer than the server waits, then says so', () async {
      final repo = _FlakyMatchSessionRepository();
      addTearDown(repo.dispose);
      final recordedDelays = <Duration>[];
      final cubit = TableCubit(
        catalog: catalog,
        onlineRepository: repo,
        reconnectDelay: (d) async => recordedDelays.add(d),
      );
      addTearDown(cubit.close);

      await cubit.joinOnlineMatch(matchId: 'online-rc');
      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();

      repo
        ..failNextConnects = 1000
        ..emitDisconnect();
      await pumpEventQueue();

      expect(recordedDelays.take(4), const [
        Duration(milliseconds: 500),
        Duration(seconds: 1),
        Duration(seconds: 2),
        Duration(seconds: 4),
      ]);
      expect(
        recordedDelays.fold(Duration.zero, (sum, delay) => sum + delay),
        greaterThan(const Duration(minutes: 10)),
      );
      final latest = cubit.state as TableActive;
      expect(latest.reconnecting, isFalse);
      expect(latest.errorBanner, contains('The connection is lost'));
    });

    test('cancels in-flight reconnect on reset and startSoloBot', () async {
      final repo = _FlakyMatchSessionRepository();
      addTearDown(repo.dispose);
      var pending = Completer<void>();
      final cubit = TableCubit(
        catalog: catalog,
        onlineRepository: repo,
        reconnectDelay: (_) => pending.future,
      );
      addTearDown(cubit.close);

      await cubit.joinOnlineMatch(matchId: 'online-rc');
      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();

      repo.emitDisconnect();
      await pumpEventQueue();
      expect((cubit.state as TableActive).reconnecting, isTrue);

      await cubit.reset();
      pending.complete();
      await pumpEventQueue();
      expect(cubit.state, const TableIdle());
      expect(repo.connectedMatchIds, ['online-rc']);

      pending = Completer<void>();
      await cubit.joinOnlineMatch(matchId: 'online-rc-2');
      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();
      repo.emitDisconnect();
      await pumpEventQueue();
      await cubit.startSoloBot(playerDeck: buildStarterDeck(.red), seed: 5);
      pending.complete();
      await pumpEventQueue();
      expect((cubit.state as TableActive).mode, TableMode.soloBot);
    });

    test(
      'tracks opponentReconnectDeadlineMs for p1, p2, and spectator',
      () async {
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final cubit = TableCubit(
          catalog: catalog,
          onlineRepository: repo,
          nowMs: () => 100000,
        );
        addTearDown(cubit.close);

        await cubit.joinOnlineMatch(matchId: 'online-rc');
        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await pumpEventQueue();
        repo.emit(
          const MatchPresenceMessage(
            seat: .p2,
            connected: false,
            reconnectRemainingMs: 20000,
          ),
        );
        await pumpEventQueue();
        expect(
          (cubit.state as TableActive).opponentReconnectDeadlineMs,
          120000,
        );

        // Resync snapshot preserving disconnected seat keeps deadline intact.
        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
            p2Connected: false,
          ),
        );
        await pumpEventQueue();
        expect(
          (cubit.state as TableActive).opponentReconnectDeadlineMs,
          120000,
        );

        // Spectator sees earliest deadline across both disconnected seats.
        repo
          ..emit(
            MatchSnapshotMessage(
              state: spectatorSnapshot,
              p1Handle: 'Captain',
              p2Handle: 'Rival',
              p2Connected: false,
            ),
          )
          ..emit(
            const MatchPresenceMessage(
              seat: .p1,
              connected: false,
              reconnectRemainingMs: 10000,
            ),
          );
        await pumpEventQueue();
        expect(
          (cubit.state as TableActive).opponentReconnectDeadlineMs,
          110000,
        );

        // P2 viewer sees P1's deadline and clears it when P1 reconnects.
        repo.emit(
          MatchSnapshotMessage(
            state: p2Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
            p1Connected: false,
            p2Connected: false,
          ),
        );
        await pumpEventQueue();
        expect(
          (cubit.state as TableActive).opponentReconnectDeadlineMs,
          110000,
        );

        repo.emit(const MatchPresenceMessage(seat: .p1, connected: true));
        await pumpEventQueue();
        expect(
          (cubit.state as TableActive).opponentReconnectDeadlineMs,
          isNull,
        );
      },
    );

    test(
      'stale joinOnlineMatch resolution does not disconnect newer session',
      () async {
        final repo = _FlakyMatchSessionRepository();
        addTearDown(repo.dispose);
        final m1Gate = Completer<void>();
        repo.connectGates['m1'] = m1Gate;
        final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
        addTearDown(cubit.close);

        final join1 = cubit.joinOnlineMatch(matchId: 'm1');
        await pumpEventQueue();
        await cubit.joinOnlineMatch(matchId: 'm2');
        final disconnectsAfterM2 = repo.disconnectCount;

        m1Gate.complete();
        await join1;
        await pumpEventQueue();

        expect(repo.isConnected, isTrue);
        expect(repo.disconnectCount, disconnectsAfterM2);
      },
    );

    test('mid-backoff snapshot keeps reconnecting true and exhausted resync send disconnects', () async {
      final repo = _FlakyMatchSessionRepository();
      addTearDown(repo.dispose);
      final backoffGate = Completer<void>();
      final cubit = TableCubit(
        catalog: catalog,
        onlineRepository: repo,
        reconnectDelay: (_) => backoffGate.future,
      );
      addTearDown(cubit.close);

      await cubit.joinOnlineMatch(matchId: 'online-rc');
      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();

      repo.emitDisconnect();
      await pumpEventQueue();
      expect((cubit.state as TableActive).reconnecting, isTrue);

      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();
      expect((cubit.state as TableActive).reconnecting, isTrue);

      await cubit.submitAction(const ConcedeAction());
      expect(
        (cubit.state as TableActive).errorBanner,
        'Wait until the connection is back.',
      );
      expect(repo.sentMessages, isEmpty);

      repo.sendError = Exception('Resync write failed');
      backoffGate.complete();
      await pumpEventQueue();

      final latest = cubit.state as TableActive;
      expect(latest.reconnecting, isFalse);
      expect(latest.errorBanner, contains('The connection is lost'));
      expect(repo.isConnected, isFalse);
    });

    test('close cancels in-flight reconnect without reconnecting', () async {
      final repo = _FlakyMatchSessionRepository();
      addTearDown(repo.dispose);
      final backoffGate = Completer<void>();
      final cubit = TableCubit(
        catalog: catalog,
        onlineRepository: repo,
        reconnectDelay: (_) => backoffGate.future,
      );

      await cubit.joinOnlineMatch(matchId: 'online-rc');
      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();

      repo.emitDisconnect();
      await pumpEventQueue();
      await cubit.close();
      backoffGate.complete();
      await pumpEventQueue();
      expect(repo.connectedMatchIds, ['online-rc']);
    });
  });

  group('GameTableScreen reconnect banner and offline countdown chip', () {
    for (final (label, brightness, seed) in [
      ('light burgundy', Brightness.light, 0xFF6B2D5C),
      ('dark emerald', Brightness.dark, 0xFF0B6E4F),
    ]) {
      testWidgets('renders banner and ticking countdown ($label)', (
        tester,
      ) async {
        var clockMs = 100000;
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final pending = Completer<void>();
        final cubit = TableCubit(
          catalog: catalog,
          onlineRepository: repo,
          reconnectDelay: (_) => pending.future,
          nowMs: () => clockMs,
        );
        addTearDown(cubit.close);

        await cubit.joinOnlineMatch(matchId: 'online-rc');
        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await Future<void>.microtask(() {});

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          RealmApp(
            title: 'Example Realm',
            branding: VenueBranding(
              name: 'Example Venue',
              primaryColorArgb: seed,
            ),
            brightness: brightness,
            home: BlocProvider.value(
              value: cubit,
              child: GameTableScreen(nowMs: () => clockMs),
            ),
          ),
        );
        await tester.pumpAndSettle();

        repo.emit(
          const MatchPresenceMessage(
            seat: .p2,
            connected: false,
            reconnectRemainingMs: 30000,
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Opponent offline · 30s'), findsOneWidget);

        clockMs += 2000;
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Opponent offline · 28s'), findsOneWidget);

        // Reconnecting banner is non-destructive and keeps the playmat visible.
        repo.emitDisconnect();
        await tester.pump();
        await tester.pump();
        expect(
          find.byKey(const ValueKey('corsair_reconnecting_banner')),
          findsOneWidget,
        );
        expect(find.text('Reconnecting…'), findsOneWidget);
        expect(find.text('Captain'), findsWidgets);

        // Opponent reconnect cancels countdown chip cleanly.
        repo.emit(const MatchPresenceMessage(seat: .p2, connected: true));
        await tester.pump();
        await tester.pump();
        expect(
          find.byKey(const ValueKey('corsair_opponent_offline_chip')),
          findsNothing,
        );
        expect(find.text('Opponent Offline'), findsNothing);

        // Completing reconnect + snapshot clears Reconnecting banner.
        pending.complete();
        await tester.pump();
        await tester.pump();
        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(
          find.byKey(const ValueKey('corsair_reconnecting_banner')),
          findsNothing,
        );

        // Null deadline falls back to 'Opponent Offline'.
        repo.emit(const MatchPresenceMessage(seat: .p2, connected: false));
        await tester.pump();
        await tester.pump();
        expect(find.text('Opponent Offline'), findsOneWidget);

        // Updating deadline mid-countdown recalculates remaining seconds.
        repo.emit(
          const MatchPresenceMessage(
            seat: .p2,
            connected: false,
            reconnectRemainingMs: 10000,
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Opponent offline · 10s'), findsOneWidget);

        // Past deadline clamps cleanly to 0s.
        repo.emit(
          const MatchPresenceMessage(
            seat: .p2,
            connected: false,
            reconnectRemainingMs: -5000,
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Opponent offline · 0s'), findsOneWidget);
      });
    }
  });
}
