import 'dart:convert';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart' show SessionDto;
import 'package:realm_ui/realm_ui.dart';
import 'package:web_socket/testing.dart';
import 'package:web_socket/web_socket.dart';

const _id = 'shared-0123456789abcdef';

void main() {
  late MemoryAppStorage storage;
  late FakeSharedMatchRepository server;
  late FakeMatchSessionRepository connection;
  late FakeMatchSessionRepository own;
  late List<ShareMessage> shared;

  setUp(() {
    storage = MemoryAppStorage();
    connection = FakeMatchSessionRepository();
    own = FakeMatchSessionRepository();
    addTearDown(own.dispose);
    shared = [];
    server = FakeSharedMatchRepository()
      ..onWatch = (() => connection)
      ..onOpen = (_) async {
        final (device, end) = fakes();
        end.events.listen((event) {
          if (event case TextDataReceived(:final text)) {
            shared.add(
              ShareMessage.fromJson(jsonDecode(text) as Map<String, Object?>),
            );
          }
        });
        end.sendText(jsonEncode(const WatchersMessage(1).toJson()));
        return device;
      };
  });

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pumpAndSettle();
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    String? at,
    MatchServerMessage? then,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(
          storage: storage,
          matchRepository: own,
          authRepository: FakePlayerAuthRepository(
            session: const SessionDto(
              accountId: 'ana',
              email: 'ana@example.com',
              role: .member,
              idleMinutes: 60,
            ),
          ),
          sharedMatches: server,
          sessionStatus: CorsairSessionStatus(),
        ),
        initialLocation: at,
      ),
    );
    if (then != null) {
      // Until it comes, there is a spinner.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      connection.emit(then);
    }
    await tester.pumpAndSettle();
  }

  T last<T extends ShareMessage>() => shared.whereType<T>().last;

  testWidgets('who watches a voyage knows its cards and treasures', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'corsair_mode_voyage_button');
    await tap(tester, 'corsair_voyage_start_0');
    await tap(tester, 'corsair_voyage_place_0_0');
    await tap(tester, 'corsair_voyage_fight');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final setup = last<ShareSetupMessage>().setup;
    final state = last<ShareTableMessage>().state;
    expect(setup.mode, SharedMatchMode.voyage);
    // The first opponent is hurt already: its Leader is a card of this fight.
    expect(
      setup.cards.map((card) => card.id),
      contains(state.p2.leader.cardId),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // The device sends no pictures: they come from the cards of who watches.
    server.setups[_id] = SharedMatchSetup(
      matchId: setup.matchId,
      mode: setup.mode,
      opponentHandle: setup.opponentHandle,
      cards: setup.cards,
      treasures: const {
        .p1: [Treasure(id: 'compass', name: 'Compass', text: 'More.')],
      },
    );
    await open(
      tester,
      at: CorsairRoutes.match(_id),
      then: MatchSnapshotMessage(
        state: state,
        p1Handle: 'Ana',
        p2Handle: 'Rival',
      ),
    );
    final table = tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>();
    expect(table.catalog[state.p2.leader.cardId], isNotNull);
    expect(find.text('Ana'), findsWidgets);
    final shown = tester.widget<GameTableScreen>(find.byType(GameTableScreen));
    expect(shown.treasures[PlayerSeat.p1]!.single.picture, isNotEmpty);
    expect(byName('corsair_go_first'), findsNothing);
    expect(tester.takeException(), isNull);

    await tap(tester, 'corsair_back');
    expect(byName('corsair_mode_voyage_button'), findsOneWidget);
  });

  testWidgets('the own match opens from the table of another one', (
    tester,
  ) async {
    server.setups[_id] = SharedMatchSetup(
      matchId: newSharedMatchId(),
      mode: .solo,
      opponentHandle: 'Rival',
    );
    final match = GameEngine(buildStarterCatalog())
        .createMatch(
          matchId: 'own-1',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 5,
        )
        .valueOrNull!;
    MatchSnapshotMessage table(ViewerRole viewer, String handle) =>
        MatchSnapshotMessage(
          state: projectGameState(match, viewer),
          p1Handle: handle,
          p2Handle: 'Rival',
        );
    await open(
      tester,
      at: CorsairRoutes.match(_id),
      then: table(.spectator, 'Ben'),
    );
    expect(connection.isConnected, isTrue);

    GoRouter.of(tester.element(find.byType(GameTableScreen)))
        .go(CorsairRoutes.match('own-1'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    own.emit(table(.p1, 'Ana'));
    await tester.pumpAndSettle();
    await tester.runAsync(pumpEventQueue);
    expect(connection.isConnected, isFalse);
    expect(own.isConnected, isTrue);
    final shown = tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>()
        .state;
    expect((shown as TableActive).p1Handle, 'Ana');
  });

  testWidgets('a solo match says that it is one', (tester) async {
    await open(tester, at: '/play/solo?seed=42');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(last<ShareSetupMessage>().setup.mode, SharedMatchMode.solo);
    expect(last<ShareSetupMessage>().setup.cards, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('says when the device of the player does not answer', (
    tester,
  ) async {
    server.setups[_id] = SharedMatchSetup(
      matchId: newSharedMatchId(),
      mode: .solo,
      opponentHandle: 'Rival',
    );
    final match = GameEngine(buildStarterCatalog())
        .createMatch(
          matchId: 'solo-1',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 5,
        )
        .valueOrNull!;
    // The spinner never settles.
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies.offline(
          storage: storage,
          matchRepository: own,
          sharedMatches: server,
        ),
        initialLocation: CorsairRoutes.match(_id),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Waiting for the table'), findsOneWidget);
    expect(find.textContaining(_id), findsNothing);
    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(find.textContaining('has not answered yet'), findsOneWidget);

    connection.emit(
      MatchSnapshotMessage(
        state: projectGameState(match, .spectator),
        p1Handle: 'Ana',
        p2Handle: 'Rival',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('has not answered yet'), findsNothing);
    expect(find.text('Ana'), findsWidgets);
  });

  testWidgets('a match that is over says so and leads back', (tester) async {
    await open(tester, at: CorsairRoutes.match(_id));
    expect(find.text('This match is over.'), findsOneWidget);
    await tap(tester, 'corsair_watched_match_back');
    expect(byName('corsair_mode_voyage_button'), findsOneWidget);
  });

  testWidgets('the switch in the settings keeps matches here', (tester) async {
    await open(tester);
    await tap(tester, 'corsair_settings_button');
    await tap(tester, 'corsair_settings_sharing');
    expect(
      tester.widget<RealmSwitchTile>(byName('corsair_settings_sharing')).value,
      isFalse,
    );
    await open(tester, at: '/play/solo?seed=42');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(shared, isEmpty);
  });
}
