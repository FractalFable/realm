import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';

/// Lets the player choose one of the matches against the bot, or with both sides,
/// that this device has kept, or gives `null`. Only those that still go the way they went, with
/// the cards and rules of [cubit], can be chosen.
Future<MatchRecord?> showPlayedMatchesDialog(
  BuildContext context, {
  required TableCubit cubit,
}) => showRealmDialog<MatchRecord>(
  context: context,
  builder: (_) => _PlayedMatchesDialog(cubit: cubit),
);

class _PlayedMatchesDialog extends StatefulWidget {
  const _PlayedMatchesDialog({required this.cubit});

  final TableCubit cubit;

  @override
  State<_PlayedMatchesDialog> createState() => _PlayedMatchesDialogState();
}

class _PlayedMatchesDialogState extends State<_PlayedMatchesDialog> {
  final List<MatchRecord> _matches = [];

  /// How many finished matches would go another way now.
  int _changed = 0;
  bool _isLooking = true;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  /// Plays each match again, which takes a moment, so they come one by one.
  Future<void> _look() async {
    final TableCubit(:catalog, :matchLogIds) = widget.cubit;
    for (final id in matchLogIds.reversed) {
      // Lets the page draw.
      await Future<void>.delayed(Duration.zero);
      if (!mounted) {
        return;
      }
      final match = widget.cubit.loadMatchLog(id);
      if (match == null ||
          match.result == null ||
          // The other side did nothing in it.
          match.mode == TableMode.goldfish.name) {
        continue;
      }
      final isSame = _goesTheSame(match, catalog);
      setState(() => isSame ? _matches.add(match) : _changed++);
    }
    setState(() => _isLooking = false);
  }

  static bool _goesTheSame(MatchRecord match, CardCatalog catalog) {
    try {
      return match.goesTheSameWith(catalog);
      // An old match may do what the rules of now never expect. The others are
      // still there to choose.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return RealmDialog(
      key: const ValueKey('corsair_played_matches_dialog'),
      title: const Text('Review a Match'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Text('Your last solo matches on this device.', style: texts.small),
            for (final match in _matches)
              _MatchTile(
                match: match,
                catalog: widget.cubit.catalog,
                onPressed: () => Navigator.of(context).pop(match),
              ),
            if (_isLooking)
              const Center(
                child: Padding(
                  padding: .all(8),
                  child: SizedBox.square(dimension: 24, child: RealmSpinner()),
                ),
              )
            else if (_matches.isEmpty)
              const Text(
                'There is no finished solo match to review yet.',
                key: ValueKey('corsair_played_matches_empty'),
              ),
            if (!_isLooking && _changed > 0)
              Text(
                '${_changed == 1 ? '1 other match is' : '$_changed other '
                          'matches are'} not here, because the cards or rules '
                'have changed since, or because of the upgraded cards of a '
                'Voyage.',
                key: const ValueKey('corsair_played_matches_changed'),
                style: texts.small,
              ),
          ],
        ),
      ),
      actions: [
        RealmButton.quiet(
          key: const ValueKey('corsair_played_matches_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _MatchTile extends StatelessWidget {
  const _MatchTile({
    required this.match,
    required this.catalog,
    required this.onPressed,
  });

  final MatchRecord match;
  final CardCatalog catalog;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final MatchRecord(:record, :result!) = match;
    final outcome = switch (result.winner) {
      .p1 => 'Won',
      .p2 => 'Lost',
      null => 'Draw',
    };
    String leader(DeckList deck) => catalog.require(deck.leaderId).nameWithId;
    final began = DateTime.fromMillisecondsSinceEpoch(match.startedAt);
    String two(int number) => '$number'.padLeft(2, '0');
    final turns = result.turns == 1 ? '1 turn' : '${result.turns} turns';
    final hadBothSides = match.mode == TableMode.bothSides.name;
    return Semantics(
      identifier: 'corsair_played_match_${match.id}',
      child: RealmTile(
        key: ValueKey('corsair_played_match_${match.id}'),
        padding: const .symmetric(horizontal: 8),
        title: Text(
          hadBothSides
              ? 'Both sides: ${leader(record.p1Deck)} against '
                    '${leader(record.p2Deck)}'
              : '$outcome with ${leader(record.p1Deck)}',
        ),
        subtitle: Text(
          '${switch (result.winner) {
            _ when !hadBothSides => 'Against ${leader(record.p2Deck)}, ${match.p2Handle}',
            .p1 => '${match.p1Handle} won',
            .p2 => '${match.p2Handle} won',
            null => 'Draw',
          }}\n'
          '${began.englishMonthDay}, ${two(began.hour)}:${two(began.minute)}'
          ' · $turns',
        ),
        trailing: const Icon(RealmIcons.chevronRight),
        onPressed: onPressed,
      ),
    );
  }
}
