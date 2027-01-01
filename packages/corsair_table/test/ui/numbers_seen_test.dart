import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:corsair_table/src/ui/moment_events.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// What an effect changes about a card is seen after what comes first.
void main() {
  Map<String, Object?> card(
    String id, [
    List<Map<String, Object?>> effects = const [],
    Map<String, Object?> more = const {},
  ]) => {
    'id': id,
    'name': id,
    'type': 'character',
    'colors': ['red'],
    'cost': 1,
    'power': 5000,
    if (effects.isNotEmpty)
      'abilities': [
        {'id': 'a', 'trigger': 'activateMain', 'effects': effects},
      ],
    ...more,
  };
  const play = {
    'kind': 'playCard',
    'target': {'owner': 'self', 'zone': 'hand'},
    'minTargets': 1,
    'maxTargets': 1,
  };
  const give = {
    'kind': 'modifyPower',
    'target': {'owner': 'self', 'zone': 'leader'},
    'delta': 2000,
    'duration': 'thisTurn',
  };
  final catalog = CardCatalog.fromManifest(
    CardPackManifest.parse(
      jsonEncode({
        'packId': 'test',
        'name': 'Test',
        'version': '1',
        'cards': [
          card('LEAD', const [], {'type': 'leader', 'life': 4, 'cost': null}),
          card('PLAIN'),
          card('AFTER', [play, give]),
          card('BEFORE', [give, play]),
          card('ONLY', [give]),
        ],
      }),
    ),
  );
  final engine = GameEngine(catalog);

  /// The turn of [seat], who has [id] in play and a Character in the hand.
  GameState start(PlayerSeat seat, String id) {
    final deck = DeckList(
      name: 'Deck',
      leaderId: 'LEAD',
      mainDeck: const [DeckEntry(cardId: 'PLAIN', count: 50)],
    );
    final state = engine
        .createMatch(
          matchId: 'm',
          p1Deck: deck,
          p2Deck: deck,
          seed: 1,
          terms: const MatchTerms(freeDecks: true),
        )
        .valueOrNull!;
    final board = state.boardOf(seat);
    return state
        .copyWith(
          phase: .main,
          clearPrompt: true,
          turnNumber: 5,
          activePlayer: seat,
        )
        .withBoard(
          seat,
          board.copyWith(
            activeEnergy: 3,
            characters: [CardInstance(instanceId: 'own', cardId: id)],
            hand: [CardInstance(instanceId: 'new', cardId: 'PLAIN')],
          ),
        );
  }

  GameState use(GameState state, PlayerSeat seat) => engine
      .applyAction(
        state,
        seat,
        const ActivateAbilityAction(sourceInstanceId: 'own', abilityId: 'a'),
      )
      .valueOrNull!;

  late FakeMatchSessionRepository repo;

  Future<void> emit(WidgetTester tester, GameState state) async {
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, .p1),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
  }

  Future<void> open(
    WidgetTester tester,
    GameState first, {
    MomentStyle style = .plain,
    bool isStill = false,
  }) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'm');
    await emit(tester, first);
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: isStill);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook().withMoments(CardMoment.values, style);
    addTearDown(looks.dispose);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF00695C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(onBack: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  int? power(WidgetTester tester, PlayerSeat seat, GameState state) => tester
      .widget<BoardCardTile>(
        find.byKey(
          ValueKey('corsair_card_${state.boardOf(seat).leader.instanceId}'),
        ),
      )
      .effectivePower;

  /// Whether nothing hides the card, such as a show with a picture of it.
  bool isThere(WidgetTester tester, String id) {
    final tile = find.byKey(ValueKey('corsair_card_$id'));
    return tester
        .widgetList<Opacity>(
          find.ancestor(of: tile, matching: find.byType(Opacity)),
        )
        .every((part) => part.opacity == 1);
  }

  /// After how many milliseconds the played card is there, and the new power.
  Future<(int, int)> timesOf(
    WidgetTester tester,
    PlayerSeat seat,
    GameState state,
  ) async {
    int? there;
    int? stronger;
    for (var at = 0; at < 6000; at += 20) {
      if (isThere(tester, state.boardOf(seat).leader.instanceId)) {
        if (power(tester, seat, state) == 7000) stronger ??= at;
        // No number goes back.
        expect(power(tester, seat, state), stronger == null ? 5000 : 7000);
      }
      if (isThere(tester, 'new')) there ??= at;
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    return (there!, stronger!);
  }

  for (final seat in PlayerSeat.values) {
    for (final style in MomentStyle.values) {
      testWidgets('${seat.name} gets the power after the played card '
          '(${style.name})', (tester) async {
        final before = start(seat, 'AFTER');
        final after = use(before, seat);
        expect(after.pendingPrompt, isNull);
        await open(tester, before, style: style);
        await emit(tester, after);
        final (there, stronger) = await timesOf(tester, seat, after);
        expect(there, greaterThan(0));
        expect(stronger, greaterThanOrEqualTo(there));
      });
    }
  }

  test('the show of the power follows that of the played card', () {
    List<CardMoment> momentsOf(String id) {
      final state = start(.p2, id);
      final before = projectGameState(state, .p1);
      final after = projectGameState(use(state, .p2), .p1);
      final moments = momentsBetween(
        before,
        after,
        effects: tableEffectsBetween(before, after),
        catalog: catalog,
        styleOf: (_) => .comic,
      );
      // The name is there once, and only one of them gives the power.
      expect(moments.where((moment) => moment.word.isNotEmpty), hasLength(1));
      expect(moments.first.word, isNotEmpty);
      expect(moments.where((moment) => moment.hits.isNotEmpty), hasLength(1));
      return [for (final TableMoment(:moment) in moments) moment];
    }

    expect(momentsOf('AFTER'), [
      CardMoment.effect,
      CardMoment.play,
      CardMoment.effect,
    ]);
    expect(momentsOf('BEFORE'), [CardMoment.effect, CardMoment.play]);
  });

  testWidgets('or before it, if the card says so', (tester) async {
    final before = start(.p2, 'BEFORE');
    final after = use(before, .p2);
    await open(tester, before);
    await emit(tester, after);
    final (there, stronger) = await timesOf(tester, .p2, after);
    expect(stronger, lessThan(there));
  });

  testWidgets('power alone, and all without animations, is there at once', (
    tester,
  ) async {
    for (final (id, isStill) in [('ONLY', false), ('AFTER', true)]) {
      final before = start(.p1, id);
      final after = use(before, .p1);
      await open(tester, before, isStill: isStill);
      await emit(tester, after);
      expect(power(tester, .p1, after), 7000);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the next step of the match leaves no old number', (
    tester,
  ) async {
    final before = start(.p2, 'AFTER');
    final after = use(before, .p2);
    await open(tester, before);
    await emit(tester, after);
    expect(power(tester, .p2, after), 5000);
    final next = engine
        .applyAction(after, .p2, const EndMainPhaseAction())
        .valueOrNull!;
    await emit(tester, next);
    await tester.pumpAndSettle();
    expect(power(tester, .p2, next), 5000);
  });
}
