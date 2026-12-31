import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// Draws the picture of a card, or [fallback] while there is none to show.
/// [alignment] is the part that shows where the place is not as high as a card.
///
/// The app gives one to the deck builder, because this package cannot see the
/// catalog's widgets.
typedef DeckArtBuilder = Widget Function(
  BuildContext context,
  CardDefinition card,
  Widget fallback,
  Alignment alignment,
);

/// The width of a card divided by its height.
const double deckCardShape = 480 / 670;

/// The corners of a card.
final BorderRadius deckCardCorners = .circular(8);

/// What a screen reader says for [card].
String deckCardSummary(CardDefinition card, GameWords words) => [
  card.nameWithId,
  words.cardType(card.type),
  if (card.life case final life?) '${words.life} $life',
  if (card.cost case final cost?) 'Cost $cost',
  if (card.power case final power?) 'Power $power',
  if (card.counter > 0) '${words.counter} +${card.counter}',
].join(', ');

/// All of [card] in the shape of a card: its picture, or else what is printed
/// on it as text.
class DeckCardFace extends StatelessWidget {
  /// Creates the face of [card].
  const DeckCardFace({
    required this.card,
    required this.art,
    required this.words,
    super.key,
    this.isSmall = false,
    this.keyPrefix = 'corsair_decks_face',
  });

  /// The card to show.
  final CardDefinition card;

  /// Draws the picture.
  final DeckArtBuilder? art;

  /// What the game calls its parts.
  final GameWords words;

  /// Whether there is only room for the most important text.
  final bool isSmall;

  /// The start of the keys.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final drawn = CardAsText(
      card: card,
      words: words,
      isSmall: isSmall,
      keyPrefix: keyPrefix,
    );
    return AspectRatio(
      aspectRatio: deckCardShape,
      child: ClipRRect(
        borderRadius: deckCardCorners,
        child: art?.call(context, card, drawn, .topCenter) ?? drawn,
      ),
    );
  }
}
