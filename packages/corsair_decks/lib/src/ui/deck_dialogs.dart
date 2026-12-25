import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'deck_color_visuals.dart';

/// Opens a color chooser dialog to create a new deck from one of the 6 starter
/// colors.
Future<CardColor?> showNewDeckDialog(BuildContext context) =>
    showDialog<CardColor>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('corsair_decks_new_deck_dialog'),
        scrollable: true,
        title: const Text('New Deck'),
        content: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            const Text('Choose a starter color to seed your new deck:'),
            const SizedBox(height: 12),
            for (final color in CardColor.values)
              ListTile(
                key: ValueKey('corsair_decks_new_color_${color.name}'),
                leading: CardColorDot(color: color, size: 14),
                title: Text(cardColorLabel(color)),
                subtitle: Text(buildStarterDeck(color).name),
                onTap: () => Navigator.of(context).pop(color),
              ),
          ],
        ),
        actions: [
          TextButton(
            key: const ValueKey('corsair_decks_new_deck_cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

/// Opens a modal listing every Leader card in [catalog] so the player can
/// switch their active Leader.
Future<String?> showLeaderPickerDialog(
  BuildContext context, {
  required CardCatalog catalog,
  required String selectedLeaderId,
}) {
  final leaders = [
    for (final card in catalog.manifest.cards)
      if (card.type == .leader) card,
  ]..sort((a, b) => a.id.compareTo(b.id));

  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('corsair_decks_leader_dialog'),
      scrollable: true,
      title: const Text('Select Leader'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: .min,
          children: [
            for (final leader in leaders)
              ListTile(
                key: ValueKey('corsair_decks_leader_option_${leader.id}'),
                selected: leader.id == selectedLeaderId,
                leading: Row(
                  mainAxisSize: .min,
                  spacing: 4,
                  children: [
                    for (final color in leader.colors)
                      CardColorDot(color: color, size: 12),
                  ],
                ),
                title: Text(leader.name),
                subtitle: Text(
                  '${leader.id} • Life ${leader.life ?? 0} • '
                  'Power ${leader.power ?? 0}',
                ),
                trailing: leader.id == selectedLeaderId
                    ? const Icon(Icons.check, semanticLabel: 'Selected')
                    : null,
                onTap: () => Navigator.of(context).pop(leader.id),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('corsair_decks_leader_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Opens the Import / Export Text decklist dialog using `<count>x<cardId>`
/// lines (e.g. `1xEX01-001\n4xEX01-002`) or versioned `CSR1.` share codes.
Future<void> showImportExportDialog(
  BuildContext context, {
  required String initialText,
  required DeckParseResult Function(String text) onImport,
  String? initialShareCode,
}) => showDialog<void>(
  context: context,
  builder: (context) => _ImportExportDialog(
    initialText: initialText,
    initialShareCode: initialShareCode,
    onImport: onImport,
  ),
);

class _ImportExportDialog extends StatefulWidget {
  const _ImportExportDialog({
    required this.initialText,
    required this.onImport,
    this.initialShareCode,
  });

  final String initialText;
  final String? initialShareCode;
  final DeckParseResult Function(String text) onImport;

  @override
  State<_ImportExportDialog> createState() => _ImportExportDialogState();
}

class _ImportExportDialogState extends State<_ImportExportDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );
  late final TextEditingController _shareCodeController = TextEditingController(
    text: widget.initialShareCode ?? '',
  );
  List<DeckValidationIssue> _issues = const [];
  String? _copiedNotice;

  @override
  void dispose() {
    _controller.dispose();
    _shareCodeController.dispose();
    super.dispose();
  }

  Future<void> _copyToClipboard(String value, String notice) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) {
      return;
    }
    setState(() {
      _copiedNotice = notice;
    });
  }

  void _handleImport(String rawInput) {
    final result = widget.onImport(rawInput);
    if (result.deck != null && result.issues.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _issues = result.issues;
      _copiedNotice = result.deck != null
          ? 'Imported draft with ${result.issues.length} legality issue(s).'
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('corsair_decks_import_export_dialog'),
      scrollable: true,
      title: const Text('Import / Export Decklist'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            if (widget.initialShareCode != null) ...[
              Semantics(
                identifier: 'corsair_decks_share_code_field',
                child: TextField(
                  key: const ValueKey('corsair_decks_share_code_field'),
                  controller: _shareCodeController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Share Code (CSR1)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Semantics(
                    identifier: 'corsair_decks_copy_code_button',
                    child: OutlinedButton(
                      key: const ValueKey('corsair_decks_copy_code_button'),
                      onPressed: () => _copyToClipboard(
                        _shareCodeController.text,
                        'Copied share code to clipboard.',
                      ),
                      child: const Text('Copy Code'),
                    ),
                  ),
                  Semantics(
                    identifier: 'corsair_decks_import_code_button',
                    child: FilledButton.tonal(
                      key: const ValueKey('corsair_decks_import_code_button'),
                      onPressed: () => _handleImport(_shareCodeController.text),
                      child: const Text('Import Code'),
                    ),
                  ),
                ],
              ),
            ],
            Text(
              'Format: one card per line as <count>x<cardId> '
              '(e.g. 1xEX01-001 and 4xEX01-002), or a CSR1. share code.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            Semantics(
              identifier: 'corsair_decks_import_export_field',
              child: TextField(
                key: const ValueKey('corsair_decks_import_export_field'),
                controller: _controller,
                maxLines: 12,
                minLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Decklist Text',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ),
            if (_copiedNotice case final notice?)
              Text(
                notice,
                key: const ValueKey('corsair_decks_import_export_notice'),
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.primary,
                ),
              ),
            if (_issues.isNotEmpty)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: .start,
                    spacing: 4,
                    children: [
                      for (final issue in _issues)
                        Text(
                          '• ${issue.message}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        Semantics(
          identifier: 'corsair_decks_copy_text_button',
          child: TextButton(
            key: const ValueKey('corsair_decks_copy_text_button'),
            onPressed: () => _copyToClipboard(
              _controller.text,
              'Copied decklist to clipboard.',
            ),
            child: const Text('Copy Text'),
          ),
        ),
        Semantics(
          identifier: 'corsair_decks_import_export_close',
          child: TextButton(
            key: const ValueKey('corsair_decks_import_export_close'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ),
        Semantics(
          identifier: 'corsair_decks_apply_import_button',
          child: FilledButton(
            key: const ValueKey('corsair_decks_apply_import_button'),
            onPressed: () => _handleImport(_controller.text),
            child: const Text('Import'),
          ),
        ),
      ],
    );
  }
}
