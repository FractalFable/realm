import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'ability_labels.dart';
import 'card_art.dart';
import 'card_tile.dart';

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
  final activateMainAbilities = definition.abilitiesFor(.activateMain);
  final uniqueGranted = [
    for (final keyword in grantedKeywords)
      if (!definition.keywords.contains(keyword)) keyword,
  ];
  return showRealmDialog<void>(
    context: context,
    builder: (dialogContext) {
      final colors = dialogContext.colors;
      final texts = dialogContext.texts;
      final power = effectivePower ?? definition.power;
      final cost = effectiveCost ?? definition.cost;
      final costModified =
          cost != null && definition.cost != null && cost != definition.cost;
      final powerModified =
          power != null &&
          definition.power != null &&
          power != definition.power;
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
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 240,
                      height: BoardCardTile.heightFor(240),
                      child: CardArt(card: definition, builder: art),
                    ),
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
                          : (cost < definition.cost! ? .good : .attention),
                      child: costModified
                          ? Row(
                              mainAxisSize: .min,
                              spacing: 4,
                              children: [
                                Text('Cost: $cost'),
                                Text('(base ${definition.cost})'),
                              ],
                            )
                          : Text('Cost: $cost'),
                    ),
                  if (power != null)
                    RealmTag(
                      key: const ValueKey('corsair_inspector_power_tag'),
                      tone: !powerModified
                          ? .calm
                          : (power > definition.power! ? .good : .bad),
                      child: powerModified
                          ? Row(
                              mainAxisSize: .min,
                              spacing: 4,
                              children: [
                                Text('Power: $power'),
                                Text('(base ${definition.power})'),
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
              if (definition.effectText.isNotEmpty)
                Text(definition.effectText, style: texts.body),
              if (definition.triggerText.isNotEmpty)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.leafSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      '[${words.trigger}] ${definition.triggerText}',
                      style: texts.small.copyWith(color: colors.onLeafSoft),
                    ),
                  ),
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
        activateMainLabel(ability, words: words, alreadyUsed: alreadyUsed),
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
}) => showRealmDialog<void>(
  context: context,
  builder: (dialogContext) {
    final colors = dialogContext.colors;
    final texts = dialogContext.texts;
    final words = catalog.words;
    final reversed = cards.reversed.toList();
    final summary = _trashTypeSummary(cards, catalog);
    return RealmDialog(
      key: const ValueKey('corsair_trash_dialog'),
      title: Text('$title (${cards.length})'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: reversed.isEmpty
            ? Text('${words.trash}: no cards.')
            : Column(
                crossAxisAlignment: .start,
                mainAxisSize: .min,
                spacing: 10,
                children: [
                  Text(
                    summary.isEmpty
                        ? 'Newest first · Tap a card to inspect'
                        : '$summary · Newest first · Tap a card to inspect',
                    key: const ValueKey('corsair_trash_summary'),
                    style: texts.small.copyWith(color: colors.inkSoft),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final card in reversed)
                        if (catalog[card.cardId] case final def?)
                          BoardCardTile(
                            definition: def,
                            words: catalog.words,
                            instance: card,
                            compact: true,
                            artBuilder: artBuilder,
                            onTap: () => showCardInspectorDialog(
                              dialogContext,
                              definition: def,
                              words: catalog.words,
                              instance: card,
                              artBuilder: artBuilder,
                            ),
                          ),
                    ],
                  ),
                ],
              ),
      ),
      actions: [
        Semantics(
          identifier: 'corsair_trash_close',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_trash_close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ),
      ],
    );
  },
);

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

/// Prompts the player to choose one of their Characters to trash when
/// playing a new Character onto a full board.
Future<String?> showReplaceCharacterDialog(
  BuildContext context, {
  required List<CardInstance> characters,
  required CardCatalog catalog,
}) => showRealmDialog<String>(
  context: context,
  builder: (dialogContext) {
    final colors = dialogContext.colors;
    final texts = dialogContext.texts;
    final brightness = RealmStyle.of(dialogContext).brightness;
    final words = catalog.words;
    final hasAttachedEnergy = characters.any((c) => c.attachedEnergy > 0);
    return RealmDialog(
      key: const ValueKey('corsair_replace_character_dialog'),
      title: Text('Board Full — Choose ${words.character} to Replace'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          Text(
            hasAttachedEnergy
                ? 'Select which of your ${words.characters} to replace. Attached '
                      '${words.energy} returns rested.'
                : 'Select which of your ${words.characters} to replace, to make '
                      'room on your board.',
            key: const ValueKey('corsair_replace_character_hint'),
            style: texts.small.copyWith(color: colors.inkSoft),
          ),
          for (final character in characters)
            Builder(
              builder: (_) {
                final def = catalog[character.cardId];
                return Semantics(
                  identifier:
                      'corsair_replace_character_${character.instanceId}',
                  child: RealmTile(
                    key: ValueKey(
                      'corsair_replace_character_${character.instanceId}',
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: def != null && def.colors.isNotEmpty
                        ? ExcludeSemantics(
                            child: Container(
                              width: 6,
                              height: 32,
                              decoration: BoxDecoration(
                                color: cardColorAccent(
                                  def.colors.first,
                                  brightness,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          )
                        : null,
                    title: Text(def?.nameWithId ?? character.cardId),
                    subtitle: Text(
                      _replaceCharacterSubtitle(character, def, words: words),
                    ),
                    onPressed: () =>
                        Navigator.of(dialogContext).pop(character.instanceId),
                  ),
                );
              },
            ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_replace_character_cancel',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_replace_character_cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ),
      ],
    );
  },
);

String _replaceCharacterSubtitle(
  CardInstance character,
  CardDefinition? def, {
  required GameWords words,
}) {
  final parts = <String>[
    if (def?.cost case final cost?) 'Cost $cost',
    if (def?.power case final power?) '$power Power',
    if (character.rested) 'Rested' else 'Active',
    if (character.attachedEnergy > 0)
      '+${character.attachedEnergy} ${words.energy}',
    if (def != null && def.keywords.isNotEmpty)
      def.keywords.map((k) => cardKeywordLabel(k, words)).join(', '),
  ];
  return parts.join(' · ');
}

/// Confirms match concession before dispatching [ConcedeAction].
Future<bool> confirmConcedeDialog(BuildContext context) async {
  final result = await showRealmDialog<bool>(
    context: context,
    builder: (dialogContext) => RealmDialog(
      key: const ValueKey('corsair_concede_dialog'),
      title: const Text('Concede Match?'),
      content: const Text('Are you sure you want to concede this match?'),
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
      if (rules.uses(.attach))
        ('E', 'Toggle Attach +1 ${catalog.words.energy} mode'),
      ('L', 'Toggle Action Log'),
      ('Esc', 'Cancel selection or attach mode'),
      ('← / →', 'Step Replay backward / forward'),
      ('P', 'Play / Pause Replay'),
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
