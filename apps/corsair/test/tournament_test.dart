import 'package:corsair/src/corsair_app.dart';
import 'package:corsair/src/updates/app_updates.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

void main() {
  late FakeTournamentRepository tournaments;
  late FakeMatchSessionRepository matches;

  Finder byName(String name) => find.byKey(ValueKey(name));

  /// The time to get ready runs, so this does not settle.
  Future<void> pass(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await pass(tester);
    await tester.tap(byName(name));
    await pass(tester);
  }

  /// A tournament of two, whose only game goes on as [matchId] or is due.
  TournamentDto due({String? matchId}) => TournamentDto(
    id: 'cup',
    name: 'Friday Night',
    status: .running,
    hostHandle: 'Ben',
    isHost: false,
    players: const {1: 'Ann', 2: 'Ben'},
    now: DateTime.utc(2026),
    me: 1,
    tournament: Tournament(
      players: const [
        TournamentPlayer(number: 1, lot: 1),
        TournamentPlayer(number: 2, lot: 2),
      ],
      swissRounds: 1,
      bracketSize: 0,
      rounds: [
        TournamentRound(
          isBracket: false,
          pairings: [
            TournamentPairing(
              first: 1,
              second: 2,
              since: DateTime.utc(2026),
              matchId: matchId,
            ),
          ],
        ),
      ],
    ),
  );

  Future<void> open(
    WidgetTester tester, {
    required String at,
    List<TournamentDto>? found,
    Size size = const Size(1280, 900),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tournaments = FakeTournamentRepository(
      isSignedIn: found != null,
      tournaments: found ?? [],
    );
    matches = FakeMatchSessionRepository();
    addTearDown(matches.dispose);
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(
          tournamentRepository: tournaments,
          matchRepository: matches,
          authRepository: FakePlayerAuthRepository(
            session: found == null
                ? null
                : const SessionDto(
                    accountId: 'acc-1',
                    email: 'captain@example.com',
                    role: .member,
                    idleMinutes: 60,
                  ),
          ),
        ),
        initialLocation: at,
      ),
    );
    await pass(tester);
  }

  testWidgets('from the lobby to a tournament and back', (tester) async {
    await open(tester, at: CorsairRoutes.lobby, found: [due()]);
    await tap(tester, 'corsair_lobby_tournaments_button');
    // Every page says that a game is due, but not twice.
    expect(byName('corsair_tournament_notice'), findsOneWidget);
    await tap(tester, 'corsair_tournament_cup');
    expect(byName('corsair_tournament_notice'), findsNothing);
    expect(byName('corsair_tournament_ready'), findsOneWidget);
    await tap(tester, 'corsair_tournament_back');
    await tap(tester, 'corsair_tournaments_back');
    expect(byName('corsair_lobby_tournaments_button'), findsOneWidget);
  });

  testWidgets('without an account, the page leads to one', (tester) async {
    await open(tester, at: CorsairRoutes.tournament('cup'));
    await tap(tester, 'corsair_tournaments_sign_in');
    expect(find.byType(TournamentScreen), findsNothing);
    expect(tournaments.calls, isEmpty);
  });

  testWidgets('the app waits with a new version until it is over', (
    tester,
  ) async {
    bool mayRestart() =>
        tester.widget<UpdateWatch>(find.byType(UpdateWatch)).mayRestart();
    await open(tester, at: CorsairRoutes.tournament('cup'), found: []);
    expect(mayRestart(), isTrue);
    // It opens there again, but only between two tournaments.
    expect(CorsairRoutes.canOpenAgain('/tournaments/cup'), isTrue);
    await open(tester, at: CorsairRoutes.lobby, found: [due()]);
    expect(mayRestart(), isFalse);
  });

  testWidgets('a small table has room for the notice', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 40);
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      await open(
        tester,
        at: '${CorsairRoutes.playSolo}?seed=42',
        found: [due()],
        size: size,
      );
      expect(byName('corsair_tournament_notice'), findsOneWidget);
      expect(
        MediaQuery.paddingOf(tester.element(find.byType(GameTableScreen))).top,
        size.height < 400 ? 40 : 0,
      );
      expect(tester.takeException(), isNull);
      expect(
        byName('corsair_tournament_notice_ready').hitTestable(),
        findsOneWidget,
      );
    }
  });

  testWidgets('a game opens from any page, and leads back', (tester) async {
    await open(tester, at: CorsairRoutes.decks, found: [due()]);
    tournaments.onAct = (_, _) async {
      final now = due(matchId: 'm1');
      tournaments.tournaments = [now];
      return Ok(now);
    };
    await tap(tester, 'corsair_tournament_notice_ready');
    expect(matches.connectedMatchIds, ['m1']);
    final table = tester.widget<GameTableScreen>(find.byType(GameTableScreen));
    expect(table.exitLabel, 'Return to Tournament');
    table.onBack!();
    await pass(tester);
    expect(find.byType(TournamentScreen), findsOneWidget);
    // Who left stays away until they say so.
    await tester.pump(TournamentsCubit.askInterval * 2);
    expect(find.byType(GameTableScreen), findsNothing);
    await tap(tester, 'corsair_tournament_open_match');
    expect(find.byType(GameTableScreen), findsOneWidget);
    // The old connection closes outside of the clock of the test.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await pass(tester);
  });
}
