import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final paths = buildLearningPaths();
  final course = LearningCourse(catalog, paths);

  LearningPath redWith({
    List<LearningUpgrade> upgrades = const [],
    DeckList? deck,
    String id = 'red',
  }) => LearningPath(
    id: id,
    deck: deck ?? buildStarterDeck(.red),
    upgrades: upgrades,
  );

  LearningUpgrade trade(String cardId, String replaced, {int count = 4}) =>
      LearningUpgrade(
        cards: [DeckEntry(cardId: cardId, count: count)],
        replaces: [DeckEntry(cardId: replaced, count: count)],
      );

  Set<String> cardIds(DeckList deck) => {
    for (final entry in deck.mainDeck) entry.cardId,
  };

  test('ideas follow what a card does, in the order of teaching', () {
    Set<LearningIdea> ideas(String cardId) =>
        learningIdeasOf(catalog.require(cardId));

    expect(ideas('EX01-003'), isEmpty);
    expect(ideas('EX01-049').toList(), [
      LearningIdea.rush,
      LearningIdea.doubleAttack,
    ]);
    expect(ideas('EX01-073').toList(), [
      LearningIdea.mainEvent,
      LearningIdea.knockOut,
      LearningIdea.lifeTrigger,
    ]);
    // Less power for the opponent, not more for the player.
    expect(ideas('EX01-014'), contains(LearningIdea.weaken));
    expect(ideas('EX01-004'), {LearningIdea.onPlay});
    CardDefinition plainWith(CardAbility ability) => CardDefinition.fromJson({
      ...catalog.require('EX01-003').toJson(),
      'abilities': [ability.toJson()],
    });
    final always = plainWith(
      const CardAbility(
        id: 'always',
        trigger: .continuous,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leader),
            delta: 1000,
            duration: .continuous,
          ),
        ],
      ),
    );
    expect(learningIdeasOf(always), {LearningIdea.alwaysOn});
    // What an effect leads to counts, too.
    const nested = CardAbility(
      id: 'nested',
      trigger: .onPlay,
      effects: [
        ConditionalEffect(
          conditions: [YourTurnCondition()],
          effects: [
            PlayCardEffect(
              target: TargetFilter(owner: .self, zone: .hand),
            ),
          ],
          otherwise: [
            MoveCardsEffect(
              target: TargetFilter(owner: .self, zone: .trash),
              to: .hand,
            ),
          ],
        ),
      ],
    );
    expect(learningIdeasOf(plainWith(nested)), {
      LearningIdea.onPlay,
      LearningIdea.playForFree,
      LearningIdea.fromTrash,
      LearningIdea.condition,
    });
    const choice = CardAbility(
      id: 'choice',
      trigger: .onPlay,
      costs: [TurnLifeCost(1, faceUp: true)],
      effects: [
        ChooseOneEffect(
          options: [
            EffectOption(
              label: 'A',
              effects: [AddEnergyEffect(count: 1, active: true)],
            ),
            EffectOption(label: 'B', effects: [DrawCardsEffect(1)]),
          ],
        ),
        MayDoEffect(
          effects: [DrawThenTrashEffect(drawCount: 0, trashCount: 1)],
          ifDone: [
            KoTargetEffect(
              target: TargetFilter(owner: .opponent, zone: .character),
            ),
          ],
        ),
      ],
    );
    expect(learningIdeasOf(plainWith(choice)), {
      LearningIdea.onPlay,
      LearningIdea.knockOut,
      LearningIdea.gainEnergy,
      LearningIdea.changeLife,
      LearningIdea.drawAndTrash,
    });
    const shown = CardAbility(
      id: 'shown',
      trigger: .onPlay,
      effects: [
        RevealTopDeckEffect(
          filter: TargetFilter(owner: .self, zone: .deckTop),
          effects: [TurnLifeEffect(faceUp: true)],
        ),
        ArrangeCardsEffect(count: 2),
      ],
    );
    expect(learningIdeasOf(plainWith(shown)), {
      LearningIdea.onPlay,
      LearningIdea.searchDeck,
      LearningIdea.changeLife,
    });
    const later = CardAbility(
      id: 'later',
      trigger: .onPlay,
      effects: [
        PutOffEffect([
          SetBasePowerEffect(
            target: TargetFilter(owner: .opponent, zone: .character),
            power: 0,
            duration: .thisTurn,
          ),
        ]),
      ],
    );
    expect(learningIdeasOf(plainWith(later)), {
      LearningIdea.onPlay,
      LearningIdea.weaken,
    });
    // Moving cards teaches something else for each way they go.
    for (final (owner, zone, to, idea)
        in <(TargetOwner, TargetZone, CardDestination, LearningIdea?)>[
          (.opponent, .character, .hand, .sendAway),
          (.opponent, .character, .deckBottom, .sendAway),
          (.opponent, .character, .trash, null),
          (.opponent, .field, .deckTop, .sendAway),
          (.self, .character, .hand, null),
          (.self, .trash, .hand, .fromTrash),
          (.self, .trash, .deckBottom, null),
          (.self, .trash, .lifeTop, .changeLife),
          (.opponent, .character, .lifeTopOrBottom, .changeLife),
          (.self, .life, .hand, .changeLife),
        ]) {
      final card = plainWith(
        CardAbility(
          id: 'move',
          trigger: .onPlay,
          effects: [
            MoveCardsEffect(
              target: TargetFilter(owner: owner, zone: zone),
              to: to,
            ),
          ],
        ),
      );
      expect(learningIdeasOf(card), {
        LearningIdea.onPlay,
        ?idea,
      }, reason: '$owner $zone to $to');
    }
    expect(learningTopicOf(catalog.require('EX01-003')), LearningTopic.basics);
    expect(learningTopicOf(catalog.require('EX01-073')), LearningTopic.life);
  });

  test('every built-in path works and starts with plain cards', () {
    expect(course.plans, hasLength(CardColor.values.length));
    for (final plan in course.plans) {
      expect(plan.path.problems(catalog), isEmpty);
      expect(plan.steps.first.newCards.length, greaterThanOrEqualTo(3));
      for (final card in plan.steps.first.newCards) {
        expect(learningIdeasOf(card), isEmpty, reason: card.name);
      }
    }
  });

  test(
    'each step brings few cards, no idea twice, and nothing is left out',
    () {
      for (final plan in course.plans) {
        final seen = <LearningIdea>{};
        final unlocked = <String>{};
        for (final step in plan.steps) {
          expect(step.newCards, isNotEmpty);
          for (final card in step.newCards) {
            expect(unlocked.add(card.id), isTrue, reason: card.id);
          }
          for (final idea in step.newIdeas) {
            expect(seen.add(idea), isTrue, reason: idea.name);
          }
        }
        for (final step in plan.steps.skip(1)) {
          expect(step.newCards.length, lessThanOrEqualTo(maxNewCardsPerStep));
        }
        expect(unlocked, containsAll(cardIds(plan.path.deck)));
      }
    },
  );

  test('a deck holds only unlocked cards, and grows into the legal one', () {
    for (final plan in course.plans) {
      final unlocked = <String>{};
      var size = 0;
      for (var i = 0; i < plan.steps.length; i++) {
        unlocked.addAll(plan.steps[i].newCards.map((card) => card.id));
        final deck = plan.deckAt(i);
        expect(unlocked, containsAll(cardIds(deck)));
        expect(
          cardIds(deck),
          containsAll(plan.steps[i].newCards.map((card) => card.id)),
        );
        expect(deck.mainDeckCount, greaterThanOrEqualTo(minLearningDeckSize));
        expect(deck.mainDeckCount, greaterThanOrEqualTo(size));
        size = deck.mainDeckCount;
        if (i >= plan.growingSteps - 1) {
          expect(validateDeck(deck, catalog), isEmpty);
        }
      }
    }
  });

  test('a declined upgrade leaves the old cards in', () {
    final plan = course.planOf('red')!;
    final first = plan.growingSteps;
    final deck = plan.deckAt(
      first + 1,
      declined: {plan.steps[first].upgrade!.id},
    );
    expect(cardIds(deck), containsAll(['EX01-009', 'EX02-016']));
    expect(cardIds(deck), isNot(contains('EX02-003')));
    expect(cardIds(deck), isNot(contains('EX01-003')));
    expect(validateDeck(deck, catalog), isEmpty);
  });

  test('opponents take turns and know as much as the player', () {
    for (final plan in course.plans) {
      final opponents = <String>{};
      for (var i = 0; i < plan.steps.length; i++) {
        final match = course.matchOf(plan, i, PathProgress());
        final opponent = course.opponentOf(plan, i);
        expect(opponent, isNot(plan));
        opponents.add(opponent.path.id);
        final topic = plan.steps[i].topic;
        if (i > 0 && i < plan.growingSteps) {
          for (final id in cardIds(match.opponentDeck)) {
            final card = catalog.require(id);
            expect(
              learningTopicOf(card).index <= topic.index ||
                  opponent.steps.first.newCards.contains(card),
              isTrue,
            );
          }
        }
      }
      expect(opponents, hasLength(course.plans.length - 1));
    }
  });

  test('upgrades are played against the rivals', () {
    final plan = course.planOf('green')!;
    expect(plan.path.rivals, hasLength(plan.path.upgrades.length));
    for (var i = 0; i < plan.steps.length; i++) {
      final upgrade = i - plan.growingSteps;
      expect(plan.steps[i].difficulty, BotDifficulty.planning);
      if (upgrade >= 0) {
        expect(course.opponentOf(plan, i).path.id, plan.path.rivals[upgrade]);
      }
    }
    // The last one has the complete deck.
    final last = course.matchOf(plan, plan.steps.length - 1, PathProgress());
    expect(validateDeck(last.opponentDeck, catalog), isEmpty);
    // A pack without that rival lets the others play.
    final two = LearningCourse(catalog, [paths[1], paths[2]]);
    final green = two.planOf('green')!;
    expect(two.opponentOf(green, green.growingSteps).path.id, 'blue');
  });

  // While the deck grows, `novice` plays both sides: this is about the decks.
  // The game plays these steps with `planning`, which this does not cover. Over
  // 200 matches against itself, it won only 2% of black/3 and 4% of yellow/2.
  test('the decks of every step are fair enough to win', () {
    const least = 0.15;
    for (final plan in course.plans) {
      for (var i = 0; i < plan.steps.length; i++) {
        final match = course.matchOf(plan, i, PathProgress());
        var wins = 0;
        var games = 0;
        // The first 24 can be bad luck, and then more tell.
        while (games < 24 || games < 96 && wins / games <= least) {
          final game = games++;
          final isFirst = game.isEven;
          final result = simulateMatch(
            catalog,
            first: isFirst ? match.deck : match.opponentDeck,
            second: isFirst ? match.opponentDeck : match.deck,
            seed: simulationSeed(i, game),
            difficulty: i < plan.growingSteps ? .novice : match.difficulty,
            terms: const MatchTerms(freeDecks: true),
          );
          wins += result.winner == (isFirst ? PlayerSeat.p1 : PlayerSeat.p2)
              ? 1
              : 0;
        }
        expect(wins / games, greaterThan(least), reason: match.name);
      }
    }
  });

  test('what only the opponent does is told once, before that match', () {
    for (final plan in course.plans) {
      final known = <LearningIdea>{};
      for (var i = 0; i < plan.steps.length; i++) {
        known.addAll(plan.steps[i].newIdeas);
        final surprises = course.surprisesAt(plan, i);
        expect(surprises.intersection(known), isEmpty);
        known.addAll(surprises);
        final deck = course.matchOf(plan, i, PathProgress()).opponentDeck;
        for (final id in cardIds(deck)) {
          expect(known, containsAll(learningIdeasOf(catalog.require(id))));
        }
      }
    }
  });

  test('a path without plain cards starts with its easiest ones', () {
    final plan = LearningPlan(
      LearningPath(id: 'tides', deck: buildEx02StarterDeck()),
      catalog,
    );
    expect(plan.steps.first.newCards, hasLength(3));
    expect(plan.steps.first.newIdeas, contains(LearningIdea.blocker));
    expect(plan.deckAt(0).mainDeckCount, minLearningDeckSize);
    // The only path of a pack plays against itself.
    final alone = LearningCourse(catalog, [plan.path]);
    expect(alone.opponentOf(alone.plans.single, 3), alone.plans.single);
  });

  test('a path that cannot work says why, and is left out', () {
    final broken = [
      redWith(id: 'a/b'),
      redWith(upgrades: [trade('EX02-003', 'EX01-014')]),
      redWith(upgrades: [trade('EX02-003', 'EX02-005')]),
      redWith(upgrades: [trade('EX02-004', 'EX01-003')]),
      redWith(upgrades: [trade('EX01-009', 'EX01-003')]),
      redWith(upgrades: [trade('EX02-003', 'EX01-003', count: 0)]),
      redWith(
        upgrades: [
          LearningUpgrade(
            cards: const [DeckEntry(cardId: 'EX02-003', count: 4)],
            replaces: const [DeckEntry(cardId: 'EX01-003', count: 3)],
          ),
        ],
      ),
      LearningPath(
        id: 'red',
        deck: buildStarterDeck(.red),
        rivals: const ['blue'],
      ),
      redWith(
        deck: DeckList(name: '', leaderId: 'EX01-001', mainDeck: const []),
      ),
      LearningPath(
        id: 'red',
        deck: buildStarterDeck(.red),
        notes: const {'NO-1': 'Unknown.'},
      ),
    ];
    for (final path in broken) {
      expect(path.problems(catalog), isNotEmpty);
    }
    expect(LearningCourse(catalog, broken).plans, isEmpty);
  });

  test('a path keeps everything in JSON', () {
    final path = LearningPath(
      id: 'red',
      deck: buildStarterDeck(.red),
      summary: 'Attack early.',
      upgrades: [trade('EX02-003', 'EX01-009')],
      rivals: const ['blue'],
      notes: const {'EX02-003': 'Attack with it early.'},
    );
    final json = jsonEncode(path.toJson());
    final again = LearningPath.fromJson(
      jsonDecode(json) as Map<String, Object?>,
    );
    expect(jsonEncode(again.toJson()), json);
    expect(again.problems(catalog), isEmpty);
  });

  group('a card pack with learning paths', () {
    LearningPath path(String id, {List<String> rivals = const []}) =>
        LearningPath(
          id: id,
          deck: buildStarterDeck(.red),
          upgrades: [
            if (rivals.isNotEmpty)
              LearningUpgrade(
                cards: const [DeckEntry(cardId: 'EX01-014', count: 2)],
                replaces: const [DeckEntry(cardId: 'EX01-009', count: 2)],
              ),
          ],
          rivals: rivals,
        );
    CardPackManifest parse(Object? learning) => CardPackManifest.parse(
      jsonEncode({
        ...buildStarterPackManifest().toJson(),
        'learning': learning,
      }),
    );

    test('takes the place of the built-in ones', () {
      final pack = parse([path('mine').toJson(), path('last').toJson()]);
      final merged = CardCatalog.merge([
        pack,
        CardPackManifest(
          packId: 'more',
          name: 'More',
          version: '1',
          cards: const [],
          learning: [path('other'), path('mine')],
        ),
      ]);
      expect(learningPackOf(merged), pack.packId);
      expect(learningPackOf(catalog), isNull);
      expect(learningPathsOf(CardCatalog.fromManifest(pack)), pack.learning);
      expect(
        LearningCourse(
          merged,
          learningPathsOf(merged),
        ).plans.map((plan) => plan.path.id),
        ['mine', 'last', 'other'],
      );
      expect(
        jsonEncode(CardPackManifest.fromJson(pack.toJson()).toJson()),
        jsonEncode(pack.toJson()),
      );
      expect(learningPathsOf(catalog), hasLength(6));
    });

    test('says what is wrong with them', () {
      final wrong = <String, Object?>{
        '"learning" is missing': <String, Object?>{},
        'Two learning paths': [path('a').toJson(), path('a').toJson()],
        'Learning path "a/b"': [path('a/b').toJson()],
        'no rival "gone"': [
          path('a', rivals: ['gone']).toJson(),
        ],
        '"learning[0].deck"': [
          {'id': 'a'},
        ],
        '"learning[1]"': [path('a').toJson(), 3],
        '"learning[0].upgrades[0].replaces"': [
          {
            ...path('a').toJson(),
            'upgrades': [
              {'cards': <Object?>[]},
            ],
          },
        ],
        '"learning[0].rivals[0]"': [
          {
            ...path('a').toJson(),
            'rivals': [1],
          },
        ],
      };
      for (final MapEntry(key: message, value: learning) in wrong.entries) {
        expect(
          () => parse(learning),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains(message),
            ),
          ),
        );
      }
    });
  });

  group('progress', () {
    final red = course.planOf('red')!;

    test('a win opens the next step, a loss keeps the step open', () {
      var progress = LearningProgress().choose('red');
      expect(progress.hasStarted('red'), isFalse);
      var match = course.matchOf(red, 0, progress['red']);
      progress = progress.withResult(match.name, won: false);
      expect(progress['red'].stepsWon, 0);
      expect(progress['red'].losses, 1);
      expect(progress.hasStarted('red'), isTrue);

      match = course.matchOf(red, 0, progress['red']);
      progress = progress.withResult(match.name, won: true);
      expect(progress['red'].stepsWon, 1);
      expect(progress['red'].losses, 0);
      expect(progress.pathId, 'red');
    });

    test('a result counts once', () {
      final match = course.matchOf(red, 0, PathProgress());
      final once = LearningProgress().withResult(match.name, won: true);
      expect(once.withResult(match.name, won: true), same(once));
      expect(once.withResult(match.name, won: false), same(once));
      expect(() => once.withResult('red', won: true), throwsArgumentError);
    });

    test('another choice of cards is another match with the same result', () {
      final step = red.growingSteps;
      final taken = PathProgress(stepsWon: step, matches: 9);
      final declined = taken.copyWith(
        declined: {red.steps[step].upgrade!.id, 'gone'},
      );
      final names = {
        for (final progress in [taken, declined])
          course.matchOf(red, step, progress).name,
      };
      expect(names, hasLength(2));
      for (final name in names) {
        final after = LearningProgress(paths: {'red': declined})
            .withResult(name, won: true);
        expect(after['red'].stepsWon, step + 1);
      }
      // A later choice does not change the match of an earlier step.
      expect(
        course.matchOf(red, 0, declined).name,
        course.matchOf(red, 0, taken).name,
      );
    });

    test('each upgrade of a path has its own id', () {
      for (final plan in course.plans) {
        final ids = plan.path.upgrades.map((upgrade) => upgrade.id);
        expect(ids.toSet(), hasLength(ids.length));
      }
    });

    test('playing an earlier step again changes no step', () {
      final progress = LearningProgress(
        paths: {'red': PathProgress(stepsWon: 3, losses: 1, matches: 5)},
      );
      for (final won in [true, false]) {
        final match = course.matchOf(red, 1, progress['red']);
        final after = progress.withResult(match.name, won: won)['red'];
        expect((after.stepsWon, after.losses, after.matches), (3, 1, 6));
      }
    });

    test('help gives extra cards, and paths keep their own progress', () {
      final match = course.matchOf(red, 0, PathProgress(), hasHelp: true);
      expect(match.extraCards, helpCards);
      expect(course.matchOf(red, 0, PathProgress()).extraCards, 0);

      final progress = LearningProgress(
        paths: {
          'red': PathProgress(stepsWon: 7, declined: {'A+-B'}),
        },
      ).choose('blue');
      expect(progress['blue'].stepsWon, 0);
      final again = LearningProgress.fromJson(
        jsonDecode(jsonEncode(progress.toJson())) as Map<String, Object?>,
      );
      expect(again.toJson(), progress.toJson());
      expect(again.pathId, 'blue');
      expect(again['red'].declined, {'A+-B'});
    });

    test('two devices together have what either of them has', () {
      final here = LearningProgress(
        pathId: 'red',
        paths: {
          'red': PathProgress(
            stepsWon: 2,
            losses: 1,
            matches: 9,
            declined: {'C+-D'},
          ),
          'blue': PathProgress(stepsWon: 1, matches: 1),
        },
      );
      final there = LearningProgress(
        pathId: 'green',
        paths: {
          'red': PathProgress(stepsWon: 4, matches: 5, declined: {'A+-B'}),
          'blue': PathProgress(matches: 3),
          'green': PathProgress(stepsWon: 1, matches: 1),
        },
      );
      final both = here.joined(there);
      expect(both.pathId, 'red');
      expect(both.stepsWon, 6);
      expect(
        (both['red'].stepsWon, both['red'].losses, both['red'].matches),
        (4, 0, 9),
      );
      expect(both['red'].declined, {'A+-B', 'C+-D'});
      expect((both['blue'].stepsWon, both['blue'].matches), (1, 3));
      expect(both.joined(there).toJson(), both.toJson());
      expect(LearningProgress().joined(there).toJson(), there.toJson());
      expect(LearningProgress().isEmpty, isTrue);
      expect(here.isEmpty, isFalse);
    });
  });
}
