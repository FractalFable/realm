import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket/testing.dart';
import 'package:web_socket/web_socket.dart';

/// One connection, seen from the server.
class _Line(final String id, final WebSocket socket) {
  this {
    socket.events.listen((event) {
      if (event case TextDataReceived(:final text)) {
        heard.add(
          ShareMessage.fromJson(jsonDecode(text) as Map<String, Object?>),
        );
      }
    }, onDone: () => isClosed = true);
  }

  final List<ShareMessage> heard = [];
  bool isClosed = false;

  void watchers(int count) =>
      socket.sendText(jsonEncode(WatchersMessage(count).toJson()));

  Iterable<T> all<T extends ShareMessage>() => heard.whereType<T>();
}

void main() {
  final lines = <_Line>[];
  late FakeSharedMatchRepository server;
  late TableCubit table;
  MatchSharer? sharer;

  setUp(() {
    lines.clear();
    server = FakeSharedMatchRepository()
      ..onOpen = (id) async {
        final (device, end) = fakes();
        lines.add(_Line(id, end));
        return device;
      };
    table = TableCubit(catalog: buildStarterCatalog());
  });

  tearDown(() async {
    sharer?.dispose();
    sharer = null;
    await table.close();
  });

  MatchSharer share({
    SharedMatchMode? mode,
    List<CardDefinition> cards = const [],
    Duration silence = const Duration(seconds: 50),
    Duration pause = const Duration(milliseconds: 20),
  }) => sharer = MatchSharer(
    table,
    server,
    mode: mode,
    cards: cards,
    pause: pause,
    silence: silence,
    firstRetry: const Duration(milliseconds: 10),
  );

  Future<void> play() => table.startSoloBot(
    playerDeck: buildStarterDeck(.red),
    botDeck: buildStarterDeck(.blue),
    seed: 7,
    playerHandle: 'Captain',
    botHandle: 'Rival',
  );

  Future<void> wait([int milliseconds = 60]) =>
      Future.delayed(Duration(milliseconds: milliseconds));

  test('says what is played, and shows the table only to somebody', () async {
    share(mode: .voyage, cards: [buildStarterCatalog().byId.values.first]);
    await wait();
    expect(lines, isEmpty, reason: 'There is no match yet.');

    await play();
    await wait();
    final line = lines.single;
    expect(isSharedMatchId(line.id), isTrue);
    final setup = line.all<ShareSetupMessage>().single.setup;
    expect(setup.mode, SharedMatchMode.voyage);
    expect(setup.opponentHandle, 'Rival');
    expect(setup.cards, hasLength(1));
    expect(line.all<ShareProgressMessage>(), isNotEmpty);
    expect(line.all<ShareTableMessage>(), isEmpty);

    line.watchers(1);
    await wait();
    expect(sharer?.value, 1);
    final shown = line.all<ShareTableMessage>().last.state;
    expect(shown.viewer, ViewerRole.spectator);
    expect(shown.matchId, setup.matchId);
    expect(
      line.heard.map((it) => jsonEncode(it.toJson())),
      everyElement(isNot(contains('solo_7'))),
    );
    expect(
      shown.sequence,
      (table.state as TableActive).projectedState.sequence,
    );

    line.watchers(0);
    await wait();
    final tables = line.all<ShareTableMessage>().length;
    await table.concede();
    await wait();
    expect(line.all<ShareTableMessage>(), hasLength(tables));
  });

  test('a page that nobody sees sends its table at once, because it can fall '
      'asleep', () async {
    await play();
    final sharer = share();
    await wait();
    final line = lines.single;
    await table.submitAction(const ChooseTurnOrderAction(goFirst: true));
    sharer.isHidden = true;
    await pumpEventQueue();
    int sequence() => (table.state as TableActive).projectedState.sequence;
    expect(line.all<ShareTableMessage>().single.state.sequence, sequence());
    // While it is still awake, the match can go on.
    await table.submitAction(const MulliganAction(keepHand: true));
    await wait();
    expect(line.all<ShareTableMessage>().last.state.sequence, sequence());

    sharer.isHidden = false;
    final tables = line.all<ShareTableMessage>().length;
    await table.concede();
    await wait();
    expect(line.all<ShareTableMessage>(), hasLength(tables));
    expect(line.heard.last, isA<ShareProgressMessage>());
  });

  test('a page that falls asleep keeps nothing from those who watch', () async {
    await play();
    final sharer = share(pause: const Duration(minutes: 1));
    await wait();
    final line = lines.single;
    sharer
      ..isHidden = true
      ..isHidden = false;
    line.watchers(1);
    await wait();
    await table.submitAction(const ChooseTurnOrderAction(goFirst: true));
    await wait();
    final before = line.all<ShareTableMessage>().length;
    sharer.isHidden = true;
    await pumpEventQueue();
    final tables = line.all<ShareTableMessage>().toList();
    expect(tables, hasLength(before + 1));
    expect(
      tables.last.state.sequence,
      (table.state as TableActive).projectedState.sequence,
    );
  });

  test('many changes at once are one table, the last', () async {
    await play();
    share();
    await wait();
    lines.single.watchers(1);
    await wait();
    final before = lines.single.all<ShareTableMessage>().length;
    await table.submitAction(const ChooseTurnOrderAction(goFirst: true));
    await table.submitAction(const MulliganAction(keepHand: true));
    await table.concede();
    await wait();
    final tables = lines.single.all<ShareTableMessage>().toList();
    expect(tables.length - before, inInclusiveRange(1, 2));
    expect(tables.last.state.isGameOver, isTrue);
  });

  test('comes back under the same ID and says everything again', () async {
    await play();
    share();
    await wait();
    lines.single.watchers(2);
    await wait();
    await lines.single.socket.close();
    await wait();
    expect(lines, hasLength(2));
    expect(lines.last.id, lines.first.id);
    String matchOf(_Line line) =>
        line.all<ShareSetupMessage>().single.setup.matchId;
    expect(matchOf(lines.last), matchOf(lines.first));
    // Another match at the same table is another one for them, too.
    await table.concede();
    await table.playAgain();
    await wait();
    final setups = lines.last.all<ShareSetupMessage>();
    expect(setups, hasLength(2));
    expect(setups.last.setup.matchId, isNot(setups.first.setup.matchId));
    expect(sharer?.value, 0);
  });

  test('a server that says nothing any more is left', () async {
    await play();
    share(silence: const Duration(milliseconds: 40));
    await wait(120);
    expect(lines.length, greaterThan(1));
    expect(lines.first.isClosed, isTrue);
  });

  test('the match goes on without a server', () async {
    server.onOpen = (_) async => throw WebSocketException('no');
    await play();
    share();
    await wait();
    expect(table.state, isA<TableActive>());
    expect(sharer?.value, 0);
  });

  test('a replay and what is tried from it stay here', () async {
    await play();
    share();
    await wait();
    await table.concede();
    await table.openLocalReplay();
    await wait();
    expect(lines.single.heard.last, isA<ShareEndMessage>());
    expect(lines.single.isClosed, isTrue);
    table.playFromHere();
    await wait();
    expect((table.state as TableActive).isTry, isTrue);
    expect(lines, hasLength(1));
  });

  test('ends with the table', () async {
    await play();
    share();
    await wait();
    sharer?.dispose();
    sharer = null;
    await wait();
    expect(lines.single.heard.last, isA<ShareEndMessage>());
    expect(lines.single.isClosed, isTrue);
  });
}
