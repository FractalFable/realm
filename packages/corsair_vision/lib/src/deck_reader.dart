import 'package:meta/meta.dart';

import 'card_finder.dart';
import 'card_print.dart';
import 'code_finder.dart';
import 'copies_reader.dart';
import 'line_finder.dart';
import 'line_reader.dart';
import 'list_reader.dart';
import 'raster.dart';

/// What the reader has to know about a card to find it in a picture.
@immutable
class const ReadableCard({
  required final String id,
  required final String name,

  /// Whether a deck has only one of it, beside its other cards.
  required final bool isLeader,

  /// The single digits that are printed on it, such as its cost.
  final Set<int> digits = const {},
});

/// A card that was read from a picture.
@immutable
class const ReadCard({
  /// The card, or the one that is most like it.
  required final String cardId,
  required final int copies,

  /// Whether it is this card, or a person should have a look.
  required final bool isCardSure,

  /// Whether the picture says how many copies there are.
  required final bool areCopiesSure,

  /// Where it is in the picture.
  required final Area area,

  /// Other cards that it may be, the most likely one first.
  final List<String> others = const [],
}) {
  /// Decodes what [toJson] wrote.
  factory ReadCard.fromJson(Map<String, Object?> json) => ReadCard(
    cardId: json['cardId']! as String,
    copies: json['copies']! as int,
    isCardSure: json['isCardSure']! as bool,
    areCopiesSure: json['areCopiesSure']! as bool,
    area: switch (json['area']! as List) {
      [final num left, final num top, final num width, final num height] =>
        Area(
          left.toDouble(),
          top.toDouble(),
          width.toDouble(),
          height.toDouble(),
        ),
      _ => throw const FormatException('This is no area.'),
    },
    others: (json['others']! as List).cast(),
  );

  Map<String, Object?> toJson() => {
    'cardId': cardId,
    'copies': copies,
    'isCardSure': isCardSure,
    'areCopiesSure': areCopiesSure,
    'area': [area.left, area.top, area.width, area.height],
    'others': others,
  };
}

typedef _Found = ({Area area, List<PrintMatch> looksLike, bool isSure});

/// Reads the deck in a picture: a grid of cards or a list.
class DeckReader({
  required final List<ReadableCard> _cards,
  final CardPrints? _prints,

  /// How many cards the deck has without its Leader. Without it, only a clear
  /// number in the picture makes the number of copies sure.
  final int? _deckSize,
  final int _mostCopies = 4,
}) {
  /// A picture is made smaller than this before it is read.
  static const longestSide = 2000;

  /// Looks for a digit alone at no more places than this in a list, because
  /// that is slow and a noisy picture has hundreds.
  static const _mostSingle = 150;

  late final Map<String, ReadableCard> _byId = {
    for (final card in _cards) card.id: card,
  };

  /// The cards in [picture], in the order in which they stand there.
  List<ReadCard> read(Raster picture) {
    final small = picture.within(longestSide);
    final cards = switch (_prints) {
      final prints? => _fromPictures(small, prints),
      null => const <ReadCard>[],
    };
    // A list may show a few pictures, too.
    if (cards.where((card) => card.isCardSure).length >= 5) return cards;
    final listed = _fromList(small);
    return listed.length > cards.length ? listed : cards;
  }

  static final _word = RegExp('[A-Z]{3}');
  static final _number = RegExp(r'^[X×]? ?\d ?[X×]?$');

  List<ReadCard> _fromList(Raster withRules) {
    final picture = withRules.withoutRules();
    final reader = LineReader(picture);
    final copies = CopiesReader(picture);
    var single = 0;
    TextLine read(Area area) {
      final line = reader.read(area);
      // A single digit is too little for the reader of lines, which knows letters.
      final isClear =
          line.text.length > 4 ||
          _word.hasMatch(line.text) ||
          line.certainty > 0.97 && _number.hasMatch(line.text);
      if (area.width < area.height * 3 && !isClear && single++ < _mostSingle) {
        if (copies.digitAlone(area) case (final digit, final chance)) {
          return (text: '$digit', certainty: chance, area: area);
        }
      }
      return line;
    }

    final lines = [for (final area in LineFinder(picture).find()) read(area)];
    final listed = ListReader([
      for (final card in _cards) (id: card.id, name: card.name),
    ]).read(lines);
    return [
      for (final card in listed)
        ReadCard(
          cardId: card.cardId,
          copies: card.copies,
          isCardSure: card.isSure,
          areCopiesSure: card.areCopiesSure || _byId[card.cardId]!.isLeader,
          area: card.area,
          others: card.others,
        ),
    ];
  }

  List<ReadCard> _fromPictures(Raster picture, CardPrints prints) {
    final codes = CodeFinder(picture).find();
    bool isNoCard(FoundCard card) => isClear(card.looksLike)
        ? card.looksLike.first.cardId == energyPrint
        : codes.any((code) => code.sharedWith(card.area) > 0.1);
    final found = [
      for (final (:area, :looksLike) in CardFinder(prints).find(picture))
        if (!isNoCard((area: area, looksLike: looksLike)))
          if ([
                for (final match in looksLike)
                  if (_byId.containsKey(match.cardId)) match,
              ]
              case final known when known.isNotEmpty)
            (
              area: area,
              looksLike: known,
              // One that is not known here may be more like it.
              isSure:
                  isClear(looksLike) &&
                  looksLike.first.cardId == known.first.cardId,
            ),
    ];
    bool isLeader(_Found card) =>
        card.isSure && _byId[card.looksLike.first.cardId]!.isLeader;
    final others = [
      for (final card in found)
        if (!isLeader(card)) card,
    ];
    final (copies, areSure) = _copiesOf(others, picture);
    final read = <String, ReadCard>{};
    var next = 0;
    for (final (index, card) in found.indexed) {
      final isSure = card.isSure;
      final id = card.looksLike.first.cardId;
      final at = isLeader(card) ? null : next++;
      if (at != null && copies[at] == 0) continue;
      // Cards that nobody knows may differ, also if they look like the same one.
      final key = isSure ? id : '$id $index';
      final before = read[key];
      read[key] = ReadCard(
        cardId: id,
        copies: at == null ? 1 : copies[at] + (before?.copies ?? 0),
        isCardSure: isSure,
        areCopiesSure:
            at == null || areSure[at] && (before?.areCopiesSure ?? true),
        area: before?.area ?? card.area,
        others: [for (final match in card.looksLike.skip(1)) match.cardId],
      );
    }
    return [...read.values];
  }

  /// How often the deck has each of [cards], and where that is sure. None of
  /// those that are no card after all, such as a sign of the website.
  (List<int>, List<bool>) _copiesOf(List<_Found> cards, Raster picture) {
    final reader = CopiesReader(picture);
    int sum(List<int> copies) => copies.fold(0, (sum, one) => sum + one);
    (List<int>, List<bool>) sureIfWhole(List<int> copies) {
      final isWhole = sum(copies) == _deckSize;
      return (copies, List.filled(copies.length, isWhole));
    }

    // Each copy may be there as a card of its own.
    if (cards.length == _deckSize) {
      return sureIfWhole([for (final _ in cards) 1]);
    }
    final areas = [for (final card in cards) card.area];
    final stacks = reader.stacksOf(areas, most: _mostCopies);
    if (sum(stacks) == _deckSize) return sureIfWhole(stacks);
    final digits = reader.read(
      areas,
      most: _mostCopies,
      deckSize: _deckSize,
      areCards: [for (final card in cards) card.isSure],
      printed: [
        for (final card in cards) _byId[card.looksLike.first.cardId]!.digits,
      ],
    );
    final areDigitsWhole =
        digits.fold(0, (sum, digit) => sum + (digit?.copies ?? 0)) ==
            _deckSize &&
        digits.indexed.every(
          (digit) => digit.$2 != null || !cards[digit.$1].isSure,
        );
    final stacked = stacks.where((copies) => copies > 1).length;
    // The cards of a stack show their own digits, such as the cost.
    if (!areDigitsWhole && stacked > cards.length / 2) {
      return sureIfWhole(stacks);
    }
    if (areDigitsWhole) {
      return (
        [for (final digit in digits) digit?.copies ?? 0],
        [for (final digit in digits) digit?.isSure ?? false],
      );
    }
    if (digits.any((digit) => digit != null)) {
      return (
        [for (final digit in digits) digit?.copies ?? 1],
        [for (final digit in digits) digit?.isSure ?? false],
      );
    }
    return sureIfWhole(stacks);
  }
}
