import 'package:corsair_core/corsair_core.dart';
import 'package:material_ui/material_ui.dart';

import 'card_tile.dart';

/// Opens a dialog inspecting [definition] and optional live [instance] stats,
/// with optional buttons to activate `[Activate: Main]` abilities.
Future<void> showCardInspectorDialog(
  BuildContext context, {
  required CardDefinition definition,
  required String resourceLabel,
  CardInstance? instance,
  int? effectivePower,
  int? effectiveCost,
  bool canActivateAbilities = false,
  void Function(String abilityId)? onActivateAbility,
}) {
  final activateMainAbilities = definition.abilitiesFor(.activateMain);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final scheme = theme.colorScheme;
      final power = effectivePower ?? definition.power;
      final cost = effectiveCost ?? definition.cost;
      return AlertDialog(
        key: const ValueKey('corsair_card_inspector_dialog'),
        title: Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            Text(definition.name),
            Text(
              '${definition.id} · ${definition.type.name.toUpperCase()} · '
              '${definition.colors.map((c) => c.name).join('/')}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            spacing: 10,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (cost != null) Chip(label: Text('Cost: $cost')),
                  if (power != null) Chip(label: Text('Power: $power')),
                  if (definition.life != null)
                    Chip(label: Text('Life: ${definition.life}')),
                  if (definition.counter > 0)
                    Chip(label: Text('Counter: +${definition.counter}')),
                  if (instance != null && instance.attachedEnergy > 0)
                    Chip(
                      label: Text('+${instance.attachedEnergy} $resourceLabel'),
                    ),
                  if (instance?.rested ?? false)
                    const Chip(label: Text('Rested')),
                ],
              ),
              if (definition.traits.isNotEmpty)
                Text(
                  'Traits: ${definition.traits.join(' / ')}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (definition.keywords.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final keyword in definition.keywords)
                      Chip(
                        label: Text(cardKeywordLabel(keyword)),
                        visualDensity: .compact,
                      ),
                  ],
                ),
              if (definition.effectText.isNotEmpty)
                Text(definition.effectText, style: theme.textTheme.bodyMedium),
              if (definition.triggerText.isNotEmpty)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      '[Trigger] ${definition.triggerText}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
              if (canActivateAbilities &&
                  onActivateAbility != null &&
                  activateMainAbilities.isNotEmpty) ...[
                const Divider(),
                Text('Activate Abilities', style: theme.textTheme.titleSmall),
                for (final ability in activateMainAbilities)
                  FilledButton.tonal(
                    key: ValueKey('corsair_activate_${ability.id}'),
                    onPressed: () {
                      Navigator.of(dialogContext).pop();
                      onActivateAbility(ability.id);
                    },
                    child: Text('Activate: ${ability.id}'),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('corsair_inspector_close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

/// Opens a modal bottom sheet displaying the chronological combat log.
Future<void> showCombatLogSheet(
  BuildContext context, {
  required List<GameLogEntry> entries,
  required String p1Handle,
  required String p2Handle,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (sheetContext) {
    final theme = Theme.of(sheetContext);
    final scheme = theme.colorScheme;
    final reversed = entries.reversed.toList();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          key: const ValueKey('corsair_combat_log_sheet'),
          crossAxisAlignment: .stretch,
          mainAxisSize: .min,
          children: [
            Row(
              children: [
                Text('Combat Log', style: theme.textTheme.titleMedium),
                const Spacer(),
                Text(
                  '${entries.length} events',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (reversed.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('No events recorded yet.', textAlign: .center),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: reversed.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final entry = reversed[index];
                    final actorLabel = switch (entry.actor) {
                      .p1 => p1Handle,
                      .p2 => p2Handle,
                      null => 'Match',
                    };
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 14,
                        backgroundColor: scheme.secondaryContainer,
                        foregroundColor: scheme.onSecondaryContainer,
                        child: Text(
                          'T${entry.turnNumber}',
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                      title: Text(entry.message),
                      subtitle: Text(
                        '$actorLabel · #${entry.sequence}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  },
);

/// Opens a dialog showing cards in a player's Trash pile.
Future<void> showTrashViewerDialog(
  BuildContext context, {
  required String title,
  required List<CardInstance> cards,
  required CardCatalog catalog,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) {
    final reversed = cards.reversed.toList();
    return AlertDialog(
      key: const ValueKey('corsair_trash_dialog'),
      title: Text('$title (${cards.length})'),
      content: SizedBox(
        width: 360,
        child: reversed.isEmpty
            ? const Text('Trash is empty.')
            : SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final card in reversed)
                      if (catalog[card.cardId] case final def?)
                        BoardCardTile(
                          definition: def,
                          resourceLabel: catalog.manifest.resourceLabel,
                          instance: card,
                          compact: true,
                          onTap: () => showCardInspectorDialog(
                            dialogContext,
                            definition: def,
                            resourceLabel: catalog.manifest.resourceLabel,
                            instance: card,
                          ),
                        ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  },
);

/// Prompts the player to choose one of their 5 Characters to trash when
/// playing a new Character onto a full board.
Future<String?> showReplaceCharacterDialog(
  BuildContext context, {
  required List<CardInstance> characters,
  required CardCatalog catalog,
}) => showDialog<String>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    key: const ValueKey('corsair_replace_character_dialog'),
    title: const Text('Board Full — Choose Character to Trash'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: .min,
        children: [
          for (final character in characters)
            ListTile(
              title: Text(catalog.require(character.cardId).name),
              subtitle: Text(character.cardId),
              onTap: () =>
                  Navigator.of(dialogContext).pop(character.instanceId),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(dialogContext).pop(),
        child: const Text('Cancel'),
      ),
    ],
  ),
);

/// Confirms match concession before dispatching [ConcedeAction].
Future<bool> confirmConcedeDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const ValueKey('corsair_concede_dialog'),
      title: const Text('Concede Match?'),
      content: const Text('Are you sure you want to concede this match?'),
      actions: [
        TextButton(
          key: const ValueKey('corsair_concede_cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('corsair_concede_confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Concede'),
        ),
      ],
    ),
  );
  return result ?? false;
}
