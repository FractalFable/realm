import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/src/match_log_writer.dart';
import 'package:corsair_core/testing.dart';
import 'package:test/test.dart';

/// Plays a match and calls [check] with the match before and after each action.
GameState _play(
  CardCatalog catalog,
  DeckList first,
  DeckList second,
  int seed,
  void Function(GameState before, GameState after) check,
) {
  final engine = GameEngine(catalog);
  final bot = SoloBot(catalog);
  var state = engine
      .createMatch(matchId: 'm', p1Deck: first, p2Deck: second, seed: seed)
      .valueOrNull!;
  for (var i = 0; i < 600 && !state.isGameOver; i++) {
    final seat = engine.legalActions(state, .p1).isNotEmpty
        ? PlayerSeat.p1
        : PlayerSeat.p2;
    final next = engine
        .applyAction(state, seat, bot.chooseAction(state, seat))
        .valueOrNull!;
    check(state, next);
    state = next;
  }
  return state;
}

/// Each card and the name of the place where it is.
Map<String, (String, CardInstance)> _places(GameState state) => {
  for (final board in [state.p1, state.p2])
    for (final (place, cards) in [
      ('play', [board.leader, ...board.characters, ?board.stage]),
      ('hand', board.hand),
      ('deck', board.deck),
      ('life', board.life),
      ('trash', board.trash),
    ])
      for (final card in cards) card.instanceId: (place, card),
};

Iterable<GameLogEntry> _new(GameState before, GameState after) =>
    after.log.skip(before.log.length);

void main() {
  final builtIn = buildDefaultCorsairCatalog();
  final lanterns = CardCatalog.fromManifest(lanternPack());
  final matches = [
    for (final color in [CardColor.red, CardColor.blue, CardColor.green])
      (builtIn, buildStarterDeck(color), buildEx02StarterDeck()),
    (
      lanterns,
      lanterns.manifest.starterDecks.first.deck,
      lanterns.manifest.starterDecks.last.deck,
    ),
  ];

  test('what a card does when it is played is called as on the card', () {
    final names = <(bool, String)>{};
    for (final (catalog, first, second) in matches) {
      _play(catalog, first, second, 7, (before, after) {
        for (final entry in _new(before, after)) {
          if (entry.type != 'abilityTriggered') continue;
          final card = _places(after)[entry.sourceInstanceId]?.$2;
          if (card == null) continue;
          final name = RegExp(r'^\[(Main|On Play)\] of ')
              .firstMatch(entry.message)
              ?.group(1);
          if (name == null) continue;
          names.add((catalog.of(card).type == .event, name));
        }
      });
    }
    expect(names, {(true, 'Main'), (false, 'On Play')});
  });

  group('the log of whole matches', () {
    test('names every card that has moved, with its number', () {
      var searches = 0;
      for (final (catalog, first, second) in matches) {
        _play(catalog, first, second, 7, (before, after) {
          final old = _places(before);
          final text = _new(before, after).map((e) => e.fullMessage).join('\n');
          if (before.pendingPrompt
              case SelectFromRevealedPrompt(:final revealedCards)
              when after.pendingPrompt is! SelectFromRevealedPrompt) {
            searches++;
            expect(
              text,
              contains(RegExp(r'and put \d+ cards? |shuffled the deck')),
              reason: '${revealedCards.length} cards were looked at',
            );
          }
          for (final MapEntry(key: id, value: (place, card)) in _places(
            after,
          ).entries) {
            if (old[id]?.$1 case final from? when from != place) {
              expect(
                text,
                contains(
                  // The power can follow the number.
                  catalog
                      .require(card.cardId)
                      .nameWithId
                      .replaceFirst(RegExp(r'\)$'), ''),
                ),
                reason: '$id went from $from to $place',
              );
            }
          }
        });
      }
      expect(searches, isPositive);
    });

    test('says so when Energy or what lasts for a while has changed', () {
      for (final (catalog, first, second) in matches) {
        _play(catalog, first, second, 11, (before, after) {
          final kinds = _new(before, after).map((e) => e.kind).toSet();
          for (final seat in PlayerSeat.values) {
            final (old, now) = (before.boardOf(seat), after.boardOf(seat));
            if (old.energyDeck != now.energyDeck) {
              expect(kinds, contains('energy'), reason: '$seat');
            }
          }
          if (after.powerModifiers.length > before.powerModifiers.length) {
            expect(kinds, contains('state'));
          }
        });
      }
    });

    test('never tells a player or a spectator a hidden card', () {
      for (final (catalog, first, second) in matches) {
        final names = {
          for (final card in catalog.manifest.cards) card.id: card.name,
        };
        _play(catalog, first, second, 5, (before, after) {
          for (final viewer in ViewerRole.values) {
            final open = {
              for (final state in [before, after])
                for (final MapEntry(key: id, value: (place, card)) in _places(
                  state,
                ).entries)
                  if (place == 'play' ||
                      place == 'trash' ||
                      card.faceUp ||
                      viewer.seat != null &&
                          id.startsWith('${viewer.seat!.name}_') &&
                          place == 'hand')
                    id: ?names[card.cardId],
            };
            // A player also sees which own cards move, and what a prompt shows.
            final told = {
              // Whoever saw a card played may read about it later on.
              for (final entry in _new(before, after))
                if (entry.type == 'cardPlayed')
                  for (final name in names.values)
                    if (entry.message.contains(name)) name,
              if (viewer.seat case final seat?) ...[
                for (final MapEntry(key: id, value: (place, card)) in _places(
                  after,
                ).entries)
                  if (id.startsWith('${seat.name}_') &&
                      (place == 'hand' || _places(before)[id]?.$1 == 'hand'))
                    ?names[card.cardId],
                for (final state in [before, after])
                  for (final card in switch (state.pendingPrompt) {
                    SelectFromRevealedPrompt(
                      :final player,
                      :final revealedCards,
                    )
                        when player == seat =>
                      revealedCards,
                    LifeTriggerPrompt(:final player, :final lifeCard)
                        when player == seat =>
                      [lifeCard],
                    _ => const <CardInstance>[],
                  })
                    ?names[card.cardId],
              ],
            };
            final seen = projectGameState(
              after,
              viewer,
            ).log.skip(projectGameState(before, viewer).log.length);
            for (final entry in seen) {
              expect(entry.hidden, isNull);
              expect(entry.message, isNotEmpty);
              // These show a card that can be hidden again right after.
              if (const {
                    'searchResolved',
                    'cardsRevealed',
                    'cardPlayed',
                  }.contains(entry.type) ||
                  // Only the player who looked is told what it was.
                  entry.type == 'cardsArranged' && entry.actor == viewer.seat) {
                continue;
              }
              expect(open.keys, containsAll(entry.targetInstanceIds));
              // One name can be a part of another.
              final rest =
                  ([
                    ...open.values,
                    ...told,
                  ]..sort((a, b) => b.length.compareTo(a.length))).fold(
                    entry.message,
                    (text, name) => text.replaceAll(name, ''),
                  );
              for (final name in names.values.toSet()) {
                if (!open.containsValue(name) && !told.contains(name)) {
                  expect(
                    rest,
                    isNot(contains(name)),
                    reason: '$viewer: ${entry.message}',
                  );
                }
              }
            }
          }
        });
      }
    });

    test('is the same match without a log', () {
      const seed = 3;
      final (catalog, first, second) = matches.first;
      final silent = GameEngine(catalog, writesLog: false);
      var quiet = silent
          .createMatch(matchId: 'm', p1Deck: first, p2Deck: second, seed: seed)
          .valueOrNull!;
      final bot = SoloBot(catalog);
      final loud = _play(catalog, first, second, seed, (_, _) {});
      while (!quiet.isGameOver) {
        final seat = silent.legalActions(quiet, .p1).isNotEmpty
            ? PlayerSeat.p1
            : PlayerSeat.p2;
        quiet = silent
            .applyAction(quiet, seat, bot.chooseAction(quiet, seat))
            .valueOrNull!;
      }
      expect(quiet.log, hasLength(1));
      expect(quiet.sequence, loud.sequence);
      expect(quiet.rngState, loud.rngState);
      expect(quiet.winner, loud.winner);
      expect(loud.mark, isNull);
    });
  });

  test('never tells where a shuffle has put a card', () {
    final writer = MatchLogWriter(builtIn);
    final match = GameEngine(builtIn)
        .createMatch(
          matchId: 'm',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 1,
        )
        .valueOrNull!;
    final [card, ...deck] = match.p1.deck;
    final marked = writer.begin(
      match.withBoard(.p1, match.p1.copyWith(deck: deck, trash: [card])),
    );
    final back = marked.withBoard(
      .p1,
      marked.p1.copyWith(deck: [card, ...deck], trash: const []),
    );
    String last(GameState state) => writer.catchUp(state).log.last.fullMessage;

    expect(last(back), endsWith("Trash to the top of P1's deck."));
    expect(
      last(back.copyWith(rngState: match.rngState + 1)),
      endsWith("Trash to P1's deck."),
    );
  });

  test('says of each card that it went to the same end of the deck', () {
    final writer = MatchLogWriter(builtIn);
    final match = GameEngine(builtIn)
        .createMatch(
          matchId: 'm',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 1,
        )
        .valueOrNull!;
    final [a, b, c, ...deck] = match.p1.deck;
    final marked = writer.begin(
      match.withBoard(.p1, match.p1.copyWith(deck: deck, trash: [a, b, c])),
    );
    List<String> lines(List<CardInstance> deck) => [
      for (final entry
          in writer
              .catchUp(
                marked.withBoard(
                  .p1,
                  marked.p1.copyWith(deck: deck, trash: const []),
                ),
              )
              .log
              .skip(marked.log.length))
        entry.fullMessage,
    ];

    expect(lines([...deck, c, a, b]), [
      endsWith("Trash to the bottom of P1's deck."),
    ]);
    expect(lines([b, c, a, ...deck]), [
      endsWith("Trash to the top of P1's deck."),
    ]);
    expect(lines([b, ...deck, c, a]), [
      endsWith("Trash to the bottom of P1's deck."),
      endsWith("Trash to the top of P1's deck."),
    ]);
    // Nothing shows to which end of an empty deck they went.
    expect(lines([a, b, c]), [endsWith("Trash to P1's deck.")]);
    // One in the middle is at neither end.
    expect(lines([a, deck.first, b, ...deck.skip(1), c]), [
      endsWith("Trash to the top of P1's deck."),
      endsWith("Trash to P1's deck."),
      endsWith("Trash to the bottom of P1's deck."),
    ]);
  });

  group('an entry', () {
    const drawn = GameLogEntry(
      sequence: 1,
      turnNumber: 1,
      actor: .p1,
      type: 'cardsDrawn',
      message: 'P1 drew 1 card.',
      hidden: 'P1 drew Anchor.',
      hiddenFor: .p1,
    );

    test('shows what is hidden only to its player', () {
      expect(drawn.fullMessage, 'P1 drew Anchor.');
      expect(drawn.seenBy(.p1)?.message, 'P1 drew Anchor.');
      expect(drawn.seenBy(.p1)?.hidden, isNull);
      expect(drawn.seenBy(.p2)?.message, 'P1 drew 1 card.');
      expect(drawn.seenBy(null)?.message, 'P1 drew 1 card.');
      expect('${drawn.seenBy(.p2)?.toJson()}', isNot(contains('Anchor')));
    });

    test('that nobody may see is not there for anyone', () {
      const skipped = GameLogEntry(
        sequence: 1,
        turnNumber: 1,
        actor: .p1,
        type: 'abilitySkipped',
        message: '',
        hidden: 'Anchor (a) did nothing: its conditions do not hold',
      );
      expect(skipped.seenBy(.p1), isNull);
      expect(skipped.seenBy(null), isNull);
    });

    test('calls players by name, and the reader "you"', () {
      const attack = GameLogEntry(
        sequence: 1,
        turnNumber: 1,
        actor: .p2,
        type: 'attackDeclared',
        message: "P2 attacked P1's Anchor (5000) with P22 (7000).",
      );
      String text(PlayerSeat? you) =>
          attack.textFor(p1Handle: 'Ann', p2Handle: 'P1', you: you);
      expect(text(.p1), 'P1 attacked your Anchor (5000) with P22 (7000).');
      expect(text(.p2), "You attacked Ann's Anchor (5000) with P22 (7000).");
      expect(text(null), "P1 attacked Ann's Anchor (5000) with P22 (7000).");
    });

    test('says which parts of a text are players', () {
      const attack = GameLogEntry(
        sequence: 1,
        turnNumber: 1,
        actor: .p2,
        type: 'attackDeclared',
        message: "P2 attacked P1's Anchor.",
      );
      expect(attack.partsFor(p1Handle: 'Ann', p2Handle: 'Ben', you: .p2), [
        (text: 'You', player: PlayerSeat.p2),
        (text: ' attacked ', player: null),
        (text: 'Ann', player: PlayerSeat.p1),
        (text: "'s", player: null),
        (text: ' Anchor.', player: null),
      ]);
    });

    test('keeps everything in JSON', () {
      expect(GameLogEntry.fromJson(drawn.toJson()).toJson(), drawn.toJson());
    });
  });
}
