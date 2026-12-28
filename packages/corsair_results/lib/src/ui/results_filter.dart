import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Which matches count.
typedef ResultFilter = ({
  /// Tells it apart from the others, also in tests.
  String name,
  String label,
  bool Function(PlayedResult result) fits,
});

/// Counts every match.
final ResultFilter everyMatch = (
  name: 'all',
  label: 'All matches',
  fits: (_) => true,
);

/// The filters that make a difference for [results], after [everyMatch].
List<ResultFilter> filtersFor(List<PlayedResult> results) {
  final difficulties = {
    for (final result in results)
      if (result.isAgainstBot) ?result.difficulty,
  };
  final filters = <ResultFilter>[
    (
      name: 'people',
      label: 'Against people',
      fits: (result) => !result.isAgainstBot,
    ),
    (
      name: 'ranked',
      label: 'Ranked matches',
      fits: (result) => result.mode == 'ranked',
    ),
    (
      name: 'bot',
      label: 'Against the bot',
      fits: (result) => result.isAgainstBot,
    ),
    // One alone says the same as the bot.
    if (difficulties.length > 1)
      for (final level in BotDifficulty.values)
        (
          name: 'bot_${level.name}',
          label: 'Bot: ${_levelLabel(level)}',
          fits: (result) =>
              result.isAgainstBot && result.difficulty == level.name,
        ),
  ];
  return [
    everyMatch,
    for (final filter in filters)
      if (results.where(filter.fits).length case final count
          when count > 0 && count < results.length)
        filter,
  ];
}

String _levelLabel(BotDifficulty level) => switch (level) {
  .novice => 'Novice',
  .standard => 'Standard',
  .tactical => 'Tactical',
  .planning => 'Planning',
};

/// Lets the player choose one of [filters].
class ResultFilterChip extends StatelessWidget {
  /// Creates the control.
  const ResultFilterChip({
    required this.filters,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final List<ResultFilter> filters;
  final ResultFilter selected;
  final ValueChanged<ResultFilter> onChanged;

  static const _name = 'corsair_results_filter';

  Future<void> _choose(BuildContext context) async {
    final choice = await showRealmMenu<String>(
      context: context,
      selected: selected.name,
      options: [
        for (final filter in filters)
          RealmOption(
            key: ValueKey('${_name}_${filter.name}'),
            identifier: '${_name}_${filter.name}',
            value: filter.name,
            child: Text(filter.label),
          ),
      ],
    );
    if (choice != null && context.mounted) {
      onChanged(filters.firstWhere((filter) => filter.name == choice.value));
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: _name,
    child: RealmChip.action(
      key: const ValueKey(_name),
      onPressed: () => unawaited(_choose(context)),
      icon: const Icon(RealmIcons.chevronDown),
      child: Text(selected.label),
    ),
  );
}
