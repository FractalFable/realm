import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_builder_cubit.dart';
import '../cubit/deck_builder_state.dart';
import 'deck_card_face.dart';
import 'deck_card_tile.dart';
import 'deck_dialogs.dart';
import 'deck_header.dart';
import 'deck_panel.dart';
import 'deck_pool_filters.dart';
import 'leave_deck_dialog.dart';
import 'opening_hand_dialog.dart';
import 'rename_deck_dialog.dart';

/// The width from which the pool and the deck are side by side.
const double deckBuilderExpandedBreakpoint = 840;

/// Responsive deck builder for Corsair.
///
/// Requires a [DeckBuilderCubit] above it in the widget tree. Renders a
/// compact tabbed layout below [deckBuilderExpandedBreakpoint] and a 2-pane
/// card browser + deck panel layout at or above it.
class DeckBuilderScreen extends StatefulWidget {
  /// Creates the deck builder screen backed by [catalog].
  const DeckBuilderScreen({
    required this.catalog,
    super.key,
    this.art,
    this.onPlaySolo,
    this.onSelectForOnline,
    this.onShowMissing,
    this.onGetHelp,
    this.onBuild,
    this.onReadPicture,
  });

  /// Active card catalog used to browse cards and resolve metadata.
  final CardCatalog catalog;

  /// Draws the pictures of the cards. Without it they are drawn as text.
  final DeckArtBuilder? art;

  /// Invoked when the player taps "Play Solo" with a legal deck.
  final void Function(DeckList deck)? onPlaySolo;

  /// Optional callback invoked when the player selects a saved legal deck for
  /// online play.
  final void Function(SavedDeckDto deck)? onSelectForOnline;

  /// Optional callback that shows which cards of the open deck the player does
  /// not own.
  final void Function(DeckList deck)? onShowMissing;

  /// Optional callback that looks for better cards for the open deck, which may
  /// lack cards, in its format.
  final void Function(DeckList deck, GameFormat? format)? onGetHelp;

  /// Optional callback that builds a deck in a format for a Leader, by its card
  /// ID, or for a random one.
  final void Function(String? leaderId, GameFormat? format)? onBuild;

  /// Optional callback that gets a deck from a picture, or `null` if the player
  /// wants none after all.
  final Future<DeckList?> Function(BuildContext context)? onReadPicture;

  @override
  State<DeckBuilderScreen> createState() => _DeckBuilderScreenState();
}

class _DeckBuilderScreenState extends State<DeckBuilderScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initial = context.read<DeckBuilderCubit>().state;
    if (initial is DeckBuilderReady) {
      _syncControllers(initial);
      _shownMessage = initial.statusMessage;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _syncControllers(DeckBuilderReady state) {
    if (_searchController.text != state.searchQuery) {
      _searchController.value = TextEditingValue(
        text: state.searchQuery,
        selection: TextSelection.collapsed(offset: state.searchQuery.length),
      );
    }
  }

  Future<void> _handleNewDeck(BuildContext context) async {
    final cubit = context.read<DeckBuilderCubit>();
    final format = switch (cubit.state) {
      final DeckBuilderReady ready => ready.selectedFormat(cubit.catalog),
      _ => null,
    };
    final leaders = widget.onBuild == null
        ? const <CardDefinition>[]
        : DeckForge(cubit.catalog).leadersFor(format);
    final choice = await showNewDeckDialog(
      context,
      cubit.catalog,
      hasBot: leaders.isNotEmpty,
      readsPictures: widget.onReadPicture != null,
    );
    if (!context.mounted) {
      return;
    }
    switch (choice) {
      case null:
        return;
      case NewDeckFromStarter(:final starter):
        if (await confirmLeavingDeck(context) && context.mounted) {
          context.read<DeckBuilderCubit>().createNewDeck(starter);
        }
      case NewEmptyDeck():
        final leaderId = await showLeaderPickerDialog(
          context,
          catalog: cubit.catalog,
          selectedLeaderId: '',
        );
        if (leaderId != null &&
            context.mounted &&
            await confirmLeavingDeck(context) &&
            context.mounted) {
          context.read<DeckBuilderCubit>().createEmptyDeck(leaderId);
        }
      case NewDeckFromPicture():
        await _handlePicture(context);
      case NewDeckFromBot(:final picksLeader):
        // The open deck stays as it is.
        final leaderId = picksLeader
            ? await showLeaderPickerDialog(
                context,
                catalog: cubit.catalog,
                selectedLeaderId: '',
                leaders: leaders,
              )
            : null;
        if (context.mounted && (leaderId != null || !picksLeader)) {
          widget.onBuild?.call(leaderId, format);
        }
    }
  }

  Future<void> _handlePicture(BuildContext context) async {
    final deck = await widget.onReadPicture?.call(context);
    if (deck != null &&
        context.mounted &&
        await confirmLeavingDeck(context) &&
        context.mounted) {
      context.read<DeckBuilderCubit>().openCopiedDeck(deck);
    }
  }

  Future<void> _handleRename(BuildContext context, String name) async {
    final chosen = await showRenameDeckDialog(context, name: name);
    if (context.mounted && chosen != null) {
      context.read<DeckBuilderCubit>().setDeckName(chosen);
    }
  }

  Future<void> _handlePickLeader(
    BuildContext context,
    String currentLeaderId,
  ) async {
    final chosen = await showLeaderPickerDialog(
      context,
      catalog: widget.catalog,
      selectedLeaderId: currentLeaderId,
    );
    if (!context.mounted || chosen == null) {
      return;
    }
    context.read<DeckBuilderCubit>().setLeader(chosen);
  }

  Future<void> _handleImportExport(BuildContext context) async {
    final cubit = context.read<DeckBuilderCubit>();
    // After the first import, only what came from this dialog can get lost.
    var hasImported = false;
    await showImportExportDialog(
      context,
      initialText: cubit.exportToText(),
      initialShareCode: cubit.exportShareCode(),
      onImport: (text) async {
        if (!hasImported &&
            cubit.importLosesWork(text) &&
            !(context.mounted && await confirmLeavingDeck(context))) {
          return null;
        }
        final before = cubit.openDeck;
        final result = cubit.importFromText(text);
        hasImported =
            hasImported ||
            before != null &&
                !(cubit.openDeck?.hasSameCards(
                      before.leaderId,
                      before.entries,
                    ) ??
                    true);
        return result;
      },
    );
  }

  Future<void> _handleTestHand(BuildContext context, DeckBuilderReady state) =>
      showOpeningHandDialog(
        context,
        catalog: widget.catalog,
        entries: state.entries,
        deckName: state.draftName,
      );

  String? _shownMessage;

  /// Shows what the cubit says above the page, so that no card moves away from
  /// under the mouse. It goes away by itself, or with the next change.
  void _showMessage(BuildContext context, String? message) {
    if (message == _shownMessage) {
      return;
    }
    _shownMessage = message;
    final toasts = RealmToasts.of(context);
    if (message == null) {
      toasts.clear();
    } else {
      toasts.show(message);
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<DeckBuilderCubit, DeckBuilderState>(
        listenWhen: (previous, current) => current is DeckBuilderReady,
        listener: (context, state) {
          if (state is DeckBuilderReady) {
            _syncControllers(state);
            _showMessage(context, state.statusMessage);
          }
        },
        builder: (context, state) => switch (state) {
          DeckBuilderLoading() => const Center(
            child: RealmSpinner(semanticsLabel: 'Loading decks'),
          ),
          DeckBuilderFailure(:final message) => _FailureView(
            message: message,
            onRetry: context.read<DeckBuilderCubit>().load,
          ),
          final DeckBuilderReady ready => _buildReady(context, ready),
        },
      );

  Widget _buildReady(BuildContext context, DeckBuilderReady state) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final isExpanded =
              constraints.maxWidth >= deckBuilderExpandedBreakpoint;
          final page = Column(
            crossAxisAlignment: .stretch,
            children: [
              DeckHeader(
                catalog: widget.catalog,
                state: state,
                width: constraints.maxWidth,
                art: widget.art,
                onRename: () => _handleRename(context, state.draftName),
                onNewDeck: () => _handleNewDeck(context),
                onTestHand: () => _handleTestHand(context, state),
                onImportExport: () => _handleImportExport(context),
                onPlaySolo: widget.onPlaySolo,
                onSelectForOnline: widget.onSelectForOnline,
                onShowMissing: widget.onShowMissing,
                onGetHelp: widget.onGetHelp,
              ),
              const RealmDivider(space: 1),
              Expanded(
                child: isExpanded
                    ? _ExpandedBody(
                        key: const ValueKey('corsair_decks_expanded_layout'),
                        width: constraints.maxWidth,
                        catalog: widget.catalog,
                        state: state,
                        art: widget.art,
                        searchController: _searchController,
                        onPickLeader: () =>
                            _handlePickLeader(context, state.leaderId),
                      )
                    : _CompactBody(
                        key: const ValueKey('corsair_decks_compact_layout'),
                        width: constraints.maxWidth,
                        catalog: widget.catalog,
                        state: state,
                        art: widget.art,
                        searchController: _searchController,
                        onPickLeader: () =>
                            _handlePickLeader(context, state.leaderId),
                      ),
              ),
            ],
          );
          // On a sideways phone, large text or the keyboard may leave too
          // little for the list. Then all of this scrolls. The search above the
          // list has to fit into it, or nobody can scroll to its upper part.
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final wide = 400 * scale - 100;
          final least = isExpanded ? wide : math.max(wide, 620 * scale - 320);
          return SingleChildScrollView(
            primary: false,
            child: SizedBox(
              height: math.max(constraints.maxHeight, least),
              child: page,
            ),
          );
        },
      );
}

class _FailureView extends StatelessWidget {
  const _FailureView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(
              'Could not load decks.',
              style: texts.name,
              textAlign: .center,
            ),
            Text(message, style: texts.body, textAlign: .center),
            Semantics(
              identifier: 'corsair_decks_retry_button',
              child: RealmButton(
                key: const ValueKey('corsair_decks_retry_button'),
                onPressed: onRetry,
                child: const Text('Retry'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactBody extends StatelessWidget {
  const _CompactBody({
    required this.width,
    required this.catalog,
    required this.state,
    required this.art,
    required this.searchController,
    required this.onPickLeader,
    super.key,
  });

  final double width;
  final CardCatalog catalog;
  final DeckBuilderReady state;
  final DeckArtBuilder? art;
  final TextEditingController searchController;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) => RealmTabs(
    tabs: [
      RealmTab(
        key: const ValueKey('corsair_decks_tab_cards'),
        identifier: 'corsair_decks_tab_cards',
        label: 'Card Pool',
        child: _CardPoolPane(
          width: width,
          catalog: catalog,
          state: state,
          art: art,
          searchController: searchController,
        ),
      ),
      RealmTab(
        key: const ValueKey('corsair_decks_tab_deck'),
        identifier: 'corsair_decks_tab_deck',
        label:
            'Deck (${state.totalMainDeckCards}/${catalog.rules.deckSizeLabel})',
        child: DeckPanel(
          width: width,
          catalog: catalog,
          state: state,
          art: art,
          onPickLeader: onPickLeader,
        ),
      ),
    ],
  );
}

class _ExpandedBody extends StatelessWidget {
  const _ExpandedBody({
    required this.width,
    required this.catalog,
    required this.state,
    required this.art,
    required this.searchController,
    required this.onPickLeader,
    super.key,
  });

  final double width;
  final CardCatalog catalog;
  final DeckBuilderReady state;
  final DeckArtBuilder? art;
  final TextEditingController searchController;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: .stretch,
    children: [
      Expanded(
        flex: 3,
        child: _CardPoolPane(
          width: (width - 1) * 3 / 5,
          catalog: catalog,
          state: state,
          art: art,
          searchController: searchController,
        ),
      ),
      const RealmDivider.vertical(space: 1),
      Expanded(
        flex: 2,
        child: DeckPanel(
          width: (width - 1) * 2 / 5,
          catalog: catalog,
          state: state,
          art: art,
          onPickLeader: onPickLeader,
        ),
      ),
    ],
  );
}

class _CardPoolPane extends StatelessWidget {
  const _CardPoolPane({
    required this.width,
    required this.catalog,
    required this.state,
    required this.art,
    required this.searchController,
  });

  final double width;
  final CardCatalog catalog;
  final DeckBuilderReady state;
  final DeckArtBuilder? art;
  final TextEditingController searchController;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final pool = state.filteredPool(catalog);
    final leader = catalog[state.leaderId];
    final colorSummary = leader == null
        ? 'All colors'
        : cardColorsLabel(leader.colors);

    final searchField = RealmTextField(
      key: const ValueKey('corsair_decks_search_field'),
      controller: searchController,
      onChanged: cubit.setSearchQuery,
      label: 'Search cards',
      hint: 'Name, ID, trait, or effect',
      prefix: const Icon(RealmIcons.search),
      suffix: state.searchQuery.isEmpty
          ? null
          : RealmIconButton(
              key: const ValueKey('corsair_decks_clear_search'),
              tooltip: 'Clear search',
              onPressed: () {
                searchController.clear();
                cubit.setSearchQuery('');
              },
              icon: const Icon(RealmIcons.close),
            ),
    );
    final filters = DeckPoolFilterButton(state: state, catalog: catalog);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final room = width - 32;
    // A phone shows more cards at once, a large screen shows readable ones.
    final isSmall = room < 480;
    final least = isSmall ? 104.0 : math.max(176, 100 + 36 * scale);
    final columns = math.max(1, (room + _gap) ~/ (least + _gap));
    final tileWidth = (room - _gap * (columns - 1)) / columns;

    return CustomScrollView(
      key: const ValueKey('corsair_decks_pool_list'),
      primary: false,
      slivers: [
        // Comes back as soon as people scroll up a little.
        SliverFloatingHeader(
          // The cards scroll away below it.
          child: DecoratedBox(
            decoration: context.isInk
                ? RealmStyle.of(context).plate(
                    .card,
                    color: colors.surface,
                    under: colors.line,
                    reach: 2,
                  )
                : BoxDecoration(color: colors.ground),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 4,
                children: [
                  if (width - 32 < 280 * scale) ...[
                    searchField,
                    filters,
                  ] else
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(child: searchField),
                        filters,
                      ],
                    ),
                  DeckPoolActiveFilters(state: state, catalog: catalog),
                  Text(
                    '${counted(pool.length, 'card')} • '
                    '$colorSummary'
                    // Phones have no room for it, and no right click.
                    '${isSmall ? '' : ' • Click adds 1, right-click adds 4'}',
                    style: texts.tiny,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (pool.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No cards match the active filters.',
                style: texts.body.copyWith(color: colors.inkSoft),
                textAlign: .center,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: _gap,
                mainAxisSpacing: 8,
                mainAxisExtent:
                    tileWidth / deckCardShape + DeckCardTile.controlsHeight,
              ),
              itemCount: pool.length,
              itemBuilder: (context, index) {
                final card = pool[index];
                return DeckCardTile(
                  words: catalog.words,
                  key: ValueKey('corsair_decks_pool_tile_${card.id}'),
                  card: card,
                  art: art,
                  isSmall: isSmall,
                  count: state.countOf(card.id),
                  maxCopies: catalog.maxCopiesFor(
                    card.baseCardId,
                    format: state.selectedFormat(catalog),
                  ),
                  onAdd: () => cubit.addCard(card.id),
                  onAddPlayset: () => cubit.addCard(card.id, copies: 4),
                  onRemove: () => cubit.removeCard(card.id),
                );
              },
            ),
          ),
      ],
    );
  }
}
