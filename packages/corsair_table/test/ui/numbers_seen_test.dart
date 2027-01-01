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
  const energy = {
    'kind': 'attachRestedEnergy',
    'target': {'owner': 'self', 'zone': 'leader'},
    'count': 1,
  };
  const dearer = {
    'kind': 'modifyCost',
    'target': {'owner': 'self', 'zone': 'character', 'onlySelf': true},
    'delta': 3,
    'duration': 'thisTurn',
  };
  const knockOut = {
    'kind': 'koAll',
    'target': {'owner': 'opponent', 'zone': 'character'},
  };
  Map<String, Object?> onPlay(List<Map<String, Object?>> effects) => {
    'abilities': [
      {'id': 'p', 'trigger': 'onPlay', 'effects': effects},
    ],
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
          card('KOPLAY', [knockOut, play]),
          card('KOPLAYGIVE', [knockOut, play, give]),
          card('ENERGY', [play, energy]),
          card('COST', [play, dearer]),
          card(
            'DRAWS',
            const [],
            onPlay([
              {'kind': 'draw', 'count': 1},
            ]),
          ),
          card('STRONG', const [], onPlay([give])),
        ],
      }),
    ),
  );
  final engine = GameEngine(catalog);

  /// The turn of [seat], who has [id] in play and a Character in the hand.
  GameState start(PlayerSeat seat, String id, {String inHand = 'PLAIN'}) {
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
            restedEnergy: 2,
            hand: [CardInstance(instanceId: 'new', cardId: inHand)],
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
    PlayerLook? look,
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
      ..look = look ?? const PlayerLook().withMoments(CardMoment.values, style);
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
    GameState state, {
    int more = 2000,
  }) async {
    int? there;
    int? stronger;
    for (var at = 0; at < 6000; at += 20) {
      if (isThere(tester, state.boardOf(seat).leader.instanceId)) {
        if (power(tester, seat, state) == 5000 + more) stronger ??= at;
        // No number goes back.
        expect(
          power(tester, seat, state),
          stronger == null ? 5000 : 5000 + more,
        );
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

  test('a knockout before the played card is shown before it', () {
    List<(CardMoment, List<String>)> momentsOf(
      String id, [
      Set<CardMoment> plain = const {},
    ]) {
      final first = start(.p2, id);
      final state = first.withBoard(
        .p1,
        first.p1.copyWith(
          characters: [CardInstance(instanceId: 'foe', cardId: 'PLAIN')],
        ),
      );
      final next = use(state, .p2);
      expect(next.p1.characters, isEmpty);
      final before = projectGameState(state, .p1);
      final after = projectGameState(next, .p1);
      return [
        for (final TableMoment(:moment, :hits) in momentsBetween(
          before,
          after,
          effects: tableEffectsBetween(before, after),
          catalog: catalog,
          styleOf: (moment) => plain.contains(moment) ? .plain : .slam,
        ))
          (moment, [for (final hit in hits) hit.card.instanceId]),
      ];
    }

    expect(
      momentsOf('KOPLAY').toString(),
      '[(CardMoment.effect, [foe]), '
      '(CardMoment.play, [])]',
    );
    expect(
      momentsOf('KOPLAYGIVE').toString(),
      '[(CardMoment.effect, [foe]), '
      '(CardMoment.play, []), (CardMoment.effect, [p2_leader])]',
    );
    // The number is left to the table, but not the knockout.
    expect(
      momentsOf('KOPLAYGIVE', {.play}).toString(),
      '[(CardMoment.effect, [foe])]',
    );
  });

  for (final style in [MomentStyle.plain, MomentStyle.slam]) {
    for (final inHand in ['DRAWS', 'STRONG']) {
      testWidgets('also if the played card does something, too '
          '($inHand, ${style.name})', (tester) async {
        final before = start(.p2, 'AFTER', inHand: inHand);
        final after = use(before, .p2);
        expect(after.pendingPrompt, isNull);
        final gain = inHand == 'STRONG' ? 4000 : 2000;
        await open(tester, before, style: style);
        await emit(tester, after);
        final (there, stronger) = await timesOf(tester, .p2, after, more: gain);
        expect(stronger, greaterThanOrEqualTo(there));
      });
    }

    testWidgets('a card from the hand is there before its own effect '
        '(${style.name})', (tester) async {
      final before = start(.p2, 'PLAIN', inHand: 'STRONG');
      final after = engine
          .applyAction(before, .p2, const PlayCardAction(handInstanceId: 'new'))
          .valueOrNull!;
      await open(tester, before, style: style);
      await emit(tester, after);
      final (there, stronger) = await timesOf(tester, .p2, after);
      expect(there, greaterThan(0));
      expect(stronger, greaterThanOrEqualTo(there));
    });

    testWidgets('Energy of the effect waits as well (${style.name})', (
      tester,
    ) async {
      final before = start(.p2, 'ENERGY');
      final after = use(before, .p2);
      expect(after.p2.leader.attachedEnergy, 1);
      await open(tester, before, style: style);
      await emit(tester, after);
      final (there, stronger) = await timesOf(tester, .p2, after, more: 1000);
      expect(stronger, greaterThanOrEqualTo(there));
    });
  }

  for (final (name, look) in [
    (
      'only effects have a style',
      const PlayerLook().withMoments([.effect], .slam),
    ),
    ('only plays have a style', const PlayerLook().withMoments([.play], .slam)),
  ]) {
    testWidgets('also if $name', (tester) async {
      final before = start(.p2, 'AFTER');
      final after = use(before, .p2);
      await open(tester, before, look: look);
      await emit(tester, after);
      final (there, stronger) = await timesOf(tester, .p2, after);
      expect(there, greaterThan(0));
      // Both end at the same time, so one can be seen a frame later.
      expect(stronger, greaterThanOrEqualTo(there - 20));
    });
  }

  testWidgets('the picture of a card in a show has its old cost first', (
    tester,
  ) async {
    final before = start(.p2, 'COST');
    final after = use(before, .p2);
    await open(tester, before, style: .slam);
    await emit(tester, after);
    final costs = tester
        .widgetList<BoardCardTile>(
          find.descendant(
            of: find.byType(MomentShow),
            matching: find.byType(BoardCardTile),
          ),
        )
        .where((tile) => tile.instance?.instanceId == 'own')
        .map((tile) => tile.effectiveCost);
    // While the name of its effect is said on it, and then before and after.
    expect(costs, [1, 1, 4]);
    await tester.pumpAndSettle();
  });

  testWidgets('Energy given by hand shows all that is new at once', (
    tester,
  ) async {
    final before = start(.p2, 'AFTER');
    final after = use(before, .p2);
    await open(tester, before);
    await emit(tester, after);
    expect(power(tester, .p2, after), 5000);
    final next = engine
        .applyAction(
          after,
          .p2,
          AttachEnergyAction(targetInstanceId: after.p2.leader.instanceId),
        )
        .valueOrNull!;
    await emit(tester, next);
    expect(power(tester, .p2, next), 8000);
    await tester.pumpAndSettle();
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
    expect(power(tester, .p2, next), 5000);
    final own = find.byKey(const ValueKey('corsair_card_own'));
    expect(tester.widget<BoardCardTile>(own).effectivePower, 5000);
    await tester.pumpAndSettle();
  });
}
