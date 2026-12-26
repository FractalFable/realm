import '../card_catalog.dart';
import '../deck.dart';
import '../starter_pack.dart';
import 'learning_path.dart';

/// A path for each color, which grows its starter deck and then improves it
/// with the second built-in pack.
List<LearningPath> buildLearningPaths() => [
  _path(.red, 'Attack early and hit hard.', [
    _trade('EX02-003', 'EX01-009'),
    _trade('EX02-016', 'EX01-003'),
    _trade('EX02-017', 'EX01-013'),
    _trade('EX02-011', 'EX01-006'),
  ]),
  _path(.green, 'Tire out the other side, then attack it.', [
    _trade('EX02-035', 'EX01-024'),
    _trade('EX02-036', 'EX01-025'),
    _trade('EX02-039', 'EX01-023'),
  ]),
  _path(.blue, 'Draw many cards and send Characters away.', [
    _trade('EX02-012', 'EX01-038'),
    _trade('EX02-008', 'EX01-039'),
    _trade('EX02-004', 'EX01-037'),
    _trade('EX02-010', 'EX01-040'),
  ]),
  _path(.purple, 'Gather Energy fast for big Characters.', [
    _trade('EX02-037', 'EX01-052'),
    _trade('EX02-038', 'EX01-054'),
    _trade('EX02-040', 'EX01-051'),
  ]),
  _path(.black, 'Make Characters cheap, then knock them out.', [
    _trade('EX02-023', 'EX01-060'),
    _trade('EX02-029', 'EX01-067'),
    _trade('EX02-025', 'EX01-068'),
    _trade('EX02-027', 'EX01-061'),
  ]),
  _path(.yellow, 'Play with your own Life and turn hits into gifts.', [
    _trade('EX02-020', 'EX01-079'),
    _trade('EX02-028', 'EX01-080'),
    _trade('EX02-024', 'EX01-081'),
    _trade('EX02-026', 'EX01-082'),
  ]),
];

LearningPath _path(
  CardColor color,
  String summary,
  List<LearningUpgrade> upgrades,
) => LearningPath(
  id: color.name,
  deck: buildStarterDeck(color),
  summary: summary,
  upgrades: upgrades,
);

/// Four copies of [cardId] for four of [replaced].
LearningUpgrade _trade(String cardId, String replaced) => LearningUpgrade(
  cards: [DeckEntry(cardId: cardId, count: 4)],
  replaces: [DeckEntry(cardId: replaced, count: 4)],
);
