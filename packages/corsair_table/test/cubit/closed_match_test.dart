import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';

/// What somebody sees who watches a match on the device of another player, when
/// that player leaves it.
void main() {
  final catalog = buildStarterCatalog();
  late FakeMatchSessionRepository server;
  late TableCubit cubit;
  late int retries;

  setUp(() async {
    retries = 0;
    server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    cubit = TableCubit(
      catalog: catalog,
      onlineRepository: server,
      reconnectDelay: (_) async => retries++,
    );
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'shared-0123456789abcdef');
  });

  GameState match() => GameEngine(catalog)
      .createMatch(
        matchId: 'solo-1',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;

  Future<void> show(GameState state) async {
    server.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, .spectator),
        p1Handle: 'Captain',
        p2Handle: 'Rival',
      ),
    );
    await pumpEventQueue();
  }

  Future<void> close() async {
    server.emit(const MatchClosedMessage());
    await pumpEventQueue();
  }

  test('the table stays and says that the player left', () async {
    await show(match());
    await close();
    final table = cubit.state as TableActive;
    expect(table.errorBanner, startsWith('Captain has left the table'));
    expect(table.reconnecting, isFalse);
    expect(retries, 0);
  });

  test('after the end of the match there is nothing to add', () async {
    await show(match().copyWith(phase: .gameOver, clearPrompt: true));
    await close();
    final table = cubit.state as TableActive;
    expect(table.errorBanner, isNull);
    expect(table.projectedState.isGameOver, isTrue);
  });

  test('without a table, the match is over', () async {
    await close();
    expect(
      cubit.state,
      isA<TableError>().having((it) => it.message, 'message', contains('over')),
    );
    expect(retries, 0);
  });
}
