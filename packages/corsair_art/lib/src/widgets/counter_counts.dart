import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../deck_highlight.dart';

/// How many cards a deck has with each counter, also with none. Inside of a
/// [DeckHighlighter], each number shows its cards.
class const CounterCounts({
  /// The start of the keys.
  required final String name,

  /// How many cards have each counter.
  required final Map<int, int> cards,

  /// What the game calls it.
  required final String word,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    // The usual ones, also if the deck has none of them yet.
    final counts = {0: 0, 1000: 0, 2000: 0, ...cards};
    return Row(
      spacing: 6,
      children: [
        for (final counter in counts.keys.toList()..sort())
          Expanded(
            child: HighlightSource(
              highlight: CounterHighlight(counter),
              child: Semantics(
                container: true,
                label:
                    '${counted(counts[counter]!, 'card')} with '
                    '${counter == 0 ? 'no $word' : '$word +$counter'}',
                excludeSemantics: true,
                child: Container(
                  key: ValueKey('${name}_$counter'),
                  padding: const .all(4),
                  decoration: BoxDecoration(
                    color: colors.sunken,
                    borderRadius: .circular(4),
                  ),
                  child: Column(
                    children: [
                      Text('${counts[counter]}', style: texts.label),
                      Text(
                        counter == 0 ? 'No $word' : '$word +$counter',
                        textAlign: .center,
                        style: texts.tiny,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
