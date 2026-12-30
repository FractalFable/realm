import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/card_picture_actions.dart';
import '../look/player_looks.dart';
import 'ability_labels.dart';
import 'card_art.dart';
import 'card_preview.dart';
import 'card_sort.dart';
import 'card_tile.dart';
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
      final colors = dialogContext.colors;
      final texts = dialogContext.texts;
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
                style: texts.small.copyWith(color: colors.inkSoft),
              ),
            ],
          ),
        ),
        content: RealmSelectionArea(
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            spacing: 10,
            children: [
              // The whole card, where the app has pictures.
              if (art != null)
                Center(
                  child: LargeCard(
                    definition: definition,
                    words: words,
                    width: 240,
                    artBuilder: art,
                    cost: effectiveCost,
                    power: effectivePower,
                    grantedKeywords: grantedKeywords,
                  ),
                ),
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
                    RealmTag(child: Text('${words.life}: ${definition.life}')),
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
              if (definition.traits.isNotEmpty)
                Text(
                  'Traits: ${definition.traits.join(' / ')}',
                  style: texts.small.copyWith(color: colors.inkSoft),
                ),
              if (definition.keywords.isNotEmpty || uniqueGranted.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final keyword in definition.keywords)
                      RealmTag(child: Text(cardKeywordLabel(keyword, words))),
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
              if (definition.ownText.isNotEmpty)
                Text(definition.ownText, style: texts.body),
              if (definition.triggerText.isNotEmpty)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.leafSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      triggerTextOf(definition, words),
                      style: texts.small.copyWith(color: colors.onLeafSoft),
                    ),
                  ),
                ),
              if (definition.upgradeNotes.isNotEmpty)
                UpgradeNotes(card: definition, style: texts.body),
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
        actions: [
          Semantics(
            identifier: 'corsair_inspector_close',
            child: RealmButton.quiet(
              key: const ValueKey('corsair_inspector_close'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ),
        ],
      );
    },
  );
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
  return Semantics(
    identifier: 'corsair_activate_${ability.id}',
    child: RealmButton.soft(
      key: ValueKey('corsair_activate_${ability.id}'),
      onPressed: canUse
          ? () {
              Navigator.of(dialogContext).pop();
              onActivateAbility(ability.id);
            }
          : null,
      child: Text(
        activateMainLabel(
          ability,
          card: card,
          words: words,
          alreadyUsed: alreadyUsed,
        ),
      ),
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
    final isWide = MediaQuery.sizeOf(context).width >= 700;
    return RealmDialog(
      key: const ValueKey('corsair_trash_dialog'),
      // Seven cards in a row, if the window has the room.
      maxWidth: isWide ? 1210 : 560,
      title: Text('${widget.title} (${cards.length})'),
      content: cards.isEmpty
          ? Text('${words.trash}: no cards.')
          : Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              spacing: 10,
              children: [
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
                  children: [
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
                  ],
                ),
                Wrap(
                  runSpacing: 8,
                  children: [
                    for (final card in cards)
                      if (catalog[card.cardId] case final def?)
                        Padding(
                          padding: const .only(right: 8),
                          child: PreviewOnHover(
                            card: PreviewedCard(definition: def, words: words),
                            child: BoardCardTile(
                              key: ValueKey(
                                'corsair_trash_card_${card.instanceId}',
                              ),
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
              ],
            ),
      actions: [
        Semantics(
          identifier: 'corsair_trash_close',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_trash_close'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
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
        Semantics(
          identifier: 'corsair_concede_confirm',
          child: RealmButton(
            key: const ValueKey('corsair_concede_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Concede'),
          ),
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
    final hasPool =
        rules.uses(.attach) && LookScope.of(context).energyGiving.hasPool;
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
      ('L', 'Toggle Action Log'),
      ('M', 'Set a checkpoint'),
      ('Esc', 'Unselect, like a right-click or a click beside the cards'),
      ('← / →', 'Step Replay backward / forward'),
      ('Shift ← / →', 'Go to the turn before / after in a Replay'),
      ('P', 'Play / Pause Replay'),
      ('F', 'Only the cards, while you watch'),
      // The app has it, and so do browsers there.
      if (defaultTargetPlatform == .windows) ('F11', 'Fullscreen on or off'),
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
        Semantics(
          identifier: 'corsair_shortcuts_close',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_shortcuts_close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ),
      ],
    );
  },
);
