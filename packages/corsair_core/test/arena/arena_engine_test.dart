import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

/// The built-in cards, where [rarityOf] says how rare each one is.
CardCatalog _withRarities(CardRarity? Function(int index) rarityOf) {
  final base = buildDefaultCorsairCatalog();
  return CardCatalog.merge([
    for (final pack in base.packs)
      CardPackManifest.fromJson({
        ...pack.toJson(),
        'cards': [
          for (final (index, card) in pack.cards.indexed)
            {...card.toJson(), 'rarity': ?rarityOf(index)?.name},
        ],
      }),
  ]);
}

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = ArenaEngine(catalog);

  ArenaRun begin(int seed, [ArenaEngine? other]) {
    final rules = other ?? engine;
    final run = ArenaRun(seed: seed);
    return rules.chooseLeader(run, rules.leaderOffers(run).first.id);
  }

  /// [run] with a whole deck, always the card at [index] of an offer.
  ArenaRun drafted(ArenaRun run, {int index = 0, ArenaEngine? other}) {
    final rules = other ?? engine;
    var next = run;
    while (rules.stageOf(next) == .draft) {
      next = rules.pick(next, rules.offerIn(next)!.cards[index].id);
    }
    return next;
  }

  ArenaRun finish(ArenaRun run, {required bool hasWon}) =>
      engine.finishMatch(run, matchId: engine.matchIdOf(run)!, hasWon: hasWon);

  ArenaRun skipAll(ArenaRun run) {
    var next = run;
    while (engine.stageOf(next) == .trade) {
      next = engine.skipTrade(next);
    }
    return next;
  }

  group('the draft', () {
    test(
      'starts with three different Leaders, and only they can be chosen',
      () {
        final run = ArenaRun(seed: 4);
        expect(engine.stageOf(run), ArenaStage.leader);
        expect(engine.offerIn(run), isNull);
        final offers = engine.leaderOffers(run);
        expect({for (final leader in offers) leader.id}, hasLength(3));
        final other = engine.leaders.firstWhere((l) => !offers.contains(l));
        expect(engine.chooseLeader(run, other.id), same(run));
        final next = engine.chooseLeader(run, offers.last.id);
        expect(next.leaderId, offers.last.id);
        expect(engine.stageOf(next), ArenaStage.draft);
        expect(engine.chooseLeader(next, offers.first.id), same(next));
      },
    );

    test('gives a legal deck, whatever the player takes', () {
      for (var seed = 1; seed <= 40; seed++) {
        final run = drafted(begin(seed), index: seed % 3);
        expect(engine.stageOf(run), ArenaStage.match);
        expect(validateDeck(engine.deckOf(run), catalog), isEmpty);
      }
    });

    test('offers three different cards that the deck has room for', () {
      for (var seed = 1; seed <= 20; seed++) {
        var run = begin(seed);
        while (engine.stageOf(run) == .draft) {
          final offer = engine.offerIn(run)!;
          expect({for (final card in offer.cards) card.id}, hasLength(3));
          for (final card in offer.cards) {
            expect(engine.copiesOf(run, card.id), inInclusiveRange(1, 2));
          }
          // The same one again and again, for as long as there is room.
          final known = offer.cards.where((c) => run.deck.containsKey(c.id));
          run = engine.pick(run, (known.firstOrNull ?? offer.cards.first).id);
        }
      }
    });

    test('takes only a card on offer', () {
      final run = begin(3);
      final offered = {for (final card in engine.offerIn(run)!.cards) card.id};
      final other = catalog.byId.keys.firstWhere((id) => !offered.contains(id));
      expect(engine.pick(run, other), same(run));
      expect(engine.skipTrade(run), same(run));
      expect(engine.match(run), isNull);
    });

    test('has a rare offer first and after every eight', () {
      for (var seed = 1; seed <= 20; seed++) {
        var run = begin(seed);
        while (engine.stageOf(run) == .draft) {
          final offer = engine.offerIn(run)!;
          final leader = catalog.require(run.leaderId!);
          final hasRoom = DeckForge(catalog)
              .cardsFor(leader)
              .any(
                (card) =>
                    engine.tierOf(run, card.id) != .normal &&
                    (run.deck[card.id] ?? 0) < 4,
              );
          if (run.steps % picksPerRareOffer == 0 && hasRoom) {
            expect(offer.tier, isNot(ArenaTier.normal), reason: '$seed');
          }
          run = engine.pick(run, offer.cards.first.id);
        }
      }
    });
  });

  group('rarities', () {
    test('of the pack decide, and the best cards come up now and then', () {
      final other = ArenaEngine(
        _withRarities((index) => CardRarity.values[index % 5]),
      );
      final seen = <ArenaTier, int>{};
      for (var seed = 1; seed <= 60; seed++) {
        var run = begin(seed, other);
        while (other.stageOf(run) == .draft) {
          final offer = other.offerIn(run)!;
          seen.update(offer.tier, (n) => n + 1, ifAbsent: () => 1);
          expect([
            for (final card in offer.cards) other.tierOf(run, card.id).index,
          ], everyElement(lessThanOrEqualTo(offer.tier.index)));
          run = other.pick(run, offer.cards.first.id);
        }
      }
      expect(seen.keys.toSet(), ArenaTier.values.toSet());
      expect(seen[ArenaTier.normal], greaterThan(seen[ArenaTier.rare]!));
      expect(seen[ArenaTier.rare], greaterThan(seen[ArenaTier.superRare]!));
    });

    test('that are missing never leave an offer without a choice', () {
      // Only two cards of the pack are secret rares, and none is a rare.
      final other = ArenaEngine(
        _withRarities((index) => index < 4 ? .secretRare : .common),
      );
      for (var seed = 1; seed <= 20; seed++) {
        final run = drafted(begin(seed, other), other: other);
        expect(run.deckSize, 50);
      }
    });

    test('that are missing never make a rare offer normal', () {
      // Secret rares are the only rare cards, and there are many of them.
      final other = ArenaEngine(
        _withRarities((index) => index.isEven ? .secretRare : .common),
      );
      for (var seed = 1; seed <= 20; seed++) {
        var run = begin(seed, other);
        while (other.stageOf(run) == .draft) {
          final offer = other.offerIn(run)!;
          if (run.steps % picksPerRareOffer == 0) {
            expect(offer.tier, ArenaTier.secretRare);
          }
          run = other.pick(run, offer.cards.last.id);
        }
        run = other.finishMatch(
          run,
          matchId: other.matchIdOf(run)!,
          hasWon: true,
        );
        expect(other.offerIn(run)!.tier, ArenaTier.secretRare);
      }
    });

    test('come from a pack and go back into it', () {
      final json = catalog.manifest.cards.first.toJson();
      expect(json.containsKey('rarity'), isFalse);
      final card = CardDefinition.fromJson({...json, 'rarity': 'SuperRare'});
      expect(card.rarity, CardRarity.superRare);
      expect(CardDefinition.fromJson(card.toJson()).rarity, card.rarity);
      expect(card.asCustom().rarity, card.rarity);
      expect(
        () => CardDefinition.fromJson({...json, 'rarity': 'shiny'}),
        throwsArgumentError,
      );
    });
  });

  group('after a match', () {
    test('a win brings one rare trade, and a loss three', () {
      final run = drafted(begin(9));
      final won = finish(run, hasWon: true);
      expect((won.wins, won.losses, won.trades), (1, 0, 1));
      expect(engine.offerIn(won)!.tier, isNot(ArenaTier.normal));
      final lost = finish(run, hasWon: false);
      expect((lost.wins, lost.losses, lost.trades), (0, 1, 3));
      expect(engine.stageOf(skipAll(lost)), ArenaStage.match);
    });

    test('a trade keeps the size and the rules of the deck', () {
      for (var seed = 1; seed <= 20; seed++) {
        var run = drafted(begin(seed), index: seed % 3);
        for (var i = 0; i < 6; i++) {
          run = finish(run, hasWon: i.isEven && run.losses < 2 || i > 3);
          while (engine.stageOf(run) == .trade) {
            final takes = engine.offerIn(run)!.cards.last.id;
            final gives = run.deck.keys.firstWhere((id) => id != takes);
            final (had, new_) = (run.deck[gives]!, run.deck[takes] ?? 0);
            final count = engine.copiesToTrade(run, takes: takes, gives: gives);
            run = engine.trade(run, takes: takes, gives: gives);
            expect(run.deck[gives] ?? 0, had - count);
            expect(run.deck[takes], new_ + count);
            // The deck knows after which match a card came.
            expect(run.joined[takes], run.wins + run.losses);
            expect(run.joined.keys, everyElement(isIn(run.deck.keys)));
            expect(ArenaRun.fromJson(run.toJson()).joined, run.joined);
            // A deck that the player saves is one like any other.
            expect(
              engine.deckOf(run).mainDeck.map((entry) => entry.joined),
              everyElement(isNull),
            );
            expect(
              engine
                  .deckOf(run, forMatch: true)
                  .mainDeck
                  .firstWhere((entry) => entry.cardId == takes)
                  .joined,
              run.wins + run.losses,
            );
            expect(validateDeck(engine.deckOf(run), catalog), isEmpty);
          }
        }
      }
    });

    test('nothing that is not there can be traded', () {
      final run = finish(drafted(begin(9)), hasWon: true);
      final takes = engine.offerIn(run)!.cards.first.id;
      final gives = run.deck.keys.firstWhere((id) => id != takes);
      final other = catalog.byId.keys.firstWhere(
        (id) => !run.deck.containsKey(id),
      );
      expect(engine.trade(run, takes: takes, gives: takes), same(run));
      expect(engine.trade(run, takes: takes, gives: other), same(run));
      final notOffered = catalog.byId.keys.firstWhere(
        (id) => !engine.offerIn(run)!.cards.any((card) => card.id == id),
      );
      expect(engine.trade(run, takes: notOffered, gives: gives), same(run));
      expect(engine.pick(run, takes), same(run));
    });

    test('each match counts once', () {
      final run = drafted(begin(9));
      final id = engine.matchIdOf(run)!;
      final won = engine.finishMatch(run, matchId: id, hasWon: true);
      expect(engine.finishMatch(won, matchId: id, hasWon: true), same(won));
      final ready = skipAll(won);
      expect(engine.finishMatch(ready, matchId: id, hasWon: true), same(ready));
    });

    test('the run ends after seven wins or three losses', () {
      for (final hasWon in [true, false]) {
        var run = drafted(begin(9));
        var matches = 0;
        while (engine.stageOf(run) != .over) {
          run = skipAll(finish(run, hasWon: hasWon));
          matches++;
        }
        expect(matches, hasWon ? maxArenaWins : maxArenaLosses);
        expect(run.trades, 0);
        expect(engine.offerIn(run), isNull);
        expect(engine.match(run), isNull);
        expect(engine.retire(run), same(run));
      }
      expect(engine.stageOf(engine.retire(begin(2))), ArenaStage.over);
    });
  });

  group('opponents', () {
    test('have a drafted deck of another Leader and can be played', () {
      var run = drafted(begin(11));
      final ids = <String>{};
      while (engine.stageOf(run) == .match) {
        final match = engine.match(run)!;
        ids.add(match.id);
        expect(validateDeck(match.opponentDeck, catalog), isEmpty);
        expect(match.opponentDeck.leaderId, isNot(run.leaderId));
        final played = simulateMatch(
          catalog,
          first: match.deck,
          second: match.opponentDeck,
          seed: match.seed,
          difficulty: .novice,
          terms: match.terms,
        );
        expect(played.winner, isNotNull);
        run = skipAll(finish(run, hasWon: run.losses == 2 || run.wins.isOdd));
      }
      expect(ids, hasLength(run.wins + run.losses));
    });

    test('are the same after a reload', () {
      final run = drafted(begin(11));
      final again = ArenaRun.fromJson(
        jsonDecode(jsonEncode(run.toJson())) as Map<String, Object?>,
      );
      final other = ArenaEngine(buildDefaultCorsairCatalog());
      expect(
        jsonEncode(other.match(again)!.opponentDeck.toJson()),
        jsonEncode(engine.match(run)!.opponentDeck.toJson()),
      );
    });

    test('are played by the strongest bot from the first match on', () {
      final run = drafted(begin(11));
      expect(engine.match(run)!.difficulty, BotDifficulty.planning);
    });
  });

  group('a kept run', () {
    test('drafts again what other cards have taken away', () {
      final run = finish(drafted(begin(6)), hasWon: false);
      final gone = run.deck.keys.first;
      final broken = run.copyWith(
        deck: {
          for (final MapEntry(:key, :value) in run.deck.entries)
            if (key == gone) 'GONE-001': value else key: value,
        },
      );
      final next = engine.repaired(broken)!;
      expect(next.deckSize, 50 - run.deck[gone]!);
      expect(engine.stageOf(next), ArenaStage.draft);
      // Then it goes on where it was.
      final whole = drafted(next);
      expect((engine.stageOf(whole), whole.trades), (ArenaStage.trade, 3));
    });

    test('is over without its Leader, and fine without one yet', () {
      final run = begin(6);
      expect(engine.repaired(run)!.toJson(), run.toJson());
      expect(engine.repaired(ArenaRun(seed: 6)), isNotNull);
      expect(engine.repaired(run.copyWith(leaderId: 'GONE-001')), isNull);
      expect(engine.repaired(run.copyWith(leaderId: 'EX01-003')), isNull);
    });
  });

  group('cards that do nothing with the Leader', () {
    // Every second card asks for a Leader that nobody has.
    final base = buildDefaultCorsairCatalog();
    final dead = <String>{};
    final other = ArenaEngine(
      CardCatalog.merge([
        for (final pack in base.packs)
          CardPackManifest.fromJson({
            ...pack.toJson(),
            'cards': [
              for (final (index, card) in pack.cards.indexed)
                if (card.type != .leader && index.isEven && dead.add(card.id))
                  {
                    ...card.toJson(),
                    'keywords': <String>[],
                    'abilities': [
                      {
                        'id': 'nobody',
                        'trigger': 'onPlay',
                        'conditions': [
                          {
                            'kind': 'matching',
                            'filter': {
                              'owner': 'self',
                              'zone': 'leader',
                              'names': ['Nobody'],
                            },
                          },
                        ],
                        'effects': [
                          {'kind': 'draw', 'count': 1},
                        ],
                      },
                    ],
                  }
                else
                  card.toJson(),
            ],
          }),
      ]),
    );

    test('never come up, for the player and for opponents', () {
      expect(other.leaders, isNotEmpty);
      for (var seed = 1; seed <= 10; seed++) {
        var run = begin(seed, other);
        while (other.stageOf(run) == .draft) {
          final offer = other.offerIn(run)!;
          expect(
            dead.intersection({for (final c in offer.cards) c.id}),
            <String>{},
          );
          run = other.pick(run, offer.cards.first.id);
        }
        final opponent = other.match(run)!.opponentDeck;
        expect(
          dead.intersection({for (final e in opponent.mainDeck) e.cardId}),
          <String>{},
        );
        run = other.finishMatch(
          run,
          matchId: other.matchIdOf(run)!,
          hasWon: seed.isEven,
        );
        final trade = other.offerIn(run)!;
        expect(
          dead.intersection({for (final card in trade.cards) card.id}),
          <String>{},
        );
      }
    });

    test('stay in a deck that has them already', () {
      final run = begin(1, other);
      final leader = other.catalog.require(run.leaderId!);
      final id = DeckForge(other.catalog)
          .cardsFor(leader)
          .firstWhere((card) => dead.contains(card.id))
          .id;
      final kept = run.copyWith(deck: {id: 2});
      expect(other.repaired(kept)!.deck, {id: 2});
    });
  });

  test('one card in any number is no choice for a draft', () {
    final cards = catalog.packs.first.cards;
    final leader = cards.firstWhere((card) => card.type == .leader);
    final others = cards
        .where((c) => c.type != .leader && catalog.allowsInDeck(c, leader))
        .take(5);
    final few = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'few',
        name: 'Few',
        version: '1',
        cards: [
          leader,
          ...others.take(4),
          CardDefinition.fromJson({
            ...others.last.toJson(),
            'abilities': [
              {
                'id': 'any-number',
                'trigger': 'continuous',
                'effects': [
                  {'kind': 'anyNumberInDeck'},
                ],
              },
            ],
          }),
        ],
      ),
    );
    expect(few.require(others.last.id).isUnlimited, isTrue);
    expect(ArenaEngine(few).leaders, isEmpty);
  });

  group('a step from afar', () {
    test('does the same as here, and counts once', () {
      ArenaStep sent(ArenaStep step) => ArenaStep.fromJson(
        jsonDecode(jsonEncode(step.toJson())) as Map<String, Object?>,
      );
      final start = ArenaRun(seed: 9);
      final leader = engine.leaderOffers(start).first.id;
      var run = engine.take(start, sent(ChooseArenaLeader(leader)), seen: 0);
      expect(run.leaderId, leader);
      final card = engine.offerIn(run)!.cards.first.id;
      final picked = engine.take(run, sent(PickArenaCard(card)), seen: 0);
      expect(picked.deck, engine.pick(run, card).deck);
      final next = engine.offerIn(picked)!.cards.first.id;
      expect(engine.take(picked, PickArenaCard(next), seen: 0), same(picked));

      run = finish(drafted(picked), hasWon: false);
      final takes = engine
          .offerIn(run)!
          .cards
          .firstWhere((card) => engine.copiesOf(run, card.id) > 0)
          .id;
      final gives = run.deck.keys.firstWhere((id) => id != takes);
      final traded = engine.take(
        run,
        sent(TradeArenaCard(takes: takes, gives: gives)),
        seen: run.steps,
      );
      expect(traded.deck, engine.trade(run, takes: takes, gives: gives).deck);
      final skipped = engine.take(
        run,
        sent(const SkipArenaTrade()),
        seen: run.steps,
      );
      expect(skipped.trades, run.trades - 1);
      expect(skipped.deck, run.deck);
      // Whoever wants to stop means the run, not an offer.
      expect(
        engine.take(run, sent(const RetireFromArena()), seen: 0).isOver,
        isTrue,
      );
    });

    test('that nobody knows is refused', () {
      expect(
        () => ArenaStep.fromJson(const {'kind': 'win'}),
        throwsArgumentError,
      );
    });
  });

  test('a drafted deck is legal in every match', () {
    for (final leader in engine.leaders) {
      final run = drafted(ArenaRun(seed: 3, leaderId: leader.id), index: 1);
      expect(
        validateDeck(engine.deckOf(run), catalog),
        isEmpty,
        reason: leader.id,
      );
    }
  });

  test('cards that are too few have no arena', () {
    final few = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'few',
        name: 'Few',
        version: '1',
        cards: catalog.packs.first.cards.take(5).toList(),
      ),
    );
    expect(ArenaEngine(few).leaders, isEmpty);
    expect(ArenaEngine(few).repaired(ArenaRun(seed: 1)), isNull);
  });
}
