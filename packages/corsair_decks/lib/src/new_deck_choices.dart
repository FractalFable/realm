import 'package:corsair_core/corsair_core.dart';

/// What a new deck can start as: the starter decks of [catalog], or, if it has
/// none, no cards and the first Leader of each color. Never empty.
List<StarterDeck> newDeckChoices(CardCatalog catalog) {
  final starters = [
    // It has the colors of two others, and is in the list of decks anyway.
    for (final starter in catalog.starterDecks)
      if (starter.id != ex02StarterDeckId) starter,
  ];
  if (starters.isNotEmpty) {
    return starters;
  }
  final leaders = catalog.search(type: .leader);
  StarterDeck empty(CardColor color, String leaderId) => StarterDeck(
    id: color.name,
    deck: DeckList(
      name:
          '${color.name[0].toUpperCase()}${color.name.substring(1)} '
          'Deck',
      leaderId: leaderId,
      mainDeck: const [],
    ),
  );
  final choices = [
    for (final color in CardColor.values)
      if (leaders.where((card) => card.colors.contains(color)).firstOrNull
          case final leader?)
        empty(color, leader.id),
  ];
  return choices.isNotEmpty
      ? choices
      : [empty(.red, buildStarterDeck(.red).leaderId)];
}
