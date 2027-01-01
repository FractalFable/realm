import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Shows the cards of [catalog] large where a screen only names them, as on the
/// table.
class const AppCardInspector(final CardCatalog catalog)
    implements CardInspector {
  @override
  Widget page(Widget page) => CardArtScope(
    builder: (_, card, fallback) =>
        CorsairCardArt(card: card, catalog: catalog, fallback: fallback),
    child: CardPreviewHost(child: page),
  );

  @override
  Widget card(CardDefinition card, Widget child, {required bool opens}) =>
      PreviewOnHover(
        card: PreviewedCard(definition: card, words: catalog.words),
        child: opens ? _Opens(card, catalog: catalog, child: child) : child,
      );

  @override
  Widget text(List<CardTextPart> parts, TextStyle style) =>
      _Sentence(parts, words: catalog.words, style: style);
}

/// Shows all of [card] on a tap. Unlike on a button, a drag still selects the
/// text in [child]. A double click opens the card, too.
class const _Opens(
  final CardDefinition card, {
  required final CardCatalog catalog,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: .opaque,
          onTap: () => unawaited(
            CardDetailSheet.show(context, card: card, catalog: catalog),
          ),
          child: child,
        ),
      ),
    ),
  );
}

/// Keeps its names while the screen around it changes, such as during a search.
/// With new ones, the large card would go away and come back each time.
class const _Sentence(
  final List<CardTextPart> parts, {
  required final GameWords words,
  required final TextStyle style,
}) extends StatefulWidget {
  @override
  State<_Sentence> createState() => _SentenceState();
}

class _SentenceState extends State<_Sentence> {
  late Widget _text = _build();

  Widget _build() => TextWithCards(
    style: widget.style,
    parts: [
      for (final (:text, :card) in widget.parts)
        (
          text: text,
          style: null,
          card: card == null
              ? null
              : NamedCard(PreviewedCard(definition: card, words: widget.words)),
        ),
    ],
  );

  @override
  void didUpdateWidget(_Sentence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(widget.parts, oldWidget.parts) ||
        widget.style != oldWidget.style ||
        widget.words != oldWidget.words) {
      _text = _build();
    }
  }

  @override
  Widget build(BuildContext context) => _text;
}
