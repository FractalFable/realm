import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'scan_parts.dart';

/// Lets the player say which card it is. Shows [suggested] first, and any card
/// that [isPossible] once they search. Returns its card ID, or `null`.
Future<String?> showCardChooserDialog(
  BuildContext context, {
  required CardCatalog catalog,
  required List<String> suggested,
  required bool Function(CardDefinition card) isPossible,
  required ScanArtBuilder? art,
  ui.Image? picture,
  Area? area,
}) => showRealmDialog<String>(
  context: context,
  builder: (_) => _CardChooserDialog(
    catalog: catalog,
    suggested: [for (final id in suggested) ?catalog[id]],
    isPossible: isPossible,
    art: art,
    picture: picture,
    area: area,
  ),
);

class const _CardChooserDialog({
  required final CardCatalog catalog,
  required final List<CardDefinition> suggested,
  required final bool Function(CardDefinition card) isPossible,
  required final ScanArtBuilder? art,
  required final ui.Image? picture,
  required final Area? area,
}) extends StatefulWidget {
  @override
  State<_CardChooserDialog> createState() => _CardChooserDialogState();
}

class _CardChooserDialogState extends State<_CardChooserDialog> {
  String _query = '';

  /// More would only be slow. A longer search finds the others.
  static const _most = 60;

  List<CardDefinition> get _found {
    final words = _query.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    if (words.isEmpty) return widget.suggested;
    return [
      for (final card in widget.catalog.manifest.cards)
        if (widget.isPossible(card) &&
            words.every(card.nameWithId.toLowerCase().contains))
          card,
    ].take(_most).toList();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final found = _found;
    final crop = switch ((widget.picture, widget.area)) {
      (final picture?, final area?) => SizedBox(
        height: 150,
        child: Align(
          alignment: .centerLeft,
          child: ScanPicture(picture: picture, area: area),
        ),
      ),
      _ => null,
    };
    return RealmDialog(
      key: const ValueKey('corsair_scan_chooser'),
      title: const Text('Which card is it?'),
      maxWidth: 720,
      fillsWidth: true,
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          ?crop,
          Semantics(
            identifier: 'corsair_scan_chooser_search',
            child: RealmTextField(
              key: const ValueKey('corsair_scan_chooser_search'),
              label: 'Search all cards',
              hint: 'Name or number',
              prefix: const Icon(RealmIcons.search),
              onChanged: (text) => setState(() => _query = text),
            ),
          ),
          if (found.isEmpty)
            Text(
              _query.trim().isEmpty
                  ? 'Type a part of its name or its number.'
                  : 'No card has this name or number.',
              style: texts.body,
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = math.max(2, constraints.maxWidth ~/ 130);
                final width =
                    (constraints.maxWidth - 10 * (columns - 1)) / columns;
                return Wrap(
                  spacing: 10,
                  runSpacing: 12,
                  children: [
                    for (final card in found)
                      SizedBox(
                        width: width - 0.01,
                        child: _Option(card: card, art: widget.art),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
      actions: [
        NamedButton(
          name: 'corsair_scan_chooser_cancel',
          label: 'Cancel',
          kind: RealmButton.quiet,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class const _Option({
  required final CardDefinition card,
  required final ScanArtBuilder? art,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_scan_choose_${card.id}',
    child: RealmPressable(
      key: ValueKey('corsair_scan_choose_${card.id}'),
      onPressed: () => Navigator.of(context).pop(card.id),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 4,
        children: [
          ScanCardFace(card: card, art: art),
          Text(card.nameWithId, textAlign: .center, style: context.texts.small),
        ],
      ),
    ),
  );
}
