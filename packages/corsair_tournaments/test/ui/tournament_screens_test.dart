import 'dart:ui' as ui;

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../tournaments.dart';

/// `pumpAndSettle` would wait until the time to get ready is over.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  setUpAll(loadRealmFonts);

  late FakeTournamentRepository repository;
  late List<String> opened;
  String? deck;

  setUp(() {
    opened = [];
    deck = 'my-deck';
  });

  /// Shows the page of the tournament [dto], or without one all tournaments.
  Future<void> pump(
    WidgetTester tester, {
    TournamentDto? dto,
    List<TournamentDto> all = const [],
    bool isSignedIn = true,
    Size size = const Size(1280, 900),
    double textScale = 1,
    ui.Brightness brightness = .light,
    int seed = 0xFF1D4ED8,
    bool notice = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repository = FakeTournamentRepository(
      isSignedIn: isSignedIn,
      tournaments: [?dto, ...all],
    );
    final cubit = TournamentsCubit(repository, clock: () => serverTime);
    addTearDown(cubit.close);
    await cubit.load();
    Future<String?> pickDeck(_) async => deck;
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: RealmApp(
          key: UniqueKey(),
          title: 'Test',
          branding: AppBranding(name: 'Test', primaryColorArgb: seed),
          brightness: brightness,
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: RealmPage(
              child: notice
                  ? Column(
                      children: [
                        TournamentNotice(onOpen: opened.add, isAtTop: true),
                      ],
                    )
                  : dto == null
                  ? TournamentsScreen(
                      onOpen: opened.add,
                      pickDeck: pickDeck,
                      onSignIn: () => opened.add('sign-in'),
                      onOpenBots: () => opened.add('bots'),
                      onBack: () => opened.add('back'),
                    )
                  : TournamentScreen(
                      id: dto.id,
                      pickDeck: pickDeck,
                      onOpenMatch: opened.add,
                      onSignIn: () => opened.add('sign-in'),
                      onBack: () => opened.add('back'),
                    ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.tap(byName(name));
    await _settle(tester);
  }

  testWidgets('without an account, one can sign in', (tester) async {
    await pump(tester, isSignedIn: false);
    await tap(tester, 'corsair_tournaments_sign_in');
    expect(opened, ['sign-in']);
  });

  testWidgets('opens a tournament with a bracket and a deck', (tester) async {
    await pump(tester);
    Object? sent;
    repository.onAct = (_, request) async {
      sent = request;
      return Ok(signUp());
    };
    expect(byName('corsair_tournaments_empty'), findsOneWidget);
    await tap(tester, 'corsair_tournaments_create');
    await tap(tester, 'corsair_tournament_create_confirm');
    expect(find.text('Give the tournament a name.'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: byName('corsair_tournament_name').first,
        matching: find.byType(EditableText),
      ),
      ' Friday Night ',
    );
    await tap(tester, 'corsair_tournament_bracket_4');
    await tap(tester, 'corsair_tournament_create_confirm');
    expect(
      sent,
      isA<CreateTournamentRequest>()
          .having((made) => made.name, 'name', 'Friday Night')
          .having((made) => made.bracketSize, 'bracketSize', 4)
          .having((made) => made.deckId, 'deckId', 'my-deck'),
    );
    expect(opened, ['cup']);
  });

  testWidgets('without a deck, nobody signs up', (tester) async {
    deck = null;
    await pump(tester, dto: signUp(me: null, isHost: false));
    await tap(tester, 'corsair_tournament_join');
    expect(repository.calls, isNot(contains('JoinTournament')));

    deck = 'my-deck';
    await tap(tester, 'corsair_tournament_join');
    expect(repository.calls, contains('JoinTournament'));
    expect(find.text('Nobody answers.'), findsOneWidget);
  });

  testWidgets('one player is not enough to start', (tester) async {
    await pump(tester, dto: signUp(count: 1));
    await tap(tester, 'corsair_tournament_start');
    expect(repository.calls, isNot(contains('StartTournament')));

    await pump(tester, dto: signUp(count: 2));
    await tap(tester, 'corsair_tournament_start');
    expect(repository.calls, contains('StartTournament'));
  });

  testWidgets('asks before the host ends it', (tester) async {
    await pump(tester, dto: running());
    await tap(tester, 'corsair_tournament_cancel');
    await tap(tester, 'corsair_tournament_confirm_no');
    expect(repository.calls, isNot(contains('CancelTournament')));

    await tap(tester, 'corsair_tournament_cancel');
    await tap(tester, 'corsair_tournament_confirm_yes');
    expect(repository.calls, contains('CancelTournament'));
  });

  testWidgets('asks before the player leaves for good', (tester) async {
    await pump(tester, dto: signUp());
    // The host has started it, and this page has not heard of it.
    repository.tournaments = [running(count: 4)];
    await tap(tester, 'corsair_tournament_leave');
    expect(repository.calls, isNot(contains('LeaveTournament')));
    await tap(tester, 'corsair_tournament_confirm_yes');
    expect(repository.calls, contains('LeaveTournament'));

    await pump(tester, dto: signUp());
    await tap(tester, 'corsair_tournament_leave');
    expect(repository.calls, contains('LeaveTournament'));
  });

  testWidgets('a guest cannot start it or take anybody out', (tester) async {
    await pump(tester, dto: signUp(me: 1, isHost: false));
    expect(byName('corsair_tournament_start'), findsNothing);
    expect(byName('corsair_tournament_remove_0'), findsNothing);
  });

  testWidgets('says who plays whom, and gets ready', (tester) async {
    await pump(tester, dto: running());
    final pairing = repository.tournaments.first.myPairing!;
    final opponent = names[pairing.opponentOf(0)!];
    expect(find.text('Round 1: you play $opponent'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^(5:00|4:5\d) to get ready')),
      findsOneWidget,
    );
    await tap(tester, 'corsair_tournament_ready');
    expect(repository.calls, contains('ReadyForGame'));
  });

  testWidgets('leads to the own table, and to watch others', (tester) async {
    late int other;
    await pump(
      tester,
      dto: running(
        then: (now) {
          other = now.rounds.last.pairings
              .firstWhere((pairing) => !pairing.has(0))
              .first;
          return playing(
            playing(now, 0, matchId: 'mine'),
            other,
            matchId: 'theirs',
          );
        },
      ),
    );
    await tap(tester, 'corsair_tournament_open_match');
    await tap(tester, 'corsair_tournament_watch');
    expect(opened, ['mine', 'theirs']);
  });

  testWidgets('the bracket is beside the rounds before it', (tester) async {
    await pump(tester, dto: running(bracketSize: 4, round: 4));
    expect(find.text('Semifinals'), findsOneWidget);
    expect(find.text('Final'), findsOneWidget);
    expect(byName('corsair_tournament_pairing_4_0'), findsOneWidget);

    await tap(tester, 'corsair_tournament_round_0');
    expect(byName('corsair_tournament_pairing_0_3'), findsOneWidget);
    expect(find.text('Final'), findsNothing);
  });

  testWidgets('says who won', (tester) async {
    await pump(tester, dto: running(me: 1, isHost: false, end: true));
    expect(find.text('Anna won the tournament'), findsOneWidget);
    expect(byName('corsair_tournament_leave'), findsNothing);

    await pump(tester, dto: running(end: true));
    expect(find.text('You won the tournament!'), findsOneWidget);
  });

  testWidgets('tells of the next game on other pages', (tester) async {
    await pump(tester, dto: running(), notice: true);
    await tap(tester, 'corsair_tournament_notice_ready');
    await tap(tester, 'corsair_tournament_notice_open');
    expect(repository.calls, contains('ReadyForGame'));
    expect(opened, ['cup']);

    await pump(tester, dto: signUp(), notice: true);
    expect(byName('corsair_tournament_notice'), findsNothing);
  });

  final pages = <String, TournamentDto? Function()>{
    'all': () => null,
    'sign-up': signUp,
    'round': () => running(then: (now) => readied(now, 0)),
    'bracket': () => running(
      bracketSize: 8,
      round: 3,
      then: (now) => playing(now, now.rounds.last.pairings.last.first),
    ),
    'end': () => running(bracketSize: 2, end: true),
  };
  for (final (name, size, scale, brightness, seed) in [
    ('large', const Size(1280, 900), 1.0, ui.Brightness.light, 0xFF1D4ED8),
    ('phone', const Size(320, 640), 1.0, ui.Brightness.dark, 0xFFFACC15),
    ('sideways', const Size(640, 320), 1.0, ui.Brightness.light, 0xFFFACC15),
    ('letters', const Size(390, 844), 2.0, ui.Brightness.dark, 0xFF1D4ED8),
  ]) {
    for (final MapEntry(key: page, value: make) in pages.entries) {
      testWidgets('$page can be read and reached: $name', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(
          tester,
          dto: make(),
          all: [
            if (page == 'all') ...[
              signUp(),
              running(bracketSize: 2, end: true),
            ],
          ],
          size: size,
          textScale: scale,
          brightness: brightness,
          seed: seed,
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(await controlsOutOfReach(() => _settle(tester)), isEmpty);
        handle.dispose();
      });
    }
  }
}
