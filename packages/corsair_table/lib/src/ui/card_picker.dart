import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'ability_labels.dart';
import 'card_preview.dart';
import 'card_tile.dart';
import 'coach.dart';
import 'deck_filters.dart';
import 'filtered_cards.dart';
import 'table_dialogs.dart';
import 'upgrade_notes.dart';

/// Cards that are not on the table, large and on top of it, with what is asked
/// about them. The player can put it aside to look at the table. It is only there
/// while the match waits for the answer, so it always has the [WaitingRing], or
/// put aside, its button swells.
class const CardPanel({
  required final String title,

  /// The cards. They get all the room that is left.
  required final Widget child,

  /// The buttons below the cards.
  required final List<Widget> actions,

  /// A few words beside the title, such as how many cards are chosen.
  final String? note,

  /// Whether it is only as high as it has to be, and leaves the rest in sight.
  final bool isLow = false,
  super.key,
}) extends StatefulWidget {
  /// How much wider it is than the room of its cards.
  static const sides = 32.0;

  /// The width that the title and the buttons need, before the text is scaled.
  static const leastWidth = 560.0;

  @override
  State<CardPanel> createState() => _CardPanelState();
}

class _CardPanelState extends State<CardPanel> {
  bool _isAside = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Both words take the room of the longer one, so that the button is as wide
    // before and after a tap.
    Widget label(String text, {required bool isShown}) => Visibility(
      visible: isShown,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Text(text),
    );
    final toggle = Semantics(
      identifier: 'corsair_panel_toggle',
      child: InkButton(
        key: const ValueKey('corsair_panel_toggle'),
        kind: .other,
        // Put aside, it is what brings the player back.
        isWaiting: _isAside,
        onPressed: () => setState(() => _isAside = !_isAside),
        child: Row(
          mainAxisSize: .min,
          spacing: 8,
          children: [
            if (!widget.isLow)
              Icon(_isAside ? RealmIcons.cards : RealmIcons.eye, size: 20),
            Stack(
              alignment: .center,
              children: [
                label(widget.isLow ? 'Hide' : 'Table', isShown: !_isAside),
                label(widget.isLow ? 'Show' : 'Cards', isShown: _isAside),
              ],
            ),
          ],
        ),
      ),
    );
    if (_isAside) {
      return _place(
        Padding(
          padding: _padding,
          child: _belowCoach(
            _buttons([
              toggle,
              // They keep their room, so that the toggle stays where it is and a
              // second tap on the same spot brings the cards back.
              for (final action in widget.actions)
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: action,
                ),
            ]),
          ),
        ),
      );
    }
    Widget panel(BuildContext context, {required bool isTight}) => DecoratedBox(
      key: const ValueKey('corsair_card_panel'),
      decoration: BoxDecoration(
        color: widget.isLow ? InkColors.ink : colors.ground,
        border: Border(top: BorderSide(color: colors.ember, width: 2)),
        boxShadow: widget.isLow
            ? const [BoxShadow(color: Color(0x40000000), blurRadius: 16)]
            : null,
      ),
      child: Padding(
        padding: isTight
            ? _padding.copyWith(top: 6)
            : const .fromLTRB(CardPanel.sides / 2, 14, CardPanel.sides / 2, 8),
        child: Column(
          crossAxisAlignment: .stretch,
          mainAxisSize: .min,
          spacing: 6,
          children: [
            Wrap(
              alignment: .center,
              crossAxisAlignment: .center,
              spacing: 10,
              // The plate is drawn a little beyond its edges.
              runSpacing: 8,
              children: [
                InkPlate.caption(
                  child: Text(
                    widget.title,
                    key: const ValueKey('corsair_prompt_step_title'),
                    textAlign: .center,
                    style: context.texts.name.copyWith(color: InkColors.ink),
                  ),
                ),
                if (widget.note case final note?)
                  Text(
                    note,
                    key: const ValueKey('corsair_target_count'),
                    style: context.texts.small,
                  ),
              ],
            ),
            ?CoachOnPanel.of(context),
            if (widget.isLow)
              widget.child
            else
              Expanded(
                child: Padding(
                  padding: .only(top: isTight ? 0 : 12),
                  child: widget.child,
                ),
              ),
            _buttons([toggle, ...widget.actions]),
          ],
        ),
      ),
    );
    final waiting = WaitingRing(
      // On ink where it is seen on the table, as all that is beside the cards.
      child: widget.isLow
          ? InkTheme(builder: (context) => panel(context, isTight: true))
          // Where there is room, the title is away from the frame and from the
          // glow of the cards. A phone needs all of it for the cards.
          : LayoutBuilder(
              builder: (context, room) => panel(
                context,
                isTight: room.maxHeight < 400 || room.maxWidth < 550,
              ),
            ),
    );
    return widget.isLow ? _place(waiting) : waiting;
  }

  /// The table is what the player looks at to decide, so the advice stays.
  Widget _belowCoach(Widget buttons) => switch (CoachOnPanel.of(context)) {
    final line? => Column(
      mainAxisSize: .min,
      spacing: 8,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: line,
        ),
        buttons,
      ],
    ),
    null => buttons,
  };

  static const _padding = EdgeInsets.fromLTRB(12, 8, 12, 8);

  Widget _buttons(List<Widget> buttons) =>
      Wrap(alignment: .center, spacing: 8, runSpacing: 6, children: buttons);

  /// On the lower edge, and as wide as the panel.
  Widget _place(Widget child) => Align(
    alignment: .bottomCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.isLow ? 680 : .infinity),
      child: child,
    ),
  );
}

/// The largest width with which [count] cards fit into [room], and no more than
/// [most]. If they would get too small to tell, they do not fit, and scroll.
/// Each has something as high as [above] over it.
double cardWidthFor(
  int count,
  Size room, {
  double most = 320,
  double least = 88,
  double gap = 8,
  double above = 0,
}) {
  var best = least;
  for (var columns = 1; columns <= math.max(1, count); columns++) {
    final rows = (count / columns).ceil();
    final byWidth = (room.width - (columns - 1) * gap) / columns;
    final byHeight =
        ((room.height - (rows - 1) * gap) / rows - above) / BoardCardTile.ratio;
    best = math.max(best, math.min(byWidth, byHeight));
  }
  return math.min(best, math.min(most, room.width)).floorToDouble();
}

/// Whether none of the [candidates] can be chosen together with those that are
/// [chosen], which are at least [min].
bool isFullChoice(
  List<String> chosen, {
  required Iterable<String> candidates,
  required int min,
  required int max,
  bool Function(List<String> chosen)? fits,
}) =>
    chosen.isNotEmpty &&
    chosen.length >= min &&
    (chosen.length >= max ||
        !candidates.any(
          (id) => !chosen.contains(id) && (fits?.call([...chosen, id]) ?? true),
        ));

/// Lets the player choose from [cards] by tapping them. A tap also shows what
/// a card says, so nothing is final before the button is pressed, unless there
/// is [onFull].
class const CardPicker({
  required final String title,
  required final CardCatalog catalog,

  /// All cards to look at, by ID. `null` for one that only has a back.
  required final Map<String, CardInstance?> cards,

  /// Those that can be chosen.
  required final Set<String> eligible,
  required final int min,
  required final int max,
  required final ValueChanged<List<String>> onConfirm,

  /// Takes the chosen cards as soon as no other one can be added. If that is the
  /// first one, there is no button.
  final ValueChanged<List<String>>? onFull,

  /// Whether taps do nothing at the moment.
  final bool Function()? isPaused,

  /// Whether a card belongs to the side at the bottom of the table, by ID.
  final bool Function(String id)? isMine,

  /// Whether the cards can be chosen together.
  final bool Function(List<String> chosen)? fits,

  /// Where a card will lie in a pile once the chosen ones are confirmed.
  final String? Function(List<String> chosen, String id)? pilePlaceOf,

  /// More than how many are chosen, beside the title.
  final String? note,

  /// What to say about a card besides its text, by ID.
  final Map<String, String> captions = const {},

  /// What the button does that takes the chosen cards.
  final String confirmLabel = 'Choose',

  /// Declines to choose, where that is allowed.
  final Widget? skip,

  /// The cards that the coach has an idea about.
  final Set<String> ideaCards = const {},

  /// Whether the player can filter the cards, if there are at least
  /// [filtersFrom].
  final bool hasFilters = false,
  super.key,
}) extends StatefulWidget {
  /// How high the text of a card is, before it is scaled. Where the first tap
  /// takes a card, only those that cannot be taken are read there.
  static double textHeight({required bool isOneTap}) => isOneTap ? 40 : 60;

  /// Fewer cards are seen at a glance.
  static const filtersFrom = 6;

  @override
  State<CardPicker> createState() => _CardPickerState();
}

class _CardPickerState extends State<CardPicker> {
  final List<String> _chosen = [];
  String? _read;

  /// Closing the filters also ends them, so that no card is ever missing without
  /// the line that says so.
  bool _isFiltering = false;
  DeckFilter _filter = const {};

  /// What was chosen when the filters changed last. It stays in sight, and a tap
  /// on it moves no other card.
  Set<String> _kept = const {};

  late final List<DeckRow> _rows = [
    for (final card in widget.cards.values)
      if (card != null) rowOf(widget.catalog.require(card.cardId)),
  ];

  late final bool _canFilter =
      widget.hasFilters &&
      widget.cards.length >= CardPicker.filtersFrom &&
      _rows.length == widget.cards.length &&
      DeckFilters.tellApart(_rows);

  void _setFilter(DeckFilter filter) => setState(() {
    _filter = filter;
    _kept = _chosen.toSet();
  });

  bool _isShown(String id) => switch (widget.cards[id]) {
    _ when _kept.contains(id) => true,
    final card? => passes(_filter, rowOf(widget.catalog.require(card.cardId))),
    null => true,
  };

  /// Whether the first tap already takes a card.
  bool get _isOneTap => widget.onFull != null && widget.max == 1;

  void _tap(String id) {
    if (widget.isPaused?.call() ?? false) return;
    var isAdded = false;
    setState(() {
      _read = id;
      if (!widget.eligible.contains(id)) return;
      // If the match did not take the card, another tap tries it again.
      if (!_isOneTap && _chosen.remove(id)) return;
      if (widget.max == 1) _chosen.clear();
      if (_chosen.length < widget.max &&
          (widget.fits?.call([..._chosen, id]) ?? true)) {
        _chosen.add(id);
        isAdded = true;
      }
    });
    if (isAdded &&
        isFullChoice(
          _chosen,
          candidates: widget.eligible,
          min: widget.min,
          max: widget.max,
          fits: widget.fits,
        )) {
      widget.onFull?.call(List.of(_chosen));
    }
  }

  Widget _tile(String id, double width) {
    final card = widget.cards[id];
    final isChosen = _chosen.contains(id);
    if (card == null) {
      return RealmPressable(
        key: ValueKey('corsair_pick_$id'),
        onPressed: () => _tap(id),
        selected: isChosen,
        child: Semantics(
          label: 'Hidden card',
          child: CardBackTile(
            isMine: widget.isMine?.call(id) ?? true,
            width: width,
            height: BoardCardTile.heightFor(width),
            label: isChosen ? '✓' : null,
          ),
        ),
      );
    }
    final definition = widget.catalog.require(card.cardId);
    final canChoose = widget.eligible.contains(id);
    return PreviewOnHover(
      card: PreviewedCard(definition: definition, words: widget.catalog.words),
      child: BoardCardTile(
        key: ValueKey('corsair_pick_$id'),
        definition: definition,
        words: widget.catalog.words,
        instance: CardInstance(instanceId: id, cardId: card.cardId),
        width: width,
        selected: isChosen,
        place: widget.max > 1 ? placeAmong(_chosen, id) : null,
        pilePlace: widget.pilePlaceOf?.call(_chosen, id),
        highlighted: canChoose,
        faded: !canChoose,
        isIdea: widget.ideaCards.contains(id),
        onTap: () => _tap(id),
        onInspect: () => unawaited(
          showCardInspectorDialog(
            context,
            definition: definition,
            words: widget.catalog.words,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.catalog.words;
    final read = switch (widget.cards[_read]) {
      final card? => widget.catalog.require(card.cardId),
      null => null,
    };
    final count = widget.max == 1 ? null : '${_chosen.length} / ${widget.max}';
    return CardPanel(
      title: widget.title,
      note: switch ([?count, ?widget.note]) {
        [] => null,
        final parts => parts.join(' · '),
      },
      actions: [
        if (_canFilter)
          Semantics(
            identifier: 'corsair_pick_filters',
            expanded: _isFiltering,
            child: InkButton(
              key: const ValueKey('corsair_pick_filters'),
              kind: .other,
              onPressed: () {
                _isFiltering = !_isFiltering;
                _setFilter(const {});
              },
              child: const Row(
                mainAxisSize: .min,
                spacing: 8,
                children: [Icon(RealmIcons.sliders, size: 20), Text('Filters')],
              ),
            ),
          ),
        ?widget.skip,
        if (!_isOneTap)
          Semantics(
            identifier: 'corsair_pick_confirm',
            child: InkButton(
              key: const ValueKey('corsair_pick_confirm'),
              onPressed: _chosen.isEmpty || _chosen.length < widget.min
                  ? null
                  : () => widget.onConfirm(List.of(_chosen)),
              child: Text(widget.confirmLabel),
            ),
          ),
      ],
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 6,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final width = cardWidthFor(widget.cards.length, box.biggest);
                final shown = widget.cards.keys.where(_isShown).toList();
                final cards = Wrap(
                  alignment: .center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [for (final id in shown) _tile(id, width)],
                );
                if (!_isFiltering) {
                  return Center(child: SingleChildScrollView(child: cards));
                }
                // The cards keep their size, and the filters their place.
                return Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    FilterCount(
                      name: 'corsair_pick',
                      text:
                          'Showing '
                          '${shown.where(widget.eligible.contains).length} of '
                          '${widget.eligible.length} that you can choose.',
                      onShowAll: _filter.isOn
                          ? () => _setFilter(const {})
                          : null,
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: .stretch,
                          spacing: 12,
                          children: [
                            DeckFilters(
                              name: 'corsair_pick',
                              rows: _rows,
                              words: words,
                              filter: _filter,
                              onChanged: _setFilter,
                            ),
                            if (shown.isEmpty)
                              const Text(
                                'No card fits all of these filters.',
                                textAlign: .center,
                              )
                            else
                              cards,
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          // Always as high, so that the cards stay where they are.
          SizedBox(
            height: MediaQuery.textScalerOf(context)
                .scale(CardPicker.textHeight(isOneTap: _isOneTap)),
            child: SingleChildScrollView(
              child: read == null
                  ? _isOneTap
                        ? Text(
                            'One tap is enough. Hold a card to read it.',
                            key: const ValueKey('corsair_pick_hint'),
                            textAlign: .center,
                            style: context.texts.small,
                          )
                        : null
                  : BriefCardText(
                      card: read,
                      words: words,
                      separator: ' · ',
                      before: [
                        read.nameWithId,
                        ?widget.captions[_read],
                      ].join(' · '),
                      after: read.triggerText.isEmpty
                          ? null
                          : triggerTextOf(read, words),
                      key: const ValueKey('corsair_pick_text'),
                      textAlign: .center,
                      style: context.texts.small.copyWith(
                        color: context.colors.ink,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The number of [id] among the [chosen] cards, from 1, or null.
int? placeAmong(List<String> chosen, String id) => switch (chosen.indexOf(id)) {
  -1 => null,
  final index => index + 1,
};
