import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_preview.dart';

/// Finds the cards that the texts of a log name.
class LogCards({
  required final CardCatalog catalog,

  /// The match, which tells the cards apart that a voyage has changed: their
  /// names are the same.
  final ProjectedGameState? match,
}) {
  static final _changed = Expando<Map<String, List<CardDefinition>>>();

  late final List<CardInstance> _seen = [
    if (match case final match?)
      for (final board in [match.p1, match.p2]) ...[
        board.leader,
        ...board.characters,
        ?board.stage,
        ...board.trash,
        ...?board.visibleHand,
      ],
  ];

  /// The card with the number [id] whose name is at the end of [before], as
  /// [entry] tells about it.
  CardDefinition? find(String id, String before, GameLogEntry entry) {
    final changed = _changed[catalog] ??= _changedIn(catalog);
    final fitting = [
      for (final card in [?catalog[id], ...?changed[id]])
        if (before.endsWith('${card.name} ')) card,
    ];
    if (fitting.length < 2) return fitting.firstOrNull;
    final about = {?entry.sourceInstanceId, ...entry.targetInstanceIds};
    for (final cards in [
      _seen.where((card) => about.contains(card.instanceId)),
      _seen,
    ]) {
      final ids = {for (final card in cards) card.cardId};
      for (final card in fitting) {
        if (ids.contains(card.id)) return card;
      }
    }
    return fitting.first;
  }

  static Map<String, List<CardDefinition>> _changedIn(CardCatalog catalog) {
    final changed = <String, List<CardDefinition>>{};
    for (final card in catalog.byId.values) {
      if (card.id != card.printedId) {
        (changed[card.printedId] ??= []).add(card);
      }
    }
    return changed;
  }
}

/// What [entry] says, with a look for each kind of word: players have the color
/// of their side, cards are bold and get large below the mouse pointer, numbers
/// are bold, and `[Keywords]` are signs as on a card.
class const LogText({
  required final GameLogEntry entry,

  /// The text of [entry], from [GameLogEntry.partsFor].
  required final List<({String text, PlayerSeat? player})> parts,
  required final GameWords words,

  /// Whose color is that of the reader.
  required final PlayerSeat near,

  /// Without them, no card is found.
  required final LogCards? cards,

  /// See [TextWithCards.iconRoom].
  final double iconRoom = 0,

  /// Whether cards are small pictures instead of names. Players keep their
  /// names, also one that is called after a card.
  final bool showsPictures = false,
  super.key,
}) extends StatelessWidget {
  static final _cardNumber = RegExp(r'\(([^()\s,]+)(?:, (-?\d+))?\)');
  static final _special = RegExp(r'\[([^\]]+)\]|[+-]?\d+');

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const bold = TextStyle(fontWeight: .w700);
    final soft = TextStyle(color: colors.inkSoft);
    final shown = <TextPart>[];

    void plain(String text, TextStyle? style) {
      if (text.isNotEmpty) shown.add((text: text, style: style, card: null));
    }

    void special(String text) {
      var from = 0;
      for (final match in _special.allMatches(text)) {
        final label = match[1];
        final sign = label == null ? null : EffectSign.of(label, words);
        if (label != null && sign == null) continue;
        plain(text.substring(from, match.start), null);
        from = match.end;
        if (sign == null) {
          plain(match[0]!, bold);
          continue;
        }
        // The brackets stay for whoever copies the text.
        final onSign = bold.copyWith(backgroundColor: sign.background);
        plain('[', onSign.copyWith(color: sign.background));
        plain(label!, onSign.copyWith(color: sign.foreground));
        plain(']', onSign.copyWith(color: sign.background));
      }
      plain(text.substring(from), null);
    }

    for (final (:text, :player) in parts) {
      final side = player == null
          ? null
          : bold.copyWith(color: player == near ? colors.leaf : colors.ember);
      void between(String text) =>
          side == null ? special(text) : plain(text, side);
      var from = 0;
      for (final match in _cardNumber.allMatches(text)) {
        final before = text.substring(from, match.start);
        var found = cards?.find(match[1]!, before, entry);
        var name = found?.name;
        if (player != null && before.length > 1 && before.endsWith(' ')) {
          // A bot is called after its deck: all of that is its name.
          found ??= cards?.catalog[match[1]!];
          name = before.substring(0, before.length - 1);
        }
        if (found == null || name == null) continue;
        between(before.substring(0, before.length - name.length - 1));
        final isPicture = showsPictures && player == null;
        final card = NamedCard(
          PreviewedCard(definition: found, words: words),
          isPicture: isPicture,
        );
        from = match.end;
        if (isPicture) {
          shown.add((text: found.nameWithId, style: null, card: card));
          if (match[2] case final power?) plain(' $power', bold);
          continue;
        }
        shown
          ..add((
            text: name,
            style: side ?? bold.copyWith(color: colors.brand),
            card: card,
          ))
          ..add((text: ' (${match[1]}', style: soft, card: card));
        if (match[2] case final power?) {
          shown
            ..add((text: ', ', style: soft, card: card))
            ..add((text: power, style: bold, card: card));
        }
        shown.add((text: ')', style: soft, card: card));
      }
      between(text.substring(from));
    }
    return TextWithCards(
      parts: shown,
      iconRoom: iconRoom,
      style: context.texts.body.copyWith(height: 1.4),
    );
  }
}
