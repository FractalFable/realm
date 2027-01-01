import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_art.dart';
import 'card_preview.dart';
import 'card_tile.dart';
import 'table_dialogs.dart';

/// A small picture of [card] in a line of text, in place of its name. A tap
/// shows the whole card, because a finger has no pointer that rests on it.
///
/// Screen readers say the name, and whoever selects the text copies it.
class const LogPicture({required final PreviewedCard card, super.key})
    extends StatelessWidget {
  static const _width = 40.0;

  @override
  Widget build(BuildContext context) {
    final PreviewedCard(:definition, :words) = card;
    final name = definition.nameWithId;
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => unawaited(
          showCardInspectorDialog(
            context,
            definition: definition,
            words: words,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              width: _width,
              height: BoardCardTile.heightFor(_width),
              child: Stack(
                fit: .expand,
                children: [
                  // Only for the copy: the picture is on top of it.
                  FittedBox(child: Text(name)),
                  CardArt(
                    card: definition,
                    fallback: _WithoutPicture(card: card),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The drawn card with its number, because all drawn cards look alike.
class const _WithoutPicture({required final PreviewedCard card})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      fit: .expand,
      children: [
        CardFallbackArt(card: card.definition),
        Align(
          alignment: .bottomCenter,
          child: ColoredBox(
            color: colors.raised,
            child: SizedBox(
              width: double.infinity,
              height: 13,
              child: FittedBox(
                // The name below it is what people copy.
                child: SelectionContainer.disabled(
                  child: Text(
                    card.definition.printedId,
                    style: context.texts.small.copyWith(color: colors.ink),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
