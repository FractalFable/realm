import 'package:corsair_lobby/src/ui/lobby_live_sections.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

void main() {
  final fixedNow = DateTime.utc(2026, 6, 1, 12);

  final sampleEntries = <LeaderboardEntryDto>[
    const LeaderboardEntryDto(
      rank: 1,
      accountId: 'acct-1',
      handle: 'CaptainNorth',
      avatarSeed: 1,
      mmr: 1580,
      wins: 12,
      losses: 4,
    ),
    const LeaderboardEntryDto(
      rank: 2,
      accountId: 'acct-2',
      handle: 'Quartermaster',
      avatarSeed: 2,
      mmr: 1490,
      wins: 9,
      losses: 6,
    ),
    const LeaderboardEntryDto(
      rank: 3,
      accountId: 'acct-3',
      handle: 'Helmsman',
      avatarSeed: 3,
      mmr: 1420,
      wins: 5,
      losses: 5,
    ),
    const LeaderboardEntryDto(
      rank: 4,
      accountId: 'acct-4',
      handle: 'NewSailor',
      avatarSeed: 4,
      mmr: 1200,
      wins: 0,
      losses: 0,
    ),
  ];

  final sampleMatches = <LiveMatchSummaryDto>[
    LiveMatchSummaryDto(
      matchId: 'match-1',
      mode: 'ranked',
      p1Handle: 'CaptainNorth',
      p2Handle: 'Quartermaster',
      actionCount: 1,
      startedAt: fixedNow,
    ),
    LiveMatchSummaryDto(
      matchId: 'match-2',
      mode: 'custom',
      p1Handle: 'Helmsman',
      p2Handle: 'Lookout',
      actionCount: 38,
      startedAt: fixedNow,
    ),
  ];

  Future<void> pumpSections(
    WidgetTester tester, {
    required Widget child,
    Brightness brightness = .light,
    int seedColorArgb = 0xFF0E6BA8,
    Size viewport = const Size(390, 844),
    bool settle = true,
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Arena',
          primaryColorArgb: seedColorArgb,
        ),
        brightness: brightness,
        home: RealmPage(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('lobby live section helpers', () {
    test('formatMatchMode handles known, blank, and custom modes', () {
      expect(formatMatchMode('ranked'), 'Ranked');
      expect(formatMatchMode('CASUAL'), 'Casual');
      expect(formatMatchMode('custom'), 'Custom');
      expect(formatMatchMode('private'), 'Custom');
      expect(formatMatchMode('room'), 'Custom');
      expect(formatMatchMode('   '), 'Match');
      expect(formatMatchMode('blitz'), 'Blitz');
    });

    test('leaderboardModeDescription returns distinct non-empty copy', () {
      final descriptions = [
        for (final mode in QueueMode.values) leaderboardModeDescription(mode),
      ];
      for (final description in descriptions) {
        expect(description.trim(), isNotEmpty);
      }
      expect(descriptions.toSet(), hasLength(QueueMode.values.length));
    });

    test(
      'formatWinRate handles zero total, rounding, and negative clamping',
      () {
        expect(formatWinRate(0, 0), '—');
        expect(formatWinRate(-2, -5), '—');
        expect(formatWinRate(12, 4), '75% WR');
        expect(formatWinRate(2, 1), '67% WR');
        expect(formatWinRate(-3, 4), '0% WR');
        expect(formatWinRate(3, -1), '100% WR');
      },
    );

    test('liveMatchStageLabel and liveMatchStageTone track action counts', () {
      expect(liveMatchStageLabel(0), 'Opening');
      expect(liveMatchStageTone(0), RealmTone.calm);
      expect(liveMatchStageLabel(-1), 'Opening');
      expect(liveMatchStageTone(-1), RealmTone.calm);

      expect(liveMatchStageLabel(1), 'Early game');
      expect(liveMatchStageTone(1), RealmTone.good);
      expect(liveMatchStageLabel(14), 'Early game');
      expect(liveMatchStageTone(14), RealmTone.good);

      expect(liveMatchStageLabel(15), 'Mid game');
      expect(liveMatchStageTone(15), RealmTone.brand);
      expect(liveMatchStageLabel(34), 'Mid game');
      expect(liveMatchStageTone(34), RealmTone.brand);

      expect(liveMatchStageLabel(35), 'Late game');
      expect(liveMatchStageTone(35), RealmTone.attention);
      expect(liveMatchStageLabel(60), 'Late game');
      expect(liveMatchStageTone(60), RealmTone.attention);
    });
  });

  group('ActiveMatchRejoinBanner', () {
    testWidgets('renders Live tag, seat summary, hint, and triggers rejoin', (
      tester,
    ) async {
      final rejoined = <String>[];
      await pumpSections(
        tester,
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            ActiveMatchRejoinBanner(
              activeMatch: ActiveMatchSummaryDto(
                matchId: 'match-p1',
                seat: .p1,
                mode: 'ranked',
                opponentHandle: 'Navigator',
                startedAt: fixedNow,
              ),
              onRejoin: rejoined.add,
            ),
            ActiveMatchRejoinBanner(
              activeMatch: ActiveMatchSummaryDto(
                matchId: 'match-p2',
                seat: .p2,
                mode: 'casual',
                opponentHandle: 'Quartermaster',
                startedAt: fixedNow,
              ),
              onRejoin: rejoined.add,
            ),
          ],
        ),
      );

      expect(
        find.byKey(const ValueKey('corsair_lobby_rejoin_status_tag')),
        findsNWidgets(2),
      );
      expect(find.text('Live'), findsNWidgets(2));
      expect(find.text('vs Navigator · Ranked · Seat 1'), findsOneWidget);
      expect(find.text('vs Quartermaster · Casual · Seat 2'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_lobby_rejoin_hint')),
        findsNWidgets(2),
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_rejoin_match_button')).first,
      );
      await tester.pumpAndSettle();
      expect(rejoined, ['match-p1']);
    });
  });

  group('LiveMatchesSection', () {
    testWidgets('renders empty state without count tag', (tester) async {
      // The letters of tests are twice as wide, so they need more lines.
      await tester.runAsync(() async {
        await loadRealmFonts();
        final hand = FontLoader(RealmTexts.hand)
          ..addFont(
            rootBundle.load('packages/realm_ui/fonts/RealmHand-Regular.ttf'),
          );
        await hand.load();
      });
      await pumpSections(
        tester,
        child: LiveMatchesSection(matches: const [], onSpectate: (_) {}),
      );

      expect(
        find.byKey(const ValueKey('corsair_lobby_live_matches_empty')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('corsair_lobby_live_matches_count')),
        findsNothing,
      );
      expect(
        find.text('No live matches open for spectating right now.'),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(LiveMatchesSection)).height,
        lessThan(130),
      );
    });

    testWidgets(
      'renders populated rows with count tag, stage tags, and spectate action',
      (tester) async {
        final spectated = <String>[];
        await pumpSections(
          tester,
          child: LiveMatchesSection(
            matches: sampleMatches,
            onSpectate: spectated.add,
          ),
        );

        expect(
          find.byKey(const ValueKey('corsair_lobby_live_matches_count')),
          findsOneWidget,
        );
        expect(find.text('2 live'), findsOneWidget);
        expect(find.text('Ranked · 1 action'), findsOneWidget);
        expect(find.text('Custom · 38 actions'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('corsair_lobby_live_match_stage_match-1')),
          findsOneWidget,
        );
        expect(find.text('Early game'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('corsair_lobby_live_match_stage_match-2')),
          findsOneWidget,
        );
        expect(find.text('Late game'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_spectate_live_match-2')),
        );
        await tester.pumpAndSettle();
        expect(spectated, ['match-2']);
      },
    );
  });

  group('LeaderboardSection', () {
    testWidgets(
      'renders podium ranks, exact MMR, win rates, mode hint, and toggles mode',
      (tester) async {
        final selectedModes = <QueueMode>[];
        await pumpSections(
          tester,
          child: LeaderboardSection(
            entries: sampleEntries,
            mode: .ranked,
            loading: false,
            onSelectMode: selectedModes.add,
          ),
        );

        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_count')),
          findsOneWidget,
        );
        expect(find.text('4 players'), findsOneWidget);
        expect(find.text(leaderboardModeDescription(.ranked)), findsOneWidget);
        for (final entry in sampleEntries) {
          expect(
            find.byKey(
              ValueKey('corsair_lobby_leaderboard_rank_${entry.accountId}'),
            ),
            findsOneWidget,
          );
          expect(find.text('#${entry.rank}'), findsOneWidget);
          expect(find.text('${entry.mmr} MMR'), findsOneWidget);
          expect(find.text('${entry.wins}W–${entry.losses}L'), findsOneWidget);
        }
        expect(
          tester.getTopRight(find.text('75% WR')).dx,
          tester.getTopRight(find.text('50% WR')).dx,
        );
        expect(find.text('75% WR'), findsOneWidget);
        expect(find.text('60% WR'), findsOneWidget);
        expect(find.text('50% WR'), findsOneWidget);
        expect(find.text('—'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_ranked')),
        );
        await tester.pumpAndSettle();
        expect(selectedModes, isEmpty);

        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_casual')),
        );
        await tester.pumpAndSettle();
        expect(selectedModes, [QueueMode.casual]);
      },
    );

    testWidgets(
      'uses single loading indicator for refresh, initial load, and empty',
      (tester) async {
        await pumpSections(
          tester,
          settle: false,
          child: LeaderboardSection(
            entries: sampleEntries,
            mode: .ranked,
            loading: true,
            onSelectMode: (_) {},
          ),
        );
        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_spinner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_loading')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_count')),
          findsNothing,
        );

        await pumpSections(
          tester,
          settle: false,
          child: LeaderboardSection(
            entries: const [],
            mode: .casual,
            loading: true,
            onSelectMode: (_) {},
          ),
        );
        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_loading')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_spinner')),
          findsNothing,
        );

        await pumpSections(
          tester,
          child: LeaderboardSection(
            entries: const [],
            mode: .casual,
            loading: false,
            onSelectMode: (_) {},
          ),
        );
        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_empty')),
          findsOneWidget,
        );
        expect(find.text(leaderboardModeDescription(.casual)), findsOneWidget);
      },
    );
  });

  const layoutCases = <(String, Brightness, int, Size)>[
    ('light_ocean_compact', .light, 0xFF0E6BA8, Size(390, 844)),
    ('dark_ocean_expanded', .dark, 0xFF0E6BA8, Size(1280, 900)),
    ('light_crimson_expanded', .light, 0xFF8B2635, Size(1280, 900)),
    ('dark_crimson_compact', .dark, 0xFF8B2635, Size(390, 844)),
  ];

  for (final (label, brightness, seed, size) in layoutCases) {
    testWidgets('renders all sections cleanly in $label without overflow', (
      tester,
    ) async {
      await pumpSections(
        tester,
        brightness: brightness,
        seedColorArgb: seed,
        viewport: size,
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            ActiveMatchRejoinBanner(
              activeMatch: ActiveMatchSummaryDto(
                matchId: 'match-long',
                seat: .p1,
                mode: 'ranked',
                opponentHandle: 'CaptainOfTheVeryLongHorizonExpedition',
                startedAt: fixedNow,
              ),
              onRejoin: (_) {},
            ),
            LiveMatchesSection(
              matches: [
                LiveMatchSummaryDto(
                  matchId: 'match-live-long',
                  mode: 'casual',
                  p1Handle: 'ExtraordinaryNavigatorOne',
                  p2Handle: 'ExtraordinaryQuartermasterTwo',
                  actionCount: 22,
                  startedAt: fixedNow,
                ),
              ],
              onSpectate: (_) {},
            ),
            LeaderboardSection(
              entries: [
                ...sampleEntries,
                const LeaderboardEntryDto(
                  rank: 1000,
                  accountId: 'acct-1000',
                  handle: 'LongHorizonVoyagerOfTheOuterArchipelago',
                  avatarSeed: 99,
                  mmr: 915,
                  wins: 14,
                  losses: 28,
                ),
              ],
              mode: .ranked,
              loading: false,
              onSelectMode: (_) {},
            ),
          ],
        ),
      );

      expect(find.text('#1000'), findsOneWidget);
      expect(find.text('Mid game'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'satisfies Flutter accessibility guidelines in ${brightness.name} mode',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await pumpSections(
            tester,
            brightness: brightness,
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                ActiveMatchRejoinBanner(
                  activeMatch: ActiveMatchSummaryDto(
                    matchId: 'match-a11y',
                    seat: .p2,
                    mode: 'ranked',
                    opponentHandle: 'Helmsman',
                    startedAt: fixedNow,
                  ),
                  onRejoin: (_) {},
                ),
                LiveMatchesSection(matches: sampleMatches, onSpectate: (_) {}),
                LiveMatchesSection(matches: const [], onSpectate: (_) {}),
                LeaderboardSection(
                  entries: sampleEntries,
                  mode: .ranked,
                  loading: false,
                  onSelectMode: (_) {},
                ),
                LeaderboardSection(
                  entries: const [],
                  mode: .casual,
                  loading: false,
                  onSelectMode: (_) {},
                ),
              ],
            ),
          );

          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      },
    );
  }
}
