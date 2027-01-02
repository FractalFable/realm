import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

/// A Character with one ability.
Map<String, Object?> _card(String id, Map<String, Object?> ability) => {
  'id': id,
  'name': 'Example $id',
  'type': 'character',
  'colors': ['red'],
  'cost': 4,
  'power': 5000,
  'abilities': [
    {'id': 'a', 'effects': <Object?>[], ...ability},
  ],
};

Map<String, Object?> _does(String id, List<Object?> effects) => _card(id, {
  'trigger': 'activateMain',
  'costs': [
    {'kind': 'restSelf'},
  ],
  'effects': effects,
});

Map<String, Object?> _move(String from, String to, int count) => {
  'kind': 'moveCards',
  'target': {'owner': 'self', 'zone': from},
  'to': to,
  'maxTargets': count,
  'minTargets': count,
};

const _draw = {'kind': 'draw', 'count': 1};

final _starters = buildStarterCatalog();
final _catalog = CardCatalog.fromManifest(
  CardPackManifest.fromJson({
    ..._starters.manifest.toJson(),
    'cards': [
      for (final card in _starters.manifest.cards) card.toJson(),
      _does('SMASHER', [
        {
          'kind': 'koTarget',
          'target': {'owner': 'opponent', 'zone': 'character'},
        },
      ]),
      _card('KEEPER', {
        'trigger': 'insteadOfLeaving',
        'watch': {'owner': 'self', 'zone': 'character'},
        'by': 'opponentEffect',
        'optional': true,
        'costs': [
          {
            'kind': 'moveCards',
            'target': {'owner': 'self', 'zone': 'trash', 'excludeSelf': true},
            'to': 'deckBottom',
            'count': 3,
          },
        ],
      }),
      _does('RECYCLER', [_move('trash', 'deckBottom', 2)]),
      _does('RECYCLEDRAW', [_move('trash', 'deckBottom', 2), _draw]),
      _does('RECALLER', [_move('trash', 'hand', 1)]),
      _does('RECALLDRAW', [_move('trash', 'hand', 1), _draw]),
      _does('SINKER', [_move('hand', 'deckBottom', 2)]),
    ],
  }),
);
final _engine = GameEngine(_catalog);

CardInstance _one(String id) =>
    CardInstance(instanceId: id.toLowerCase(), cardId: id);

GameState _state({
  List<String> own = const [],
  List<String> theirs = const [],
}) {
  final start = _engine
      .createMatch(
        matchId: 'm',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 3,
      )
      .valueOrNull!;
  PlayerBoardState board(PlayerSeat seat, List<String> characters) {
    final all = start.boardOf(seat);
    final cards = [...all.hand, ...all.deck];
    return all.copyWith(
      hand: cards.take(3).toList(),
      trash: cards.skip(3).take(5).toList(),
      life: cards.skip(8).take(4).toList(),
      deck: cards.skip(12).toList(),
      characters: [for (final id in characters) _one(id)],
    );
  }

  return start
      .withBoard(.p1, board(.p1, own))
      .withBoard(.p2, board(.p2, theirs))
      .copyWith(
        phase: .main,
        turnNumber: 5,
        activePlayer: .p1,
        clearPrompt: true,
      );
}

GameState _do(GameState state, GameAction action) {
  final result = _engine.applyAction(
    state,
    state.pendingPrompt?.player ?? state.activePlayer,
    action,
  );
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

GameState _use(GameState state, String id) =>
    _do(state, ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'));

GameState _choose(GameState state, Iterable<String> ids) =>
    _do(state, SelectTargetsAction(targetInstanceIds: ids.toList()));

/// How cards of [seat] move, as [viewer] sees it, in any order.
List<String> _moves(
  GameState before,
  GameState after,
  ViewerRole viewer, {
  PlayerSeat seat = .p1,
}) => [
  for (final effect in tableEffectsBetween(
    projectGameState(before, viewer),
    projectGameState(after, viewer),
  ))
    if (effect case CardMoved(:final from, :final to, :final card)
        when effect.seat == seat)
      [
        if (from.isCard) 'card' else from.id.split(':').first,
        '>',
        if (to.isCard) 'card' else to.id.split(':').first,
        if (card == null) ' hidden',
      ].join(),
]..sort();

void main() {
  for (final (id, count, own, others) in const [
    ('RECYCLER', 2, ['trash>deck', 'trash>deck'], ['trash>deck', 'trash>deck']),
    (
      'RECYCLEDRAW',
      2,
      ['deck>card', 'trash>deck', 'trash>deck'],
      ['deck>hand hidden', 'trash>deck', 'trash>deck'],
    ),
    ('RECALLER', 1, ['trash>card'], ['trash>hand']),
    (
      'RECALLDRAW',
      1,
      ['deck>card', 'trash>card'],
      ['deck>hand hidden', 'trash>hand'],
    ),
    (
      'SINKER',
      2,
      ['card>deck', 'card>deck'],
      ['hand>deck hidden', 'hand>deck hidden'],
    ),
  ]) {
    test('both players see what $id moves', () {
      final asked = _use(_state(own: [id]), id.toLowerCase());
      final from = id == 'SINKER' ? asked.p1.hand : asked.p1.trash;
      final moved = _choose(asked, from.take(count).map((c) => c.instanceId));
      expect(moved.pendingPrompt, isNull);
      expect(_moves(asked, moved, .p1), own);
      for (final viewer in [ViewerRole.p2, ViewerRole.spectator]) {
        expect(_moves(asked, moved, viewer), others, reason: viewer.name);
      }
    });
  }

  for (final (viewer, brightness, seed) in const [
    (PlayerSeat.p1, Brightness.dark, 0xFF6B2D5C),
    (PlayerSeat.p2, Brightness.light, 0xFF1B5E20),
  ]) {
    testWidgets('${viewer.name} sees the target until it is saved, and then '
        'the cards that go back', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final cubit = TableCubit(catalog: _catalog);
      addTearDown(cubit.close);
      void show(GameState state) => cubit.emit(
        TableActive(
          mode: .online,
          p1Handle: 'Ana',
          p2Handle: 'Ben',
          projectedState: projectGameState(
            state,
            ViewerRole.values.byName(viewer.name),
          ),
        ),
      );
      var state = _state(own: ['SMASHER'], theirs: ['KEEPER', 'RECYCLER']);
      show(state);
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          brightness: brightness,
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final marks = _key('corsair_tile_targeted');
      Future<void> go(GameState next) async {
        state = next;
        show(state);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      void expectOnKeeper() {
        expect(marks, findsOneWidget);
        expect(
          find.descendant(of: _key('corsair_card_keeper'), matching: marks),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_card_keeper'),
            matching: _key('corsair_tile_cue'),
          ),
          findsOneWidget,
        );
      }

      await go(_use(state, 'smasher'));
      expect(marks, findsNothing, reason: 'it can still be another one');
      await go(_choose(state, ['keeper']));
      expectOnKeeper();
      await go(_do(state, const ConfirmAbilityAction(use: true)));
      expectOnKeeper();

      final paid = _choose(
        state,
        state.p2.trash.take(3).map((card) => card.instanceId),
      );
      expect(
        _moves(state, paid, ViewerRole.values.byName(viewer.name), seat: .p2),
        ['trash>deck', 'trash>deck', 'trash>deck'],
      );
      final back = {for (final card in state.p2.trash.take(3)) card.instanceId};
      List<Rect> flying() => [
        for (final tile in find.byType(BoardCardTile).evaluate())
          if (back.contains(
            (tile.widget as BoardCardTile).instance?.instanceId,
          ))
            tester.getRect(find.byWidget(tile.widget)),
      ];
      show(paid);
      await tester.pump();
      await tester.pump();
      // The timers of the cards start, and then the cards.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 600));
      expect(marks, findsNothing);
      // All three are large, and none of them hides another one.
      final shown = flying()..sort((a, b) => a.left.compareTo(b.left));
      expect(shown, hasLength(3));
      for (final (i, card) in shown.indexed) {
        expect(card.width, greaterThan(150));
        if (i > 0) expect(card.left, greaterThanOrEqualTo(shown[i - 1].right));
      }
      await tester.pumpAndSettle();
      expect(flying(), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, count) in const [
    (Size(280, 653), 30),
    (Size(280, 653), 1),
    (Size(1280, 800), 30),
  ]) {
    testWidgets('$count cards that go back stay on the table at $size', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final start = _state();
      final board = start.p2;
      final full = start.withBoard(
        .p2,
        board.copyWith(
          trash: board.deck.take(count).toList(),
          deck: board.deck.skip(count).toList(),
        ),
      );
      final emptied = start
          .withBoard(
            .p2,
            board.copyWith(
              trash: const [],
              deck: [...full.p2.deck, ...full.p2.trash],
            ),
          )
          .copyWith(sequence: start.sequence + 1);
      TableActive table(GameState state) => TableActive(
        mode: .online,
        p1Handle: 'Ana',
        p2Handle: 'Ben',
        projectedState: projectGameState(state, .p1),
      );
      final cubit = TableCubit(catalog: _catalog)..emit(table(full));
      addTearDown(cubit.close);
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      cubit.emit(table(emptied));
      final back = {for (final card in full.p2.trash) card.instanceId};
      var most = 0;
      for (var frame = 0; frame < 50; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
        final flying = [
          for (final tile in find.byType(BoardCardTile).evaluate())
            if (back.contains(
              (tile.widget as BoardCardTile).instance?.instanceId,
            ))
              tester.getRect(find.byWidget(tile.widget)),
        ];
        most = most > flying.length ? most : flying.length;
        for (final card in flying) {
          expect(card.left, greaterThanOrEqualTo(0));
          expect(card.right, lessThanOrEqualTo(size.width));
        }
      }
      expect(most, greaterThanOrEqualTo(count > 1 ? 15 : 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
