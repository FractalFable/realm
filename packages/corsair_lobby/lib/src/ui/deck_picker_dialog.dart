import 'dart:math';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'play_card.dart';

/// Shows [decks] with the pictures of their Leaders, and returns the one that
/// the player takes. The player can search them and filter them by color.
Future<SavedDeckDto?> showDeckPickerDialog(
  BuildContext context, {
  required List<SavedDeckDto> decks,
  required CardCatalog catalog,
  String? selectedId,
  LobbyArtBuilder? art,
}) => showRealmDialog<SavedDeckDto>(
  context: context,
  builder: (_) => _DeckPickerDialog(
    decks: decks,
    catalog: catalog,
    selectedId: selectedId,
    art: art,
  ),
);

class const _DeckPickerDialog({
  required final List<SavedDeckDto> decks,
  required final CardCatalog catalog,
  required final String? selectedId,
  required final LobbyArtBuilder? art,
}) extends StatefulWidget {
  @override
  State<_DeckPickerDialog> createState() => _DeckPickerDialogState();
}

class _DeckPickerDialogState extends State<_DeckPickerDialog> {
  /// The frames of the decks reach over their edges, also where they scroll.
  static const _reach = 8.0;

  final _search = TextEditingController();
  final _listKey = GlobalKey();
  Set<CardColor> _colors = const {};

  /// How high the list was with all decks. It stays so, because otherwise the
  /// search would move with each letter.
  double _listHeight = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _isFiltered => _colors.isNotEmpty || _search.text.trim().isNotEmpty;

  Set<CardColor> _colorsOf(SavedDeckDto deck) => {
    ...?widget.catalog[deck.leaderId]?.colors,
  };

  /// Whether [deck] has each word of the search in its name, or in the name or
  /// number of its Leader.
  bool _isFound(SavedDeckDto deck) {
    final leader = widget.catalog[deck.leaderId];
    final text = '${deck.name} ${leader?.nameWithId ?? ''} ${deck.leaderId}'
        .toLowerCase();
    return _search.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every(text.contains);
  }

  void _change(VoidCallback change) {
    final height = _listKey.currentContext?.size?.height ?? 0;
    setState(() {
      if (height > _listHeight) _listHeight = height;
      change();
    });
  }

  void _showAll() => _change(() {
    _search.clear();
    _colors = const {};
  });

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final deck in widget.decks)
        if (_isFound(deck) && _colorsOf(deck).containsAll(_colors)) deck,
    ];
    // The search stays in sight above the decks, if that leaves room for them.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final pageHeight = MediaQuery.sizeOf(context).height;
    final isPinned = pageHeight >= 640 * scale;
    final content = Padding(
      padding: const .symmetric(horizontal: _reach, vertical: 6),
      child: shown.isEmpty
          ? Text(
              'No deck matches this.',
              key: const ValueKey('corsair_lobby_deck_picker_empty'),
              style: context.texts.body,
            )
          : _decks(shown),
    );
    final list = ConstrainedBox(
      key: _listKey,
      // More than the page would only be empty room to scroll through.
      constraints: BoxConstraints(minHeight: min(_listHeight, pageHeight)),
      child: isPinned ? SingleChildScrollView(child: content) : content,
    );
    return RealmDialog(
      key: const ValueKey('corsair_lobby_deck_picker'),
      maxWidth: 860,
      fillsWidth: true,
      scrolls: !isPinned,
      edge: 24 - _reach,
      title: const Text('Choose your deck'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 6,
        children: [
          Padding(
            padding: const .symmetric(horizontal: _reach),
            child: _filters(shown),
          ),
          if (isPinned) Flexible(child: list) else list,
        ],
      ),
      actions: [
        RealmButton.quiet(
          key: const ValueKey('corsair_lobby_deck_picker_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }

  Widget _filters(List<SavedDeckDto> shown) {
    final all = {...widget.decks.expand(_colorsOf)};
    // Another color only narrows the choice further.
    final possible = {..._colors, ...shown.expand(_colorsOf)};
    final count = counted(widget.decks.length, 'deck');
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        Semantics(
          identifier: 'corsair_lobby_deck_search',
          child: RealmTextField(
            key: const ValueKey('corsair_lobby_deck_search'),
            controller: _search,
            onChanged: (_) => _change(() {}),
            autocorrect: false,
            label: 'Search decks',
            hint: 'Deck, ${widget.catalog.words.leader}, or card number',
            prefix: const Icon(RealmIcons.search),
          ),
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: .center,
          children: [
            if (all.length > 1)
              for (final color in CardColor.values)
                if (all.contains(color))
                  Semantics(
                    identifier: 'corsair_lobby_deck_color_${color.name}',
                    child: RealmChip(
                      key: ValueKey('corsair_lobby_deck_color_${color.name}'),
                      selected: _colors.contains(color),
                      onSelected: possible.contains(color)
                          ? (isChosen) => _change(
                              () => _colors = isChosen
                                  ? {..._colors, color}
                                  : _colors.difference({color}),
                            )
                          : null,
                      icon: CardColorDot(color: color),
                      child: Text(cardColorLabel(color)),
                    ),
                  ),
            Padding(
              padding: const .symmetric(horizontal: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _isFiltered ? '${shown.length} of $count' : count,
                  key: const ValueKey('corsair_lobby_deck_count'),
                  style: context.texts.small,
                ),
              ),
            ),
            if (_isFiltered)
              NamedButton(
                name: 'corsair_lobby_deck_show_all',
                kind: RealmButton.quiet,
                onPressed: _showAll,
                label: 'Show all',
              ),
          ],
        ),
      ],
    );
  }

  Widget _decks(List<SavedDeckDto> decks) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      final least = MediaQuery.textScalerOf(context).scale(300);
      final columns = (constraints.maxWidth / least).floor().clamp(1, 2);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final deck in decks)
            SizedBox(
              key: ValueKey(deck.id),
              width: width,
              child: Semantics(
                identifier: 'corsair_lobby_deck_${deck.id}',
                child: RealmCard(
                  key: ValueKey('corsair_lobby_deck_${deck.id}'),
                  selected: deck.id == widget.selectedId,
                  onPressed: () => Navigator.of(context).pop(deck),
                  child: _DeckRow(
                    deck: deck,
                    catalog: widget.catalog,
                    art: widget.art,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class const _DeckRow({
  required final SavedDeckDto deck,
  required final CardCatalog catalog,
  required final LobbyArtBuilder? art,
}) extends StatelessWidget {
  static const _pictureWidth = 104.0;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 104),
    child: Stack(
      alignment: .centerLeft,
      children: [
        // As high as the text, whatever the size of the file.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _pictureWidth,
          child: LeaderPicture(leader: catalog[deck.leaderId], art: art),
        ),
        Padding(
          padding: const .fromLTRB(_pictureWidth + 14, 10, 14, 10),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            spacing: 2,
            children: [
              Text(deck.name, style: context.texts.name),
              LeaderLine(
                deck: deck,
                leader: catalog[deck.leaderId],
                words: catalog.words,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
