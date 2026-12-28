import 'package:corsair_core/corsair_core.dart';

/// Plays no real matches. A deck wins more often the more power its cards have,
/// so stronger cards are always an improvement.
class FakePairPlayer implements PairPlayer {
  FakePairPlayer(this._catalog, {this.fails = false});

  final CardCatalog _catalog;
  final bool fails;
  final List<MatchPair> played = [];
  bool isClosed = false;

  @override
  Stream<(int, MatchupRecord)> play(List<MatchPair> pairs) async* {
    for (final (i, pair) in pairs.indexed) {
      await Future<void>.delayed(Duration.zero);
      if (isClosed) {
        throw const PairPlayerClosed();
      }
      if (fails) {
        throw StateError('No bot can play this.');
      }
      played.add(pair);
      yield (i, _record(pair));
    }
  }

  MatchupRecord _record(MatchPair pair) {
    final power = pair.deck.mainDeck.fold(
      0,
      (sum, e) => sum + e.count * (_catalog.require(e.cardId).power ?? 0),
    );
    // From about 30% to 70% for the decks here.
    final chance = power ~/ pair.deck.mainDeckCount ~/ 80;
    final hasWon = pair.seed % 100 < chance;
    return hasWon
        ? const MatchupRecord(
            winsGoingFirst: 1,
            winsGoingSecond: 1,
            totalTurns: 20,
          )
        : const MatchupRecord(
            lossesGoingFirst: 1,
            lossesGoingSecond: 1,
            totalTurns: 20,
          );
  }

  @override
  void close() => isClosed = true;
}
