import 'dart:ui' as ui;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/card_chooser_dialog.dart';
import '../ui/scan_parts.dart';

/// Shows a [row] beside what stands in the [picture], and lets the player
/// correct it. Without a [row], they add one. Returns `null` if nothing changes,
/// and a `null` row if it should go.
Future<({MarketRow? row})?> showMarketRowDialog(
  BuildContext context, {
  required CardCatalog catalog,
  required MarketRow? row,
  required bool isOrder,
  required ScanArtBuilder? art,
  required ui.Image? picture,
}) => showRealmDialog<({MarketRow? row})>(
  context: context,
  // A tap beside the dialog would lose what the player has fixed.
  canDismiss: false,
  builder: (_) => _MarketRowDialog(
    catalog: catalog,
    row: row,
    isOrder: isOrder,
    art: art,
    // The dialog outlives the picture if somebody takes that away.
    picture: picture?.clone(),
  ),
);

class const _MarketRowDialog({
  required final CardCatalog catalog,
  required final MarketRow? row,
  required final bool isOrder,
  required final ScanArtBuilder? art,
  required final ui.Image? picture,
}) extends StatefulWidget {
  @override
  State<_MarketRowDialog> createState() => _MarketRowDialogState();
}

class _MarketRowDialogState extends State<_MarketRowDialog> {
  late String? _cardId = widget.row?.cardId;
  late int? _version = widget.row?.version;
  late int _copies = widget.row?.copies ?? 1;

  @override
  void dispose() {
    widget.picture?.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final id = await showCardChooserDialog(
      context,
      catalog: widget.catalog,
      suggested: [?_cardId, ...?widget.row?.others],
      isPossible: (_) => true,
      art: widget.art,
      picture: widget.picture,
      area: widget.row?.area,
    );
    if (id != null && mounted) setState(() => _cardId = id);
  }

  void _save() => Navigator.of(context).pop((
    row: MarketRow(
      cardId: _cardId,
      version: _version,
      copies: _copies,
      cents: widget.row?.cents,
      area: widget.row?.area,
      others: widget.row?.others ?? const [],
    ),
  ));

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final row = widget.row;
    final card = widget.catalog[_cardId ?? ''];
    final name = card?.nameWithId ?? _cardId;
    return RealmDialog(
      key: const ValueKey('corsair_market_row'),
      title: Text(row == null ? 'Add a Missing Card' : 'Is This Right?'),
      fillsWidth: true,
      content: Column(
        crossAxisAlignment: .stretch,
        mainAxisSize: .min,
        spacing: 16,
        children: [
          if ((widget.picture, row?.area) case (
            final picture?,
            final area?,
          )) ...[
            Text('Your Screenshot', style: texts.name),
            Align(
              alignment: .centerLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: area.height * 1.5),
                child: ScanPicture(picture: picture, area: area),
              ),
            ),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: .center,
            children: [
              if (card != null)
                SizedBox(
                  width: 64,
                  child: ScanCardFace(card: card, art: widget.art),
                ),
              Text(
                name ?? 'No card yet',
                key: const ValueKey('corsair_market_row_card'),
                style: texts.name,
              ),
              NamedButton(
                name: 'corsair_market_row_choose',
                label: name == null ? 'Choose the Card' : 'Another Card',
                onPressed: _choose,
              ),
            ],
          ),
          _number(
            'copies',
            'Copies',
            _copies,
            least: 1,
            (value) => _copies = value,
          ),
          _number(
            'version',
            'Version (0 if none is named)',
            _version ?? 0,
            least: 0,
            (value) => _version = value == 0 ? null : value,
          ),
        ],
      ),
      actions: [
        NamedButton(
          name: 'corsair_market_row_cancel',
          label: 'Cancel',
          kind: RealmButton.quiet,
          onPressed: () => Navigator.of(context).pop(),
        ),
        if (row != null)
          NamedButton(
            name: 'corsair_market_row_remove',
            label: 'Remove It',
            kind: RealmButton.quiet,
            onPressed: () => Navigator.of(context).pop((row: null)),
          ),
        NamedButton(
          name: 'corsair_market_row_save',
          label: row == null ? 'Add It' : 'This Is Right',
          kind: RealmButton.new,
          onPressed: _cardId == null || _copies < 1 ? null : _save,
        ),
      ],
    );
  }

  Widget _number(
    String part,
    String label,
    int value,
    ValueChanged<int> onChanged, {
    required int least,
  }) {
    Widget button(String way, String tooltip, IconData icon, int step) => named(
      'corsair_market_row_${part}_$way',
      (key) => RealmIconButton(
        key: key,
        tooltip: '$tooltip: $label',
        onPressed: step < 0 && value <= least || value + step > maxListedCopies
            ? null
            : () => setState(() => onChanged(value + step)),
        icon: Icon(icon),
      ),
    );
    return Row(
      children: [
        Expanded(child: Text(label)),
        button('less', 'One less', RealmIcons.minusCircle, -1),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 28),
          child: Text(
            '$value',
            key: ValueKey('corsair_market_row_$part'),
            textAlign: .center,
            style: context.texts.name,
          ),
        ),
        button('more', 'One more', RealmIcons.plusCircle, 1),
      ],
    );
  }
}
