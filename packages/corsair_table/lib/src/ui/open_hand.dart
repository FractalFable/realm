import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_preview.dart';
import 'card_tile.dart';
import 'hand_row.dart';
import 'table_dialogs.dart';
import 'table_effects.dart';
import 'table_zones.dart';

/// The hand of [seat], for somebody who only watches.
class const OpenHand({
  required final ProjectedGameState state,

  /// Whose hand it is. The viewer can see it.
  required final PlayerSeat seat,

  /// The name of that player, or `null` for the one who watches.
  required final String? handle,
  required final CardCatalog catalog,
  required final TableMetrics metrics,
  super.key,
}) extends StatelessWidget {
  /// How high it is with cards as large as [metrics] say.
  static double heightFor(TableMetrics metrics) => metrics.handCardHeight + 8;

  @override
  Widget build(BuildContext context) {
    final hand = state.boardOf(seat).visibleHand ?? const <CardInstance>[];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: handle == null ? 'Your hand' : 'Hand of $handle',
      child: SizedBox(
        height: heightFor(metrics),
        child: hand.isEmpty
            ? Center(child: Text('Hand is empty', style: context.texts.small))
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: HandRow(
                  ids: [for (final card in hand) card.instanceId],
                  cardWidth: metrics.handCardWidth,
                  open: null,
                  isUp: (_) => false,
                  front: null,
                  isCarrying: false,
                  staysOpen: false,
                  onSlide: (_) {},
                  cardBuilder: (id) => _card(
                    context,
                    hand.firstWhere((card) => card.instanceId == id),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _card(BuildContext context, CardInstance card) {
    final definition = catalog.require(card.cardId);
    final words = catalog.words;
    final cost = state.playCost(seat, card, catalog);
    void inspect() => unawaited(
      showCardInspectorDialog(
        context,
        definition: definition,
        words: words,
        instance: card,
        effectiveCost: cost,
      ),
    );
    return PreviewOnHover(
      card: PreviewedCard(definition: definition, words: words, cost: cost),
      child: EffectAnchor(
        place: .card(card.instanceId),
        child: BoardCardTile(
          key: ValueKey('corsair_open_hand_${card.instanceId}'),
          definition: definition,
          words: words,
          instance: card,
          effectiveCost: cost,
          counter: state.counterOf(card, catalog),
          width: metrics.handCardWidth,
          onTap: inspect,
          onInspect: inspect,
        ),
      ),
    );
  }
}
