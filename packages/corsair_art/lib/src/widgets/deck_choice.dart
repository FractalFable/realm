import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../card_colors.dart';
import 'named.dart';

/// Draws the picture of [leader], which is `null` if the cards are not known.
typedef LeaderPictureBuilder = Widget Function(
  BuildContext context,
  CardDefinition? leader,
);

/// One of the decks in [showDeckChoice].
@immutable
class const DeckChoice<T>({
  /// What the choice returns.
  required final T value,

  /// Ends the key and the identifier of the deck.
  required final String id,

  /// What the player calls the deck.
  required final String name,

  /// The number of its Leader.
  required final String leaderId,

  /// Says more about the deck, after its name.
  final Widget? mark,
});

/// Shows [decks] with the pictures of their Leaders, and returns the one that
/// the player takes. The player can search them and filter them by color.
///
/// [name] begins the key and the identifier of each control.
Future<T?> showDeckChoice<T extends Object>(
  BuildContext context, {
  required String name,
  required String title,
  required List<DeckChoice<T>> decks,
  required CardCatalog catalog,
  required LeaderPictureBuilder picture,
  T? selected,
}) => showRealmDialog<T>(
  context: context,
  builder: (_) => _DeckChoiceDialog(
    name: name,
    title: title,
    decks: decks,
    catalog: catalog,
    picture: picture,
    selected: selected,
  ),
);

class const _DeckChoiceDialog<T>({
  required final String name,
  required final String title,
  required final List<DeckChoice<T>> decks,
  required final CardCatalog catalog,
  required final T? selected,
  required final LeaderPictureBuilder picture,
}) extends StatefulWidget {
  @override
  State<_DeckChoiceDialog<T>> createState() => _DeckChoiceDialogState<T>();
}

class _DeckChoiceDialogState<T> extends State<_DeckChoiceDialog<T>> {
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

  Set<CardColor> _colorsOf(DeckChoice<T> deck) => {
    ...?widget.catalog[deck.leaderId]?.colors,
  };

  /// Whether [deck] has each word of the search in its name, or in the name or
  /// number of its Leader.
  bool _isFound(DeckChoice<T> deck) {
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
              widget.decks.isEmpty
                  ? 'There is no deck yet.'
                  : 'No deck matches this.',
              key: ValueKey('${widget.name}_picker_empty'),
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
      key: ValueKey('${widget.name}_picker'),
      maxWidth: 860,
      fillsWidth: true,
      scrolls: !isPinned,
      edge: 24 - _reach,
      title: Text(widget.title),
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
          key: ValueKey('${widget.name}_picker_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }

  Widget _filters(List<DeckChoice<T>> shown) {
    final all = {...widget.decks.expand(_colorsOf)};
    // Another color only narrows the choice further.
    final possible = {..._colors, ...shown.expand(_colorsOf)};
    final count = counted(widget.decks.length, 'deck');
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        Semantics(
          identifier: '${widget.name}_search',
          child: RealmTextField(
            key: ValueKey('${widget.name}_search'),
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
                    identifier: '${widget.name}_color_${color.name}',
                    child: RealmChip(
                      key: ValueKey('${widget.name}_color_${color.name}'),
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
                  key: ValueKey('${widget.name}_count'),
                  style: context.texts.small,
                ),
              ),
            ),
            if (_isFiltered)
              NamedButton(
                name: '${widget.name}_show_all',
                kind: RealmButton.quiet,
                onPressed: _showAll,
                label: 'Show all',
              ),
          ],
        ),
      ],
    );
  }

  Widget _decks(List<DeckChoice<T>> decks) => LayoutBuilder(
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
                identifier: '${widget.name}_${deck.id}',
                child: RealmCard(
                  key: ValueKey('${widget.name}_${deck.id}'),
                  selected: deck.value == widget.selected,
                  onPressed: () => Navigator.of(context).pop(deck.value),
                  child: _DeckRow(
                    deck: deck,
                    catalog: widget.catalog,
                    picture: widget.picture,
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
  required final DeckChoice<Object?> deck,
  required final CardCatalog catalog,
  required final LeaderPictureBuilder picture,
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
          child: picture(context, catalog[deck.leaderId]),
        ),
        Padding(
          padding: const .fromLTRB(_pictureWidth + 14, 10, 14, 10),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            spacing: 2,
            children: [
              // The mark goes below a name that leaves no room for it.
              Wrap(
                spacing: 8,
                crossAxisAlignment: .center,
                children: [
                  Text(deck.name, style: context.texts.name),
                  ?deck.mark,
                ],
              ),
              LeaderLine(
                leaderId: deck.leaderId,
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

/// The Leader of a deck with its number and its colors.
class const LeaderLine({
  /// The number of the Leader.
  required final String leaderId,

  /// The Leader, if the cards are known.
  required final CardDefinition? leader,

  /// What the game calls its parts.
  final GameWords words = const GameWords(),
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final leader = this.leader;
    final colors = [
      for (final color in CardColor.values)
        if (leader?.colors.contains(color) ?? false) color,
    ];
    return Text.rich(
      TextSpan(
        style: context.texts.small,
        children: [
          for (final color in colors)
            WidgetSpan(
              alignment: .middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: CardColorDot(color: color),
              ),
            ),
          TextSpan(
            text: leader == null
                ? '${words.leader} $leaderId'
                : '${leader.nameWithId} • ${cardColorsLabel(colors)}',
          ),
        ],
      ),
    );
  }
}
