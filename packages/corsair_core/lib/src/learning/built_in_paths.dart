import '../card_catalog.dart';
import '../deck.dart';
import '../starter_pack.dart';
import 'learning_path.dart';

/// How to learn with the cards of [catalog]: the paths of its packs, or the
/// built-in ones if no pack brings any.
List<LearningPath> learningPathsOf(CardCatalog catalog) =>
    catalog.manifest.learning.isEmpty
    ? buildLearningPaths()
    : catalog.manifest.learning;

/// The pack that [learningPathsOf] takes the paths from, or `null` for the
/// built-in ones. Two packs can both call a path `red`, so progress is kept for
/// each on its own.
String? learningPackOf(CardCatalog catalog) =>
    catalog.packs.where((pack) => pack.learning.isNotEmpty).firstOrNull?.packId;

/// A path for each color, which grows its starter deck and then improves it
/// with the second built-in pack.
///
/// The upgrades and rivals come from bot matches: each upgrade makes the deck
/// better or at least not worse, and each step can be won.
List<LearningPath> buildLearningPaths() => [
  _path(
    .red,
    'Attack early and hit hard.',
    const ['purple', 'black', 'yellow', 'green'],
    [
      _trade('EX02-003', 'EX01-009'),
      _trade('EX02-016', 'EX01-003'),
      _trade('EX02-017', 'EX01-011'),
      _trade('EX02-011', 'EX01-013'),
    ],
  ),
  _path(
    .green,
    'Tire out the other side, then attack it.',
    const ['black', 'red'],
    [_trade('EX02-036', 'EX01-024'), _trade('EX02-035', 'EX01-023')],
  ),
  _path(
    .blue,
    'Draw many cards and send Characters away.',
    const ['red', 'yellow', 'purple'],
    [
      _trade('EX02-015', 'EX01-037'),
      _trade('EX02-008', 'EX01-039'),
      _trade('EX02-010', 'EX01-040'),
    ],
  ),
  _path(
    .purple,
    'Gather Energy fast for big Characters.',
    const ['red'],
    [_trade('EX02-037', 'EX01-051')],
  ),
  _path(
    .black,
    'Make Characters cheap, then knock them out.',
    const ['green', 'red', 'yellow', 'purple'],
    [
      _trade('EX02-023', 'EX01-060'),
      _trade('EX02-025', 'EX01-068'),
      _trade('EX02-034', 'EX01-066'),
      _trade('EX02-027', 'EX01-061'),
    ],
  ),
  _path(
    .yellow,
    'Play with your own Life and turn hits into gifts.',
    const ['black', 'purple', 'red'],
    [
      _trade('EX02-022', 'EX01-079'),
      _trade('EX02-024', 'EX01-080'),
      _trade('EX02-026', 'EX01-083'),
    ],
  ),
];

LearningPath _path(
  CardColor color,
  String summary,
  List<String> rivals,
  List<LearningUpgrade> upgrades,
) => LearningPath(
  id: color.name,
  deck: buildStarterDeck(color),
  summary: summary,
  upgrades: upgrades,
  rivals: rivals,
);

/// Four copies of [cardId] for four of [replaced].
LearningUpgrade _trade(String cardId, String replaced) => LearningUpgrade(
  cards: [DeckEntry(cardId: cardId, count: 4)],
  replaces: [DeckEntry(cardId: replaced, count: 4)],
);
