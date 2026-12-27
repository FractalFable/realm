import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../solo_bot.dart';
import 'deck_improver.dart';
import 'match_simulation.dart';
import 'meta_simulator.dart';
import 'pair_player.dart';

/// Where a [MetaEvolution] stands.
@immutable
class MetaEvolutionProgress {
  MetaEvolutionProgress({
    required this.cycle,
    required this.deck,
    required List<MetaDeck> decks,
    required this.improvement,
  }) : decks = List.unmodifiable(decks);

  /// Current cycle, from 1.
  final int cycle;

  /// Position in [decks] of the deck that improves.
  final int deck;

  /// All decks as they are now.
  final List<MetaDeck> decks;

  final ImproverProgress improvement;
}

/// Lets all decks of a meta improve in turn, each against what the others have
/// become. Each cycle gives every deck one turn.
///
/// The deck's own list from before its turn stays among its opponents, with its
/// weight, because a popular deck often meets itself.
///
/// Run a [MetaSimulator] on the last decks to see how they do against each
/// other.
class MetaEvolution {
  /// Throws [ArgumentError] if a deck of [meta] is not legal.
  MetaEvolution({
    required this.catalog,
    required List<MetaDeck> meta,
    this.format,
    this.cycles = 2,
    this.effort = const ImproverEffort(),
    this.difficulty = .tactical,
    this.seed = 1,
  }) : meta = List.unmodifiable(meta) {
    checkMetaDecks(meta, catalog, format: format);
  }

  final CardCatalog catalog;
  final List<MetaDeck> meta;
  final GameFormat? format;
  final int cycles;
  final ImproverEffort effort;
  final BotDifficulty difficulty;
  final int seed;

  /// Gives news after every pair of matches, like [DeckImprover.run].
  Stream<MetaEvolutionProgress> run({PairPlayer? player}) async* {
    final decks = List.of(meta);
    for (var cycle = 1; cycle <= cycles; cycle++) {
      for (var i = 0; i < decks.length; i++) {
        final improver = DeckImprover(
          catalog: catalog,
          meta: decks,
          format: format,
          effort: effort,
          difficulty: difficulty,
          seed: simulationSeed(seed, cycle * decks.length + i),
        );
        await for (final improvement in improver.run(
          decks[i].deck,
          player: player,
        )) {
          if (improvement is ImproverDone) {
            decks[i] = MetaDeck(
              deck: improvement.deck,
              weight: decks[i].weight,
            );
          }
          yield MetaEvolutionProgress(
            cycle: cycle,
            deck: i,
            decks: decks,
            improvement: improvement,
          );
        }
      }
    }
  }
}
