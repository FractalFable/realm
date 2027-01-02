import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../card_sort.dart';

/// Sorts the own hand. It stays on, so it also says how the hand is sorted.
class const HandSortButton({
  required final CardSort sort,
  required final GameWords words,
  required final ValueChanged<CardSort> onSort,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const icon = Icon(RealmIcons.arrowsDownUp);
    final options = [
      for (final sort in CardSort.values)
        RealmOption(
          key: ValueKey('corsair_hand_sort_${sort.name}'),
          identifier: 'corsair_hand_sort_${sort.name}',
          value: sort,
          child: Text(sort.labelIn(words, unsorted: 'As drawn')),
        ),
    ];
    return Semantics(
      identifier: 'corsair_hand_sort',
      child: sort == .none
          ? RealmMenuButton<CardSort>(
              key: const ValueKey('corsair_hand_sort'),
              tooltip: 'Sort hand',
              icon: icon,
              selected: sort,
              onSelected: onSort,
              options: options,
            )
          : RealmMenuButton<CardSort>.text(
              key: const ValueKey('corsair_hand_sort'),
              icon: icon,
              selected: sort,
              onSelected: onSort,
              options: options,
              child: Text(
                sort.labelIn(words, unsorted: ''),
                semanticsLabel:
                    'Hand sorted by ${sort.labelIn(words, unsorted: '')}',
              ),
            ),
    );
  }
}
