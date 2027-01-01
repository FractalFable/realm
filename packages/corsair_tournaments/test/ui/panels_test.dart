import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:corsair_tournaments/src/ui/my_game_panel.dart';
import 'package:corsair_tournaments/src/ui/rounds_panel.dart';
import 'package:corsair_tournaments/src/ui/standings_panel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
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

  setUp(() => opened = []);

  /// Shows the notice, and with [panels] all about the tournament below it.
  Future<void> pump(
    WidgetTester tester,
    TournamentDto dto, {
    bool panels = true,
    Size size = const Size(1280, 900),
    ui.Brightness brightness = .light,
    int seed = 0xFF1D4ED8,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repository = FakeTournamentRepository(isSignedIn: true, tournaments: [dto]);
    final cubit = TournamentsCubit(repository, clock: () => serverTime);
    addTearDown(cubit.close);
    await cubit.load();
    final seen = SeenTournament(tournament: dto, at: serverTime);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: RealmApp(
          key: UniqueKey(),
          title: 'Test',
          branding: AppBranding(name: 'Test', primaryColorArgb: seed),
          brightness: brightness,
          home: RealmPage(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  TournamentNotice(onOpen: opened.add, isAtTop: true),
                  if (panels) ...[
                    if (dto.isPlaying)
                      MyGamePanel(
                        seen: seen,
                        isBusy: false,
                        onOpenMatch: opened.add,
                      ),
                    RoundsPanel(dto: dto, onWatch: opened.add),
                    StandingsPanel(
                      dto: dto,
                      isWide: size.width > 900,
                      onRemove: (player) => opened.add('$player'),
                    ),
                  ],
                ],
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

  testWidgets('tells of the next game on other pages', (tester) async {
    await pump(tester, running(), panels: false);
    await tap(tester, 'corsair_tournament_notice_ready');
    await tap(tester, 'corsair_tournament_notice_open');
    expect(repository.calls, contains('ReadyForGame'));
    expect(opened, ['cup']);

    expect(find.text('Nobody answers.'), findsOneWidget);
    expect(find.textContaining('to get ready'), findsOneWidget);

    // One that goes on has its own notice.
    await pump(tester, running(then: (now) => playing(now, 0)), panels: false);
    expect(byName('corsair_tournament_notice'), findsNothing);
  });

  testWidgets('each round of the bracket is halfway between the two before', (
    tester,
  ) async {
    await pump(tester, running(bracketSize: 8, round: 4));
    double middle(String name) => tester.getCenter(byName(name)).dy;
    expect(
      middle('corsair_tournament_pairing_4_0'),
      closeTo(
        (middle('corsair_tournament_pairing_3_0') +
                middle('corsair_tournament_pairing_3_1')) /
            2,
        1,
      ),
    );
    expect(find.text('Not known yet'), findsOneWidget);
  });

  testWidgets('says when the tournament ends', (tester) async {
    // With three players, somebody has a bye in each round.
    for (var me = 0; me < 3; me++) {
      final last = running(
        count: 3,
        me: me,
        round: 2,
        then: (now) => TournamentRules.passTime(now, serverTime),
      );
      await pump(tester, last);
      final hasBye = last.tournament!.pairingOf(me)!.second == null;
      expect(
        find.textContaining('the tournament ends when'),
        hasBye ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('the host takes out others, but not themselves', (tester) async {
    await pump(tester, running());
    expect(byName('corsair_tournament_remove_0'), findsNothing);
    await tap(tester, 'corsair_tournament_remove_3');
    expect(opened, ['3']);
  });

  for (final (size, brightness, seed) in [
    (const Size(1280, 900), ui.Brightness.light, 0xFF1D4ED8),
    (const Size(320, 640), ui.Brightness.dark, 0xFFFACC15),
  ]) {
    testWidgets('can be read and reached at $size', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        running(bracketSize: 4, round: 3),
        size: size,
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
