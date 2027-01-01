import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/table_effects.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'moment_matches.dart';

/// What is seen when a card does something, in the style of the player.
void main() {
  late FakeMatchSessionRepository repo;

  Future<void> emit(WidgetTester tester, GameState state) async {
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, .p1),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  Future<void> show(
    WidgetTester tester,
    GameState first, {
    MomentStyle style = .slam,
    PlayerLook look = const PlayerLook(),
    Size size = const Size(1920, 1080),
    bool isStill = false,
    Brightness brightness = .light,
    int brand = 0xFF00695C,
  }) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: momentCatalog, onlineRepository: repo);
    addTearDown(cubit.close);
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = look.withMoments(CardMoment.values, style);
    addTearDown(looks.dispose);
    await cubit.joinOnlineMatch(matchId: 'm');
    await emit(tester, first);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: isStill);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: brand),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(onBack: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<MomentPainter> painters(WidgetTester tester) => [
    for (final paint in tester.widgetList<CustomPaint>(
      find.byType(CustomPaint),
    ))
      if (paint.painter case final MomentPainter painter) painter,
  ];

  /// The first step of the matches that shows [moment], as p1 sees it.
  (GameState, GameState) stepWith(
    CardMoment moment, {
    PlayerSeat? by,
    bool isByLeader = false,
  }) {
    for (final states in momentMatches) {
      for (var i = 1; i < states.length; i++) {
        final found = momentsIn(
          projectGameState(states[i - 1], .p1),
          projectGameState(states[i], .p1),
        );
        if (found.any(
          (shown) =>
              shown.moment == moment &&
              (by == null || shown.seat == by) &&
              (!isByLeader ||
                  momentCatalog[shown.by?.cardId ?? '']?.type == .leader),
        )) {
          return (states[i - 1], states[i]);
        }
      }
    }
    fail('No match has $moment.');
  }

  for (final style in MomentStyle.values.skip(1)) {
    for (final (size, brightness, brand) in const [
      (Size(1920, 1080), Brightness.dark, 0xFF6B2D5C),
      (Size(1280, 720), Brightness.light, 0xFF00695C),
      (Size(390, 844), Brightness.dark, 0xFF00695C),
      (Size(667, 375), Brightness.light, 0xFF6B2D5C),
    ]) {
      testWidgets('${style.name} shows every moment at $size', (tester) async {
        for (final moment in CardMoment.values) {
          for (final by in PlayerSeat.values) {
            final (before, after) = stepWith(moment, by: by);
            await show(
              tester,
              before,
              style: style,
              size: size,
              brightness: brightness,
              brand: brand,
            );
            await emit(tester, after);
            final shows = tester.widgetList<MomentShow>(
              find.byType(MomentShow),
            );
            expect(shows, isNotEmpty, reason: '$moment by $by');
            var isSeen = false;
            for (var i = 0; i < 25; i++) {
              await tester.pump(const Duration(milliseconds: 160));
              expect(tester.takeException(), isNull);
              isSeen |= painters(tester).any(
                (painter) =>
                    painter.scene.moment == moment &&
                    painter.scene.style == style,
              );
            }
            expect(isSeen, isTrue, reason: '$moment by $by');
            await tester.pumpAndSettle();
            expect(find.byType(MomentShow), findsNothing);
            await tester.pumpWidget(const SizedBox());
          }
        }
      });
    }
  }

  for (final style in MomentStyle.values.skip(1)) {
    for (final by in PlayerSeat.values) {
      testWidgets('Energy of ${by.name} never brings an old power back, '
          '${style.name}', (tester) async {
        final (before, after) = stepWith(.energy, by: by);
        final now = projectGameState(after, .p1);
        final was = projectGameState(before, .p1);
        final card = now
            .cardsInPlay(by)
            .firstWhere(
              (card) =>
                  card.attachedEnergy >
                  (was.findInPlay(card.instanceId)?.$2.attachedEnergy ?? 99),
            );
        await show(tester, before, style: style);
        await emit(tester, after);
        expect(find.byType(MomentShow), findsOneWidget);
        for (var i = 0; i < 100; i++) {
          expect(
            {
              for (final tile in tester.widgetList<BoardCardTile>(
                find.byType(BoardCardTile),
              ))
                if (tile.instance?.instanceId == card.instanceId)
                  tile.effectivePower,
            },
            {now.effectivePower(by, card, momentCatalog)},
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets(
    'more Energy during the show of the first never takes power away',
    (tester) async {
      final (before, after) = stepWith(.energy, by: .p2);
      final was = projectGameState(before, .p1);
      final card = projectGameState(after, .p1)
          .cardsInPlay(.p2)
          .firstWhere(
            (card) =>
                card.attachedEnergy >
                (was.findInPlay(card.instanceId)?.$2.attachedEnergy ?? 99),
          );
      CardInstance more(CardInstance other) =>
          other.instanceId == card.instanceId
          ? other.copyWith(attachedEnergy: card.attachedEnergy + 1)
          : other;
      final last = after
          .withBoard(
            .p2,
            after.p2.copyWith(
              leader: more(after.p2.leader),
              characters: [
                for (final other in after.p2.characters) more(other),
              ],
            ),
          )
          .copyWith(sequence: after.sequence + 1);
      // The power that belongs to each amount.
      final powers = {
        for (final state in [after, last])
          if (projectGameState(state, .p1) case final seen)
            if (seen.findInPlay(card.instanceId)?.$2 case final now?)
              now.attachedEnergy: seen.effectivePower(.p2, now, momentCatalog),
      };
      expect(powers.values.toSet(), hasLength(2));
      for (final style in MomentStyle.values.skip(1)) {
        await show(tester, before, style: style);
        var least = 0;
        Future<void> watch(int frames, int energy) async {
          for (var i = 0; i < frames; i++) {
            for (final tile in tester.widgetList<BoardCardTile>(
              find.byType(BoardCardTile),
            )) {
              if (tile.instance?.instanceId != card.instanceId) continue;
              // The first show ends when the second one is there.
              expect(
                tile.instance!.attachedEnergy,
                greaterThanOrEqualTo(least),
              );
              expect(
                tile.effectivePower,
                powers[tile.instance!.attachedEnergy],
              );
            }
            await tester.pump(const Duration(milliseconds: 16));
          }
          least = energy;
        }

        least = card.attachedEnergy;
        await emit(tester, after);
        await watch(8, card.attachedEnergy + 1);
        await emit(tester, last);
        expect(find.byType(MomentShow), findsOneWidget);
        await watch(100, card.attachedEnergy + 1);
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('a played card comes from the hand', (tester) async {
    final (before, after) = stepWith(.play, by: .p1);
    await show(tester, before);
    await emit(tester, after);
    final scene = tester.widget<MomentShow>(find.byType(MomentShow)).scene([
      (_, _) {},
    ]);
    expect(scene.from!.at.dy, greaterThan(scene.card!.at.dy + 60));
    await tester.pumpAndSettle();
  });

  testWidgets('the effect of a card that is gone shows the card', (
    tester,
  ) async {
    for (final by in PlayerSeat.values) {
      for (final style in MomentStyle.values.skip(1)) {
        final (before, knockedOut) = stepWith(.knockOut, by: by);
        // In a battle, it is in the trash before its effect is named.
        expect(before.battle, isNotNull);
        final after = withEffectOfKnockedOut(before, knockedOut);
        await show(tester, before, style: style);
        await emit(tester, after);
        MomentScene? effect;
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
          effect ??= painters(tester)
              .map((painter) => painter.scene)
              .where((scene) => scene.moment == .effect)
              .firstOrNull;
        }
        final MomentScene(:card, :gone, :from, :word) = effect!;
        expect(word, isNotEmpty);
        expect(card, isNull);
        expect(gone, isNotNull);
        expect(from, isNotNull);
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('a Leader attacks with the power of its arrow', (tester) async {
    final (before, after) = stepWith(.life, by: .p1, isByLeader: true);
    await show(
      tester,
      before,
      style: .power,
      look: const PlayerLook(arrow: .powerIce),
    );
    await emit(tester, after);
    await tester.pump(const Duration(milliseconds: 40));
    final scene = painters(tester)
        .firstWhere((painter) => painter.scene.moment == .life)
        .scene;
    expect(scene.power, Power.ice);
    expect(scene.from, isNotNull);
    await tester.pumpAndSettle();
  });

  test('every card has a power, and always the same', () {
    final seen = <Power>{};
    for (final card in momentCatalog.manifest.cards) {
      final power = powerOfCard(card);
      seen.add(power);
      expect(powerOfCard(card, arrow: .map), power);
      expect(
        powerOfCard(card, arrow: .powerRoom),
        card.type == .leader ? Power.room : power,
      );
    }
    expect(seen.length, greaterThan(8));
    final card = momentCatalog.manifest.cards.first;
    expect(powerOfCard(card, powers: {card.name: 'music'}), Power.music);
    // One that only a newer app knows.
    expect(powerOfCard(card, powers: {card.name: 'other'}), powerOfCard(card));
  });

  testWidgets('a whole match can be watched without a pause', (tester) async {
    for (final style in MomentStyle.values.skip(1)) {
      final states = momentMatches[style.index];
      var shown = 0;
      await show(tester, states.first, style: style);
      for (final state in states.skip(1)) {
        await emit(tester, state);
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);
        shown += find.byType(MomentShow).evaluate().length;
      }
      await tester.pumpAndSettle();
      expect(shown, greaterThan(20));
      expect(find.byType(MomentShow), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('nothing moves for who does not want that', (tester) async {
    final (before, after) = stepWith(.play);
    await show(tester, before, isStill: true);
    await emit(tester, after);
    expect(find.byType(MomentShow), findsNothing);
    // The same is seen by everyone else.
    await tester.pumpWidget(const SizedBox());
    await show(tester, before);
    await emit(tester, after);
    expect(find.byType(MomentShow), findsWidgets);
    await tester.pumpAndSettle();
  });

  /// The cards in play that the table hides now.
  Set<String> hidden(WidgetTester tester) => {
    for (final arrival in tester.widgetList<WithArrival>(
      find.byType(WithArrival),
    ))
      if (tester
              .widget<Opacity>(
                find
                    .descendant(
                      of: find.byWidget(arrival),
                      matching: find.byType(Opacity),
                    )
                    .first,
              )
              .opacity ==
          0)
        '${arrival.place}',
  };

  testWidgets('a card is hidden only while a show has it', (tester) async {
    final (before, after) = stepWith(.energy, by: .p1);
    await show(tester, before);
    expect(hidden(tester), isEmpty);
    await emit(tester, after);
    await tester.pump(const Duration(milliseconds: 100));
    expect(hidden(tester), hasLength(1));
    await tester.pumpAndSettle();
    expect(hidden(tester), isEmpty);

    // Another match, in the middle of it.
    await emit(tester, before.copyWith(sequence: after.sequence + 1));
    await tester.pumpAndSettle();
    await emit(tester, after.copyWith(sequence: after.sequence + 2));
    await tester.pump(const Duration(milliseconds: 100));
    await emit(
      tester,
      momentMatches
          .firstWhere((states) => states.first.matchId != after.matchId)[20]
          .copyWith(sequence: after.sequence + 3),
    );
    expect(find.byType(MomentShow), findsNothing);
    await tester.pump();
    expect(hidden(tester), isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('a played card arrives before it uses its effect', (
    tester,
  ) async {
    (GameState, GameState)? found;
    for (final states in momentMatches) {
      for (var i = 1; i < states.length && found == null; i++) {
        final moments = momentsIn(
          projectGameState(states[i - 1], .p1),
          projectGameState(states[i], .p1),
        );
        final played = moments.where((shown) => shown.moment == .play);
        final used = moments.where((shown) => shown.moment == .effect);
        if (played.isNotEmpty &&
            used.any(
              (shown) =>
                  shown.card?.instanceId == played.first.card?.instanceId,
            )) {
          found = (states[i - 1], states[i]);
        }
      }
    }
    final (before, after) = found!;
    await show(tester, before);
    await emit(tester, after);
    final shows = tester
        .widgetList<MomentShow>(find.byType(MomentShow))
        .toList();
    expect(shows, hasLength(greaterThanOrEqualTo(2)));
    await tester.pump(const Duration(milliseconds: 40));
    expect(painters(tester).map((painter) => painter.scene.moment), [
      CardMoment.play,
    ]);
    final wait = shows.firstWhere((show) => show.waits).delay;
    await tester.pump(wait + const Duration(milliseconds: 60));
    await tester.pump();
    expect(
      painters(tester).map((painter) => painter.scene.moment),
      isNot(contains(CardMoment.play)),
    );
    expect(
      painters(tester).map((painter) => painter.scene.moment),
      contains(CardMoment.effect),
    );
    await tester.pumpAndSettle();
    expect(hidden(tester), isEmpty);
  });

  for (final brightness in Brightness.values) {
    testWidgets('the player chooses and sees it, ${brightness.name}', (
      tester,
    ) async {
      final looks = PlayerLooks(MemoryAppStorage())
        ..look = const PlayerLook().withMoments(CardMoment.values, .slam);
      addTearDown(looks.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          brightness: brightness,
          home: RealmPage(
            child: SingleChildScrollView(
              child: MomentOptions(looks: looks, catalog: momentCatalog),
            ),
          ),
        ),
      );
      Future<void> choose(String id) async {
        await tester.tap(find.byKey(ValueKey('corsair_moment_$id')));
        await tester.pump();
        await tester.pump();
      }

      // What was chosen another time can be seen at once.
      await choose('again');
      expect(painters(tester).single.scene.style, MomentStyle.slam);
      await tester.pumpAndSettle();

      for (final moment in CardMoment.values) {
        await choose(moment.name);
        for (final style in MomentStyle.values.reversed) {
          await choose('style_${style.name}');
          expect(looks.look.momentStyle(moment), style);
          expect(painters(tester), hasLength(style == .plain ? 0 : 1));
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 100));
            expect(tester.takeException(), isNull);
          }
          await tester.pumpAndSettle();
          expect(painters(tester), isEmpty);
        }
      }
      await choose('all');
      await choose('style_comic');
      for (final moment in CardMoment.values) {
        expect(looks.look.momentStyle(moment), MomentStyle.comic);
      }
      await tester.pumpAndSettle();
      await choose('again');
      expect(painters(tester), hasLength(1));
      await tester.pumpAndSettle();
      await choose('style_plain');
      expect(looks.look.moments, isEmpty);
    });
  }
}
