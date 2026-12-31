import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'solo_setup_dialog.dart';

/// The decks chosen in [showBothSidesSetupDialog].
@immutable
class const BothSidesSetupDraft({
  required final DeckList first,
  required final DeckList second,
}) {
  /// What the two sides are called at the table.
  (String, String) get names => soloSideNames(first, second);
}

/// Lets the player choose a deck for each side of a match in which they play
/// both. The first one begins with [initialDeck].
Future<BothSidesSetupDraft?> showBothSidesSetupDialog(
  BuildContext context, {
  required CardCatalog catalog,
  List<DeckList> ownDecks = const [],
  DeckList? initialDeck,
}) => showRealmDialog<BothSidesSetupDraft>(
  context: context,
  builder: (_) => _BothSidesSetupDialog(
    catalog: catalog,
    ownDecks: ownDecks,
    initialDeck: initialDeck,
  ),
);

class const _BothSidesSetupDialog({
  required final CardCatalog catalog,
  required final List<DeckList> ownDecks,
  required final DeckList? initialDeck,
}) extends StatefulWidget {
  @override
  State<_BothSidesSetupDialog> createState() => _BothSidesSetupDialogState();
}

class _BothSidesSetupDialogState extends State<_BothSidesSetupDialog> {
  late final List<DeckList> _decks = soloOpponentDecks(
    catalog: widget.catalog,
    ownDecks: widget.ownDecks,
  );

  /// `null` if there is no deck to play.
  late (DeckList, DeckList)? _chosen = soloDeckPair(
    _decks,
    catalog: widget.catalog,
    preferred: widget.initialDeck,
  );

  Widget _side(
    String name, {
    required String label,
    required DeckList deck,
    required ValueChanged<DeckList> onChanged,
  }) {
    final leader = widget.catalog[deck.leaderId];
    final id = 'corsair_both_setup_$name';
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        Semantics(
          identifier: '${id}_deck',
          child: RealmSelect(
            key: ValueKey('${id}_deck'),
            label: label,
            value: deck,
            options: [
              for (final deck in _decks)
                RealmOption(
                  value: deck,
                  child: Text(soloDeckLabel(deck, widget.ownDecks)),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
        if (leader != null)
          Row(
            spacing: 8,
            children: [
              for (final color in CardColor.values)
                if (leader.colors.contains(color)) CardColorDot(color: color),
              Expanded(
                child: Text(
                  leader.nameWithId,
                  key: ValueKey('${id}_leader'),
                  style: context.texts.small.copyWith(
                    color: context.colors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final chosen = _chosen;
    return RealmDialog(
      key: const ValueKey('corsair_both_setup_dialog'),
      maxWidth: 480,
      fillsWidth: true,
      title: const Text('Play Both Sides'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          if (chosen case (final first, final second)?) ...[
            Text(
              'You play against yourself. The table turns, so that the side that '
              'has to decide is always at the bottom.',
              style: texts.small.copyWith(color: colors.inkSoft),
            ),
            _side(
              'first',
              label: 'First Deck',
              deck: first,
              onChanged: (deck) => setState(() => _chosen = (deck, second)),
            ),
            _side(
              'second',
              label: 'Second Deck',
              deck: second,
              onChanged: (deck) => setState(() => _chosen = (first, deck)),
            ),
          ] else
            Text(
              'No decks are legal for the active card catalog.',
              key: const ValueKey('corsair_both_setup_no_decks'),
              style: texts.body.copyWith(color: colors.danger),
            ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_both_setup_cancel_button',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_both_setup_cancel_button'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ),
        Semantics(
          identifier: 'corsair_both_setup_start_button',
          child: RealmButton(
            key: const ValueKey('corsair_both_setup_start_button'),
            onPressed: chosen == null
                ? null
                : () => Navigator.of(context).pop(
                    BothSidesSetupDraft(first: chosen.$1, second: chosen.$2),
                  ),
            child: const Text('Start Match'),
          ),
        ),
      ],
    );
  }
}
