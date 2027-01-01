import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/card_picture_actions.dart';
import 'ability_labels.dart';
import 'card_art.dart';
import 'card_preview.dart';
import 'card_sort.dart';
import 'card_tile.dart';
import 'deck_filters.dart';
import 'filtered_cards.dart';
import 'label_marks.dart';
import 'upgrade_notes.dart';

/// Opens a dialog inspecting [definition] and optional live [instance] stats,
/// with optional buttons to activate `[Activate: Main]` abilities.
Future<void> showCardInspectorDialog(
  BuildContext context, {
  required CardDefinition definition,
  required GameWords words,
  CardInstance? instance,
  int? effectivePower,
  int? effectiveCost,
  Set<CardKeyword> grantedKeywords = const {},
  bool canActivateAbilities = false,
  void Function(String abilityId)? onActivateAbility,
  CardArtBuilder? artBuilder,
}) {
  final art = artBuilder ?? CardArtScope.maybeOf(context);
  final printed = definition.changes?.before ?? definition;
  final activateMainAbilities = definition.abilitiesFor(.activateMain);
  final uniqueGranted = [
    for (final keyword in grantedKeywords)
      if (!definition.ownKeywords.contains(keyword)) keyword,
  ];
  return showRealmDialog<void>(
    context: context,
    builder: (dialogContext) {
      final style = RealmStyle.of(dialogContext);
      final RealmStyle(:colors, :texts) = style;
      final power = effectivePower ?? definition.power;
      final cost = effectiveCost ?? definition.cost;
      final costModified =
          cost != null && printed.cost != null && cost != printed.cost;
      final powerModified =
          power != null && printed.power != null && power != printed.power;
      return RealmDialog(
        key: const ValueKey('corsair_card_inspector_dialog'),
        title: RealmSelectionArea(
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            children: [
              Text(definition.name),
              Text(
                '${definition.id} · ${words.cardType(definition.type).toUpperCase()} · '
                '${definition.colors.map((c) => c.name).join('/')}',
                style: texts.small.copyWith(
                  // The title of the ink style has a ground of its own.
                  color: style.isInk ? colors.onNight : colors.inkSoft,
                ),
              ),
            ],
          ),
        ),
        maxWidth: art == null ? 560 : _WithLargeCard.maxWidth,
        content: RealmSelectionArea(
          child: _WithLargeCard(
            // The whole card, where the app has pictures.
            card: art == null
                ? null
                : (width) => LargeCard(
                    definition: definition,
                    words: words,
                    width: width,
                    artBuilder: art,
                    cost: effectiveCost,
                    power: effectivePower,
                    grantedKeywords: grantedKeywords,
                  ),
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              spacing: 10,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (cost != null)
                      RealmTag(
                        key: const ValueKey('corsair_inspector_cost_tag'),
                        tone: !costModified
                            ? .calm
                            : (cost < printed.cost! ? .good : .attention),
                        child: costModified
                            ? Wrap(
                                spacing: 4,
                                children: [
                                  Text('Cost: $cost'),
                                  Text('(base ${printed.cost})'),
                                ],
                              )
                            : Text('Cost: $cost'),
                      ),
                    if (power != null)
                      RealmTag(
                        key: const ValueKey('corsair_inspector_power_tag'),
                        tone: !powerModified
                            ? .calm
                            : (power > printed.power! ? .good : .bad),
                        child: powerModified
                            ? Wrap(
                                spacing: 4,
                                children: [
                                  Text('Power: $power'),
                                  Text('(base ${printed.power})'),
                                ],
                              )
                            : Text('Power: $power'),
                      ),
                    if (definition.life != null)
                      RealmTag(
                        child: Text('${words.life}: ${definition.life}'),
                      ),
                    if (definition.counter > 0)
                      RealmTag(
                        child: Text('${words.counter}: +${definition.counter}'),
                      ),
                    if (instance != null && instance.attachedEnergy > 0)
                      RealmTag(
                        child: Text(
                          '+${instance.attachedEnergy} ${words.energy}',
                        ),
                      ),
                    if (instance?.rested ?? false)
                      const RealmTag(child: Text('Rested')),
                  ],
                ),
                if (definition.attributes.isNotEmpty)
                  AttributeNames(
                    definition.attributes,
                    key: const ValueKey('corsair_inspector_attributes'),
                    style: texts.name,
                  ),
                if (definition.traits.isNotEmpty)
                  Text(
                    'Traits: ${definition.traits.join(' / ')}',
                    style: texts.small.copyWith(color: colors.inkSoft),
                  ),
                if (keywordsBesideText(definition, words) case final keywords
                    when keywords.isNotEmpty || uniqueGranted.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final keyword in keywords)
                        KeywordSign(keyword, style: texts.body),
                      for (final keyword in uniqueGranted)
                        RealmTag(
                          key: ValueKey(
                            'corsair_inspector_granted_${keyword.name}',
                          ),
                          tone: .attention,
                          child: Text('+${cardKeywordLabel(keyword, words)}'),
                        ),
                    ],
                  ),
                // As on the large card, also for what an upgrade added.
                for (final keyword in {
                  ...definition.keywords,
                  ...grantedKeywords,
                }.difference(printed.ownKeywords))
                  if (cardKeywordMeaning(keyword, words) case final meaning?)
                    Text(
                      meaning,
                      style: texts.body.copyWith(color: colors.inkSoft),
                    ),
                if (definition.ownText.isNotEmpty)
                  EffectText(
                    definition.ownText,
                    words: words,
                    style: texts.body,
                  ),
                if (definition.triggerText.isNotEmpty)
                  TriggerText(
                    definition.triggerText,
                    words: words,
                    style: texts.body,
                  ),
                if (definition.upgradeNotes.isNotEmpty)
                  UpgradeNotes(
                    card: definition,
                    words: words,
                    style: texts.body,
                  ),
                // Buttons, whose words nobody wants to copy.
                SelectionContainer.disabled(
                  child: CardPictureActions(card: definition),
                ),
                if (canActivateAbilities &&
                    onActivateAbility != null &&
                    activateMainAbilities.isNotEmpty) ...[
                  const RealmDivider(),
                  Text('Activate Abilities', style: texts.name),
                  for (final ability in activateMainAbilities)
                    _buildInspectorActivateButton(
                      dialogContext,
                      ability: ability,
                      card: definition,
                      instance: instance,
                      words: words,
                      onActivateAbility: onActivateAbility,
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          NamedButton(
            name: 'corsair_inspector_close',
            kind: RealmButton.quiet,
            onPressed: () => Navigator.of(dialogContext).pop(),
            label: 'Close',
          ),
        ],
      );
    },
  );
}

/// A card as large as the screen has room for, beside [child], or above it
/// where the screen is narrow.
class const _WithLargeCard({
  required final Widget Function(double width)? card,
  required final Widget child,
}) extends StatelessWidget {
  static const _largest = 560.0;
  static const _least = 240.0;
  static const _textWidth = 360.0;

  /// Also leaves room for the glow of a custom frame.
  static const _gap = 28.0;

  /// The room that a dialog keeps free to the left and right of its content.
  static const _sides = 2 * 24.0;

  static const double maxWidth = _largest + _gap + _textWidth + _sides;

  @override
  Widget build(BuildContext context) {
    final card = this.card;
    if (card == null) return child;
    final screen = MediaQuery.paddingOf(context)
        .deflateSize(MediaQuery.sizeOf(context));
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // Without the room around a dialog.
    final width = screen.width - 24 - _sides;
    final beside = width - _gap - math.min(_textWidth, 260 * scale);
    if (beside < _least) {
      // The start of the text stays in sight below it.
      final high = screen.height * 0.5 / BoardCardTile.ratio;
      return Column(
        crossAxisAlignment: .stretch,
        mainAxisSize: .min,
        spacing: 16,
        children: [
          Center(child: card(math.min(width, high.clamp(_least, _largest)))),
          child,
        ],
      );
    }
    // What is left between the title and the buttons.
    final high = (screen.height - 150 - 90 * scale) / BoardCardTile.ratio;
    return Row(
      crossAxisAlignment: .start,
      spacing: _gap,
      children: [
        card(math.min(beside, high.clamp(_least, _largest))),
        Flexible(
          child: ConstrainedBox(
            // Else a lower screen, with a smaller card, has a wide empty side.
            constraints: const BoxConstraints(maxWidth: _textWidth),
            child: child,
          ),
        ),
      ],
    );
  }
}

Widget _buildInspectorActivateButton(
  BuildContext dialogContext, {
  required CardAbility ability,
  required CardDefinition card,
  required CardInstance? instance,
  required GameWords words,
  required void Function(String abilityId) onActivateAbility,
}) {
  final alreadyUsed =
      instance != null &&
      ability.oncePerTurn &&
      instance.usedOncePerTurnAbilityIds.contains(ability.id);
  final hasEnoughEnergy =
      instance == null || instance.attachedEnergy >= ability.energyRequired;
  final canPayRestSelf =
      instance == null ||
      !instance.rested ||
      !ability.costs.any((c) => c is RestSelfCost);
  final canUse = !alreadyUsed && hasEnoughEnergy && canPayRestSelf;
  return NamedButton(
    name: 'corsair_activate_${ability.id}',
    kind: RealmButton.soft,
    onPressed: canUse
        ? () {
            Navigator.of(dialogContext).pop();
            onActivateAbility(ability.id);
          }
        : null,
    label: activateMainLabel(
      ability,
      card: card,
      words: words,
      alreadyUsed: alreadyUsed,
    ),
  );
}

/// Opens a dialog showing cards in a player's Trash pile.
Future<void> showTrashViewerDialog(
  BuildContext context, {
  required String title,
  required List<CardInstance> cards,
  required CardCatalog catalog,
  CardArtBuilder? artBuilder,
  CardSort sort = .none,
  ValueChanged<CardSort>? onSort,
}) => showRealmDialog<void>(
  context: context,
  // A dialog is not below the table, and so not below what the table has there.
  builder: (_) => CardArtScope(
    builder: artBuilder,
    child: CardPreviewHost(
      child: _TrashDialog(
        title: title,
        cards: cards,
        catalog: catalog,
        artBuilder: artBuilder,
        sort: sort,
        onSort: onSort,
      ),
    ),
  ),
);

class const _TrashDialog({
  required final String title,
  required final List<CardInstance> cards,
  required final CardCatalog catalog,
  required final CardArtBuilder? artBuilder,
  required final CardSort sort,
  required final ValueChanged<CardSort>? onSort,
}) extends StatefulWidget {
  @override
  State<_TrashDialog> createState() => _TrashDialogState();
}

class _TrashDialogState extends State<_TrashDialog> {
  late CardSort _sort = widget.sort;

  /// Unlike the order, it is not kept: a card that is missing the next time
  /// would surprise the player.
  DeckFilter _filter = const {};

  /// As in the dialog of the deck.
  bool _wantsFilters = false;

  void _choose(CardSort sort) {
    setState(() => _sort = sort);
    widget.onSort?.call(sort);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    final words = catalog.words;
    final cards = _sort.apply(widget.cards.reversed.toList(), catalog);
    final summary = _trashTypeSummary(widget.cards, catalog);
    final page = MediaQuery.sizeOf(context);
    final isWide = page.width >= 700;
    final isRoomy = isWide && page.height >= 700;
    final rows = [
      for (final card in cards)
        if (catalog[card.cardId] case final def?) rowOf(def),
    ];
    final shown = [
      for (final card in cards)
        if (catalog[card.cardId] case final def?)
          if (passes(_filter, rowOf(def))) (card, def),
    ];
    return RealmDialog(
      key: const ValueKey('corsair_trash_dialog'),
      // Seven cards in a row, if the window has the room.
      maxWidth: isWide ? 1210 : 560,
      title: Text('${widget.title} (${cards.length})'),
      content: cards.isEmpty
          ? Text('${words.trash}: no cards.')
          : FilteredCards(
              name: 'corsair_trash',
              rows: rows,
              words: words,
              filter: _filter,
              onChanged: (filter) => setState(() => _filter = filter),
              isOpen: isRoomy || _wantsFilters,
              count: 'Showing ${shown.length} of ${rows.length} cards.',
              above: [
                if (summary.isNotEmpty)
                  Text(
                    summary,
                    key: const ValueKey('corsair_trash_summary'),
                    style: context.texts.small,
                  ),
                // The gaps are not `spacing`, which a Wrap leaves out when it
                // says how wide it is: the last card would go to a new row.
                Wrap(
                  runSpacing: 6,
                  crossAxisAlignment: .center,
                  children: [
                    Padding(
                      padding: const .only(right: 6),
                      child: Text('Sort by', style: context.texts.small),
                    ),
                    for (final sort in CardSort.values)
                      Padding(
                        padding: const .only(right: 6),
                        child: Semantics(
                          identifier: 'corsair_trash_sort_${sort.name}',
                          child: RealmChip(
                            key: ValueKey('corsair_trash_sort_${sort.name}'),
                            selected: sort == _sort,
                            onSelected: (_) => _choose(sort),
                            child: Text(
                              sort.labelIn(words, unsorted: 'Newest'),
                            ),
                          ),
                        ),
                      ),
                    if (!isRoomy && DeckFilters.tellApart(rows))
                      FiltersChip(
                        name: 'corsair_trash',
                        isOpen: _wantsFilters,
                        onChanged: (wants) =>
                            setState(() => _wantsFilters = wants),
                      ),
                  ],
                ),
              ],
              cards: [
                for (final (card, def) in shown)
                  Padding(
                    padding: const .only(right: 8),
                    child: PreviewOnHover(
                      card: PreviewedCard(definition: def, words: words),
                      child: BoardCardTile(
                        key: ValueKey('corsair_trash_card_${card.instanceId}'),
                        definition: def,
                        words: words,
                        instance: card,
                        width: isWide ? 156 : 92,
                        artBuilder: widget.artBuilder,
                        onTap: () => unawaited(
                          showCardInspectorDialog(
                            context,
                            definition: def,
                            words: words,
                            instance: card,
                            artBuilder: widget.artBuilder,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
      actions: [
        NamedButton(
          name: 'corsair_trash_close',
          kind: RealmButton.quiet,
          onPressed: () => Navigator.of(context).pop(),
          label: 'Close',
        ),
      ],
    );
  }
}

String _trashTypeSummary(List<CardInstance> cards, CardCatalog catalog) {
  final words = catalog.words;
  var characters = 0;
  var events = 0;
  var stages = 0;
  for (final card in cards) {
    switch (catalog[card.cardId]?.type) {
      case .character:
        characters++;
      case .event:
        events++;
      case .stage:
        stages++;
      case .leader || null:
        break;
    }
  }
  final parts = <String>[
    if (characters > 0) words.countOf(characters, .character),
    if (events > 0) words.countOf(events, .event),
    if (stages > 0) words.countOf(stages, .stage),
  ];
  return parts.join(' · ');
}

/// Confirms match concession before dispatching [ConcedeAction]. [who] says which
/// side it is for, if the player has both.
Future<bool> confirmConcedeDialog(BuildContext context, {String? who}) async {
  final result = await showRealmDialog<bool>(
    context: context,
    builder: (dialogContext) => RealmDialog(
      key: const ValueKey('corsair_concede_dialog'),
      title: const Text('Concede Match?'),
      content: Text(
        who == null
            ? 'Are you sure you want to concede this match?'
            : '$who concedes, and the other side wins.',
      ),
      actions: [
        RealmButton.quiet(
          key: const ValueKey('corsair_concede_cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        NamedButton(
          name: 'corsair_concede_confirm',
          kind: RealmButton.new,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          label: 'Concede',
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Opens a compact dialog summarizing desktop keyboard shortcuts for the
/// playmat.
Future<void> showShortcutsHelpDialog(
  BuildContext context, {
  required CardCatalog catalog,
}) => showRealmDialog<void>(
  context: context,
  builder: (dialogContext) {
    final colors = dialogContext.colors;
    final texts = dialogContext.texts;
    final rules = catalog.rules;
    final look = LookScope.of(context);
    final hasPool = rules.uses(.attach) && look.energyGiving.hasPool;
    final phases = rules.turn.phases.values.where((p) => p.actions.isNotEmpty);
    final end = phases.length == 1
        ? 'End Turn (${phases.single.name})'
        : 'End Phase or Turn';
    final shortcuts = <(String, String)>[
      (
        'Space',
        rules.uses(.counter)
            ? '$end / Pass ${catalog.words.counter} (Defending)'
            : end,
      ),
      if (rules.uses(.attach)) ('E', 'Give ${catalog.words.energy} to a card'),
      if (hasPool) ('A', 'Take all ${catalog.words.energy} from the pool'),
      if (hasPool && look.scrollsEnergy)
        (
          'Wheel',
          'Take ${catalog.words.energy} or put it back, over the pool or your '
              'cards',
        ),
      ('D', 'Look through your deck'),
      ('L', 'Toggle Action Log'),
      ('M', 'Set a checkpoint, or a flag in a Replay'),
      ('Esc', 'Unselect, like a right-click or a click beside the cards'),
      ('← / →', 'Step Replay backward / forward'),
      ('Shift ← / →', 'Go to the turn before / after in a Replay'),
      ('P', 'Play / Pause Replay'),
      ('F', 'Only the cards, while you watch'),
      // The app has it, and so do browsers there.
      if (defaultTargetPlatform == .windows) ('F11', 'Fullscreen on or off'),
      if (defaultTargetPlatform == .macOS) ('⌃ ⌘ F', 'Fullscreen on or off'),
    ];
    return RealmDialog(
      key: const ValueKey('corsair_shortcuts_dialog'),
      title: const Text('Keyboard Shortcuts'),
      content: Column(
        mainAxisSize: .min,
        spacing: 8,
        children: [
          for (final (keys, desc) in shortcuts)
            Row(
              spacing: 12,
              children: [
                SizedBox(
                  width: 64,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.sunken,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: colors.line),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      child: Text(
                        keys,
                        textAlign: .center,
                        style: texts.tiny.copyWith(fontWeight: .w700),
                      ),
                    ),
                  ),
                ),
                Expanded(child: Text(desc, style: texts.small)),
              ],
            ),
        ],
      ),
      actions: [
        NamedButton(
          name: 'corsair_shortcuts_close',
          kind: RealmButton.quiet,
          onPressed: () => Navigator.of(dialogContext).pop(),
          label: 'Close',
        ),
      ],
    );
  },
);
