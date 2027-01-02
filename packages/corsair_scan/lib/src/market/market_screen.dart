import 'dart:async';
import 'dart:typed_data';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../reading/pasted_pictures.dart'
    if (dart.library.js_interop) '../reading/pasted_pictures_web.dart';
import '../ui/deck_scan_dialog.dart' show PickPicture;
import '../ui/scan_parts.dart';
import 'market_comparison.dart';
import 'market_cubit.dart';
import 'market_group_card.dart';
import 'market_row_dialog.dart';
import 'market_state.dart';

/// Takes what the player has ordered on Cardmarket off their wants lists. Both
/// come from screenshots.
///
/// Expects a [MarketCubit] above it in the widget tree.
class const MarketScreen({
  required final CardCatalog catalog,
  required final PickPicture pick,
  required final VoidCallback onBack,
  final ScanArtBuilder? art,
  super.key,
}) extends StatefulWidget {
  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  late final VoidCallback _stopListening;

  @override
  void initState() {
    super.initState();
    _stopListening = listenForPictures((bytes) {
      if (mounted) _add(bytes);
    });
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  void _add(Uint8List? bytes) =>
      context.read<MarketCubit>().add(bytes, widget.catalog);

  Future<void> _pick() async {
    final file = await widget.pick();
    if (file != null && mounted) _add(file.bytes);
  }

  Future<void> _edit(MarketGroup group, PlacedRow? placed) async {
    final cubit = context.read<MarketCubit>();
    final shots = cubit.state.shots;
    final correction = await showMarketRowDialog(
      context,
      catalog: widget.catalog,
      row: placed?.row,
      isOrder: group.kind == .order,
      art: widget.art,
      picture: shots
          .whereType<ShotReady>()
          .where((shot) => shot.id == placed?.place.shot)
          .firstOrNull
          ?.picture,
    );
    if (correction == null || cubit.isClosed) return;
    if (placed != null) {
      cubit.correct(placed.place, correction.row);
    } else if (correction.row case final row?) {
      cubit.addRow(group, row);
    }
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return CardMentionPage(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .fromLTRB(4, 4, 16, 0),
            child: Row(
              children: [
                named(
                  'corsair_market_back',
                  (key) => RealmIconButton(
                    key: key,
                    tooltip: 'Back to your lists',
                    onPressed: widget.onBack,
                    icon: const Icon(RealmIcons.arrowLeft),
                  ),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Orders and Wants Lists', style: texts.heading),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: BlocBuilder<MarketCubit, MarketState>(
              builder: (context, state) => SingleChildScrollView(
                key: const ValueKey('corsair_market_scroll'),
                padding: const .fromLTRB(16, 12, 16, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1500),
                    child: _content(context, state),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, MarketState state) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final cubit = context.read<MarketCubit>();
    final groups = groupShots(state.shots, order: state.order);
    final orders = [
      for (final group in groups)
        if (group.kind == .order) group,
    ];
    final lists = [
      for (final group in groups)
        if (group.kind == .wants) group,
    ];
    final comparison = compareOrders(groups, isShared: state.isShared);
    final reading = state.shots.whereType<ShotReading>().length;
    final hint = switch ((orders.isEmpty, lists.isEmpty)) {
      _ when reading > 0 => null,
      (true, true) => null,
      (false, true) => 'Now add a screenshot of a wants list.',
      (true, false) => 'Now add screenshots of what you ordered.',
      (false, false) => null,
    };
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        Text(
          'Add screenshots of your orders and your wants lists on Cardmarket. '
          'You see what can go from each list, and which numbers to lower.',
          style: texts.body,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: .center,
          children: [
            NamedButton(
              name: 'corsair_market_pick',
              label: 'Add a Screenshot',
              kind: RealmButton.new,
              onPressed: _pick,
              icon: RealmIcons.image,
            ),
            if (state.shots.isNotEmpty)
              NamedButton(
                name: 'corsair_market_clear',
                label: 'Start Over',
                kind: RealmButton.quiet,
                onPressed: () => unawaited(_clear(context, cubit)),
                icon: RealmIcons.delete,
              ),
          ],
        ),
        Text(
          '${canDropPictures ? 'You can also paste them with Ctrl+V, or drop them here.' : 'You can also paste them with Ctrl+V.'} '
          'If an order is too long for one screenshot, add the others right '
          'after it, from top to bottom. They stay on this device.',
          style: texts.small.copyWith(color: colors.inkSoft),
        ),
        if (reading > 0)
          Row(
            key: const ValueKey('corsair_market_reading'),
            spacing: 12,
            children: [
              const RealmSpinner(size: 22),
              Flexible(
                child: Semantics(
                  liveRegion: true,
                  child: Text('Reading ${counted(reading, 'screenshot')}...'),
                ),
              ),
            ],
          ),
        for (final shot in state.shots.whereType<ShotFailed>())
          _Problem(
            key: ValueKey('corsair_market_failed_${shot.id}'),
            shot: shot,
            onClose: () => cubit.remove([shot.id]),
          ),
        if (hint != null)
          Text(
            hint,
            key: const ValueKey('corsair_market_hint'),
            style: texts.name,
          ),
        if (lists.length > 1)
          _Sharing(
            isShared: state.isShared,
            onChanged: (isShared) => cubit.setShared(isShared: isShared),
          ),
        _Columns([
          for (final (i, list) in lists.indexed)
            MarketGroupCard(
              key: ValueKey('corsair_market_list_${list.shots.first}'),
              name: 'list_$i',
              title: 'Wants List ${i + 1}',
              group: list,
              catalog: widget.catalog,
              results: comparison.wants,
              onEdit: (placed) => unawaited(_edit(list, placed)),
              onRemove: () => cubit.remove(list.shots),
              onMoveUp: i == 0
                  ? null
                  : () => cubit.moveBefore(list, lists[i - 1]),
            ),
          for (final (i, order) in orders.indexed)
            MarketGroupCard(
              key: ValueKey('corsair_market_order_${order.shots.first}'),
              name: 'order_$i',
              title: 'Order ${i + 1}',
              group: order,
              catalog: widget.catalog,
              results: null,
              onEdit: (placed) => unawaited(_edit(order, placed)),
              onRemove: () => cubit.remove(order.shots),
              onMoveUp: null,
            ),
        ]),
        if (orders.isNotEmpty &&
            lists.isNotEmpty &&
            comparison.unused.isNotEmpty)
          UnusedCards(copies: comparison.unused, catalog: widget.catalog),
      ],
    );
  }

  Future<void> _clear(BuildContext context, MarketCubit cubit) async {
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        title: const Text('Start over?'),
        content: const Text(
          'This takes all screenshots away, with what you have corrected.',
        ),
        actions: [
          NamedButton(
            name: 'corsair_market_clear_cancel',
            label: 'Cancel',
            kind: RealmButton.quiet,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          NamedButton(
            name: 'corsair_market_clear_confirm',
            label: 'Start Over',
            kind: RealmButton.danger,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if ((isSure ?? false) && !cubit.isClosed) cubit.clear();
  }
}

/// [children] in two columns where there is room, from left to right.
class const _Columns(final List<Widget> children) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = constraints.maxWidth >= 1000 * scale ? 2 : 1;
      return Row(
        crossAxisAlignment: .start,
        spacing: 16,
        children: [
          for (var column = 0; column < columns; column++)
            Expanded(
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: [
                  for (final (i, child) in children.indexed)
                    if (i % columns == column) child,
                ],
              ),
            ),
        ],
      );
    },
  );
}

class const _Problem({
  required final ShotFailed shot,
  required final VoidCallback onClose,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(
            shot.problem,
            style: context.texts.body.copyWith(color: context.colors.danger),
          ),
        ),
      ),
      named(
        'corsair_market_failed_close_${shot.id}',
        (key) => RealmIconButton(
          key: key,
          tooltip: 'Close this message',
          onPressed: onClose,
          icon: const Icon(RealmIcons.close),
        ),
      ),
    ],
  );
}

/// Whether the decks behind the lists share their cards.
class const _Sharing({
  required final bool isShared,
  required final ValueChanged<bool> onChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return Column(
      crossAxisAlignment: .start,
      spacing: 6,
      children: [
        Text('If a card is on several lists', style: texts.name),
        RealmSegments<bool>(
          segments: const [
            RealmSegment(
              value: false,
              key: ValueKey('corsair_market_own'),
              identifier: 'corsair_market_own',
              child: Text('Each Needs Its Own'),
            ),
            RealmSegment(
              value: true,
              key: ValueKey('corsair_market_shared'),
              identifier: 'corsair_market_shared',
              child: Text('They Share It'),
            ),
          ],
          selected: isShared,
          onSelected: onChanged,
        ),
        Text(
          isShared
              ? 'You move cards between your decks, so you buy only as many as '
                    'the list that wants the most.'
              : 'Each ordered card counts for one list, the first that wants '
                    'it.',
          style: texts.small,
        ),
      ],
    );
  }
}
