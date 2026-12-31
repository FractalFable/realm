import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_builder_cubit.dart';
import '../cubit/deck_builder_state.dart';
import 'deck_card_face.dart';
import 'deck_panel.dart';
import 'leave_deck_dialog.dart';

/// Which deck is open, whether it is legal and saved, and what people can do
/// with it: save and play in sight, everything else in a menu.
class DeckHeader extends StatelessWidget {
  /// Creates the header for [state].
  const DeckHeader({
    required this.catalog,
    required this.state,
    required this.width,
    required this.onRename,
    required this.onNewDeck,
    required this.onTestHand,
    required this.onImportExport,
    required this.onPlaySolo,
    required this.onSelectForOnline,
    required this.onShowMissing,
    required this.onGetHelp,
    required this.art,
    super.key,
  });

  /// Tells whether the saved decks are legal.
  final CardCatalog catalog;

  /// The open deck.
  final DeckBuilderReady state;

  /// The width of the page.
  final double width;

  /// Asks for another name for the deck.
  final VoidCallback onRename;

  /// Draws the pictures of the Leaders.
  final DeckArtBuilder? art;

  /// Starts a new deck.
  final VoidCallback onNewDeck;

  /// Draws a hand from the deck.
  final VoidCallback onTestHand;

  /// Opens the deck as text.
  final VoidCallback onImportExport;

  /// Plays with the deck, or `null` where that is not possible.
  final void Function(DeckList deck)? onPlaySolo;

  /// Picks the deck for online play, or `null` where that is not possible.
  final void Function(SavedDeckDto deck)? onSelectForOnline;

  /// Shows which cards the player lacks, or `null` where nobody knows.
  final void Function(DeckList deck)? onShowMissing;

  /// Asks for better cards for the deck in its format, or `null` where nobody
  /// can help.
  final void Function(DeckList deck, GameFormat? format)? onGetHelp;

  Future<void> _confirmDelete(BuildContext context) async {
    final cubit = context.read<DeckBuilderCubit>();
    final isDraft = state.activeDeckId == null;
    // A new name that is not saved yet is not what gets deleted.
    final name = state.activeSavedDeck?.name ?? state.draftName;
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        title: Text(isDraft ? 'Discard this draft?' : 'Delete this deck?'),
        content: Text('"$name" cannot be brought back.'),
        actions: [
          Semantics(
            identifier: 'corsair_decks_delete_cancel',
            child: RealmButton.quiet(
              key: const ValueKey('corsair_decks_delete_cancel'),
              autofocus: true,
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
          ),
          Semantics(
            identifier: 'corsair_decks_delete_confirm',
            child: RealmButton.danger(
              key: const ValueKey('corsair_decks_delete_confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(isDraft ? 'Discard' : 'Delete'),
            ),
          ),
        ],
      ),
    );
    if (isSure ?? false) {
      await cubit.deleteActiveDeck();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final isDirty = state.hasUnsavedChanges;
    final saved = state.activeSavedDeck;
    final useOnline = switch (onSelectForOnline) {
      final select? when state.isLegal && saved != null => () => select(saved),
      _ => null,
    };

    final getHelp = switch (onGetHelp) {
      final help? => () => help(
        state.toDeckList(),
        state.selectedFormat(catalog),
      ),
      null => null,
    };

    final picker = _DeckPicker(
      catalog: catalog,
      state: state,
      isDirty: isDirty,
      art: art,
    );
    // Only while there is something to save. Beside the deck stands `Saved`.
    final save = !isDirty && !state.isSaving
        ? null
        : Semantics(
            identifier: 'corsair_decks_save_button',
            child: RealmButton.soft(
              key: const ValueKey('corsair_decks_save_button'),
              onPressed: state.isSaving ? null : cubit.saveActiveDeck,
              icon: const Icon(RealmIcons.save),
              child: Text(state.isSaving ? 'Saving...' : 'Save'),
            ),
          );
    final play = Semantics(
      identifier: 'corsair_decks_play_solo_button',
      child: RealmButton(
        key: const ValueKey('corsair_decks_play_solo_button'),
        onPressed: onPlaySolo != null && state.isLegal
            ? () => onPlaySolo!(state.toDeckList())
            : null,
        icon: const Icon(RealmIcons.play),
        child: const Text('Play Solo'),
      ),
    );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final isStacked = width - 32 < 580 * scale;
    final showsHelp = !isStacked && width - 32 >= 1000 * scale;
    final danger = context.colors.danger;
    final more = Semantics(
      identifier: 'corsair_decks_more_button',
      child: RealmMenuButton<VoidCallback>(
        key: const ValueKey('corsair_decks_more_button'),
        tooltip: 'More deck actions',
        onSelected: state.isSaving ? null : (action) => action(),
        options: [
          _action('rename', 'Rename', RealmIcons.edit, onRename),
          _action('new', 'New Deck', RealmIcons.add, onNewDeck),
          _action('clone', 'Clone', RealmIcons.copy, cubit.cloneCurrentDeck),
          _action('test_hand', 'Test Hand', RealmIcons.cards, onTestHand),
          _action(
            'import_export',
            'Import / Export',
            RealmIcons.arrowsDownUp,
            onImportExport,
          ),
          if (getHelp != null && !showsHelp)
            _action('helper', 'Deck Helper', RealmIcons.magicWand, getHelp),
          if (onShowMissing case final show?)
            _action(
              'missing',
              'Missing Cards',
              RealmIcons.listChecks,
              () => show(state.toDeckList()),
            ),
          if (onSelectForOnline != null)
            _action('select_online', 'Use Online', RealmIcons.globe, useOnline),
          RealmOption(
            value: () => _confirmDelete(context).ignore(),
            key: const ValueKey('corsair_decks_delete_button'),
            identifier: 'corsair_decks_delete_button',
            icon: Icon(RealmIcons.delete, color: danger),
            child: Text(
              saved == null ? 'Discard Draft' : 'Delete',
              style: TextStyle(color: danger),
            ),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: isStacked
          ? Column(
              spacing: 4,
              children: [
                Row(
                  spacing: 4,
                  children: [
                    Expanded(child: picker),
                    more,
                  ],
                ),
                Row(
                  spacing: 8,
                  children: [
                    if (save != null) Expanded(child: save),
                    Expanded(child: play),
                  ],
                ),
              ],
            )
          : Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Align(
                    alignment: .centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: 400 * scale),
                      child: picker,
                    ),
                  ),
                ),
                if (getHelp != null && showsHelp)
                  Semantics(
                    identifier: 'corsair_decks_helper_button',
                    child: RealmButton.quiet(
                      key: const ValueKey('corsair_decks_helper_button'),
                      onPressed: getHelp,
                      icon: const Icon(RealmIcons.magicWand),
                      child: const Text('Deck Helper'),
                    ),
                  ),
                ?save,
                play,
                more,
              ],
            ),
    );
  }

  static RealmOption<VoidCallback> _action(
    String name,
    String label,
    IconData icon,
    VoidCallback? onPressed,
  ) => RealmOption(
    value: onPressed ?? () {},
    isEnabled: onPressed != null,
    key: ValueKey('corsair_decks_${name}_button'),
    identifier: 'corsair_decks_${name}_button',
    icon: Icon(icon),
    child: Text(label),
  );
}

class _DeckPicker extends StatelessWidget {
  const _DeckPicker({
    required this.catalog,
    required this.state,
    required this.isDirty,
    required this.art,
  });

  final CardCatalog catalog;
  final DeckBuilderReady state;
  final bool isDirty;
  final DeckArtBuilder? art;

  String get _name =>
      state.draftName.trim().isEmpty ? 'Unsaved Deck' : state.draftName.trim();

  Future<void> _open(BuildContext context) async {
    final cubit = context.read<DeckBuilderCubit>();
    final format = state.selectedFormat(catalog);
    final choice = await showRealmMenu<SavedDeckDto?>(
      context: context,
      fillsWidth: true,
      selected: state.activeSavedDeck,
      options: [
        if (state.activeSavedDeck == null)
          RealmOption(value: null, child: Text('$_name (Draft)')),
        for (final deck in state.decks)
          RealmOption(
            value: deck,
            key: ValueKey('corsair_decks_deck_chip_${deck.id}'),
            identifier: 'corsair_decks_deck_chip_${deck.id}',
            child: _DeckOption(
              name: deck.name,
              leader: catalog[deck.leaderId],
              art: art,
              isLegal: validateDeck(
                DeckList(
                  name: deck.name,
                  leaderId: deck.leaderId,
                  mainDeck: deck.mainDeck,
                ),
                catalog,
                format: format,
              ).isEmpty,
            ),
          ),
      ],
    );
    // The open deck again is no new choice, and keeps its changes.
    if (choice?.value case final deck? when deck.id != state.activeDeckId) {
      if (context.mounted && await confirmLeavingDeck(context)) {
        cubit.selectDeck(deck);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final issues = deckIssuesBesideSize(state, catalog).length;
    final statusColor = state.isLegal ? colors.inkSoft : colors.danger;
    final count = '${state.totalMainDeckCards}/${catalog.rules.deckSizeLabel}';
    final legality = switch (issues) {
      0 => state.isLegal ? '$count Legal' : count,
      1 => '$count, 1 issue',
      _ => '$count, $issues issues',
    };
    return MergeSemantics(
      child: Semantics(
        identifier: 'corsair_decks_deck_picker',
        hint: 'Opens another deck',
        child: RealmPressable.builder(
          key: const ValueKey('corsair_decks_selector_strip'),
          onPressed: state.isSaving ? null : () => _open(context).ignore(),
          builder: (context, states) => PressTint(
            states: states,
            part: .control,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const .symmetric(horizontal: 14, vertical: 4),
              decoration: RealmStyle.of(context).plate(
                .control,
                color: colors.surface,
                line: context.isInk ? null : colors.lineStrong,
                under: colors.lineStrong,
                reach: 1.5,
              ),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          _name,
                          style: texts.name,
                          maxLines: 1,
                          overflow: .ellipsis,
                        ),
                        Row(
                          key: state.activeDeckId == null
                              ? const ValueKey('corsair_decks_unsaved_chip')
                              : null,
                          spacing: 4,
                          children: [
                            Icon(
                              state.isLegal
                                  ? RealmIcons.checkCircle
                                  : RealmIcons.warningCircle,
                              size: 16,
                              color: state.isLegal
                                  ? colors.brand
                                  : colors.danger,
                            ),
                            Expanded(
                              child: Text(
                                '$legality · '
                                '${isDirty ? 'Not saved' : 'Saved'}',
                                key: const ValueKey(
                                  'corsair_decks_deck_status',
                                ),
                                style: texts.tiny.copyWith(color: statusColor),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(RealmIcons.chevronDown, size: 20, color: colors.inkSoft),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DeckOption extends StatelessWidget {
  const _DeckOption({
    required this.name,
    required this.isLegal,
    required this.leader,
    required this.art,
  });

  final String name;
  final bool isLegal;
  final CardDefinition? leader;
  final DeckArtBuilder? art;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      _LeaderThumbnail(leader: leader, art: art),
      Expanded(child: Text(name)),
      Icon(
        isLegal ? RealmIcons.checkCircle : RealmIcons.warningCircle,
        size: 16,
        color: isLegal ? context.colors.brand : context.colors.danger,
        semanticLabel: isLegal ? 'Legal' : 'Illegal',
      ),
    ],
  );
}

/// The face of a Leader, or its color where there is no picture.
class _LeaderThumbnail extends StatelessWidget {
  const _LeaderThumbnail({required this.leader, required this.art});

  final CardDefinition? leader;
  final DeckArtBuilder? art;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :brightness) = RealmStyle.of(context);
    final color = ColoredBox(
      color: switch (leader?.colors.firstOrNull) {
        final color? => cardColorAccent(color, brightness),
        null => colors.sunken,
      },
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: Leaf.small,
        child: SizedBox(
          width: 56,
          height: 40,
          child: switch (leader) {
            final leader? =>
              art?.call(context, leader, color, const Alignment(0, -0.72)) ??
                  color,
            null => color,
          },
        ),
      ),
    );
  }
}
