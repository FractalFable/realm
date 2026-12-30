import 'dart:math';

import 'package:corsair_core/corsair_core.dart';

/// The Leader of [testEngine] that nobody has to beat first.
const openLeaderId = 'OPEN-1';

/// The built-in voyages, and one Leader for players that no opponent has.
VoyageEngine testEngine() {
  final catalog = buildDefaultCorsairCatalog();
  final given = VoyageEngine(catalog).content;
  return VoyageEngine(
    catalog,
    content: VoyageContent(
      cards: [
        ...given.cards,
        CardDefinition(
          id: openLeaderId,
          name: 'Free Captain',
          type: .leader,
          colors: const {.red},
          life: 6,
          power: 7000,
        ),
      ],
      upgrades: given.upgrades,
      treasures: given.treasures,
      opponents: given.opponents,
      encounters: given.encounters,
      seas: given.seas,
      starts: given.starts,
      places: given.places,
    ),
  );
}

/// Plays voyages by chance until there is a run at every kind of stop, and
/// returns one of each, by what the stop is.
Map<Type, VoyageRun> runsAtEveryStop(VoyageEngine engine) {
  final found = <Type, VoyageRun>{};
  final random = Random(3);
  for (var seed = 1; found.length < 8 && seed < 200; seed++) {
    var run = engine.start(
      seed: seed,
      leaderId: engine.startLeaders(seed).first.id,
    );
    while (true) {
      final stop = run.stop;
      // The later ones have more upgrades and treasures to show.
      if (run.wins >= 4 || !found.containsKey(stop.runtimeType)) {
        found[stop.runtimeType] = run;
      }
      if (stop is VoyageOver) {
        break;
      }
      run = step(engine, run, random);
    }
  }
  return found;
}

/// One possible step from where [run] is.
VoyageRun step(VoyageEngine engine, VoyageRun run, Random random) {
  final stop = run.stop;
  switch (stop) {
    case OnMap():
      final open = engine.mapOf(run).nextFrom(run.row + 1, run.column);
      return engine.sail(run, open[random.nextInt(open.length)]);
    case BeforeFight():
      return engine.finishFight(
        run,
        fightId: engine.fightIdOf(run)!,
        hasWon: random.nextInt(8) > 0,
        lifeLeft: 2,
      );
    case AtReward(:final cards, :final treasures):
      if (cards.isNotEmpty && random.nextBool()) {
        return engine.takeCard(run, cards.first);
      }
      return treasures.isNotEmpty
          ? engine.takeTreasure(run, treasures.first)
          : engine.leave(run);
    case AtHarbor() || AtMarket():
      final id = run.deck.keys.elementAt(random.nextInt(run.deck.length));
      final upgrades = engine.upgradesFor(run, id);
      final next = upgrades.isEmpty
          ? run
          : engine.upgradeCard(run, id, upgrades.first.id);
      return identical(next, run) ? engine.leave(run) : next;
    case AtEncounter(:final id):
      final next = engine.choose(run, 0);
      return identical(next, run)
          ? engine.choose(run, engine.encounter(id).choices.length - 1)
          : next;
    case AfterEncounter():
      return engine.leave(run);
    case VoyageOver():
      return run;
  }
}

/// [run] with a card that the deck can do without.
VoyageRun withRemovable(VoyageEngine engine, VoyageRun run) =>
    run.copyWith(deck: {...run.deck, engine.content.cards.first.id: 6});

/// The buttons that lead to each page and dialog about the deck of [run], which
/// is at a harbor.
List<List<String>> pagesForDeck(VoyageEngine engine, VoyageRun run) {
  final upgraded = run.deck.keys.firstWhere(
    (id) => engine.upgradesFor(run, id).isNotEmpty,
  );
  final removed = run.deck.keys.firstWhere((id) => engine.canRemove(run, id));
  return [
    ['corsair_voyage_new'],
    ['corsair_voyage_deck'],
    ['corsair_voyage_upgrade', 'corsair_voyage_pick_$upgraded'],
    ['corsair_voyage_remove', 'corsair_voyage_pick_$removed'],
  ];
}

/// A run that has just beaten the boss of [sea] on [level], and with the last
/// one the whole voyage.
VoyageRun beatenBoss(VoyageEngine engine, {int sea = 3, int level = 1}) {
  final run = engine
      .start(seed: 5, leaderId: engine.startLeaders(5).first.id, level: level)
      .movedTo(
        sea: sea,
        row: VoyageMap.length - 1,
        column: 0,
        stop: const BeforeFight(),
      );
  return engine.finishFight(
    run,
    fightId: engine.fightIdOf(run)!,
    hasWon: true,
    lifeLeft: 1,
  );
}

/// What a player has reached who has seen a lot.
VoyageProgress muchProgress(VoyageEngine engine) => VoyageProgress(
  won: 8,
  leaders: {
    for (final card in engine.content.cards)
      if (card.type == .leader && card.id != openLeaderId) card.id,
  },
);
