import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../floor_table.dart';
import 'floor_legend.dart';
import 'floor_plan_view.dart';
import 'floor_strings.dart';
import 'table_look.dart';
import 'table_panel.dart';

/// Every table where it stands, with who has an open bill and who calls.
class FloorScreen extends StatefulWidget {
  /// Creates the screen.
  const FloorScreen({
    required this.open,
    required this.calls,
    required this.isLive,
    required this.hasFailed,
    required this.finishing,
    required this.onRetry,
    required this.onOpenBill,
    required this.onFinishCall,
    this.expected,
    this.tableAction,
    super.key,
  });

  /// The tables and their open bills, or `null` if they never arrived.
  final OpenBillsDto? open;

  /// The open calls, oldest first, or `null` if they never arrived.
  final List<TableCallDto>? calls;

  /// Whether changes arrive at once.
  final bool isLive;

  /// Whether the last fetch failed, so that this can be out of date.
  final bool hasFailed;

  /// The IDs of the calls that are being finished right now.
  final Set<String> finishing;

  /// Fetches everything again.
  final VoidCallback onRetry;

  /// Shows a bill.
  final ValueChanged<BillDto> onOpenBill;

  /// Finishes a call. Returns whether that worked.
  final Future<bool> Function(TableCallDto call) onFinishCall;

  /// Who has reserved a table, or `null` if guests cannot, or nobody knows.
  final ExpectedGuests? expected;

  /// Builds what else staff can do for a table, if anything.
  final Widget Function(BillTableDto table)? tableAction;

  @override
  State<FloorScreen> createState() => _FloorScreenState();
}

class _FloorScreenState extends State<FloorScreen> {
  String? _zone;
  String? _selectedId;
  final _panel = GlobalKey();

  /// Below this, the whole floor scrolls.
  static const _minHeight = 400.0;

  void _select(FloorTable table) => setState(() {
    _zone = table.zone;
    _selectedId = table.id;
    // On a screen so low that all of it scrolls, the panel can be out of sight.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_panel.currentContext case final panel?) {
        Scrollable.ensureVisible(panel);
      }
    });
  });

  Future<void> _finish(TableCallDto call, FloorStrings strings) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await widget.onFinishCall(call) && messenger.mounted) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${strings.table(call.table)}: ${strings.callFailed}',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = FloorStrings.of(context);
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final open = widget.open;
    final calls = widget.calls;
    // Without the calls, a table could look as if nobody there waits.
    final isLoaded = open != null && calls != null;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Semantics(
          header: true,
          child: Text(strings.title, style: textTheme.headlineSmall),
        ),
        const SizedBox(height: 8),
        if (isLoaded && (widget.hasFailed || !widget.isLive))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                widget.hasFailed ? strings.outdated : strings.offline,
                key: const ValueKey('tavern_floor_connection'),
                style: TextStyle(color: colorScheme.error),
              ),
            ),
          ),
        Expanded(
          child: isLoaded
              ? _floor(
                  FloorTable.all(open, calls, widget.expected),
                  calls,
                  strings,
                )
              : Center(child: _waiting(strings)),
        ),
      ],
    );
  }

  Widget _waiting(FloorStrings strings) => widget.hasFailed
      ? Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.unreachable, textAlign: .center),
            control(
              'retry_button',
              (key) => FilledButton(
                key: key,
                onPressed: widget.onRetry,
                child: Text(strings.retry),
              ),
            ),
          ],
        )
      : CircularProgressIndicator(semanticsLabel: strings.loading);

  Widget _floor(
    List<FloorTable> tables,
    List<TableCallDto> calls,
    FloorStrings strings,
  ) {
    if (tables.isEmpty) {
      return Center(child: Text(strings.empty, textAlign: .center));
    }
    final zones = {for (final table in tables) table.zone}.toList();
    // Admins can rename or delete a zone meanwhile.
    final zone = zones.contains(_zone) ? _zone : zones.first;
    final here = [
      for (final table in tables)
        if (table.zone == zone) table,
    ];
    final selected = here.where((table) => table.id == _selectedId).firstOrNull;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = max(_minHeight, constraints.maxHeight);
        return SingleChildScrollView(
          child: SizedBox(
            height: height,
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                if (calls.isNotEmpty) _calling(calls, tables, strings),
                if (zones.length > 1) _zones(zones, zone, strings),
                Expanded(child: _tables(here, selected, strings)),
                ConstrainedBox(
                  key: _panel,
                  // The plan stays in sight.
                  constraints: BoxConstraints(maxHeight: height / 2),
                  child: selected == null
                      ? SingleChildScrollView(
                          child: FloorLegend(
                            hasReservations: widget.expected != null,
                          ),
                        )
                      : TablePanel(
                          table: selected,
                          action: widget.tableAction?.call(selected.table),
                          now: widget.expected?.now,
                          finishing: widget.finishing,
                          onOpenBill: widget.onOpenBill,
                          onDone: (call) => unawaited(_finish(call, strings)),
                          onClose: () => setState(() => _selectedId = null),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Leads to every table that calls, also in another zone, the longest wait
  /// first.
  Widget _calling(
    List<TableCallDto> calls,
    List<FloorTable> tables,
    FloorStrings strings,
  ) {
    final known = {for (final table in tables) table.table.table: table};
    return SingleChildScrollView(
      key: const ValueKey('tavern_floor_calling'),
      scrollDirection: .horizontal,
      child: Row(
        spacing: 8,
        children: [
          Text(strings.calling, style: Theme.of(context).textTheme.titleSmall),
          for (final table in {for (final call in calls) call.table})
            KeyedSubtree(
              key: ValueKey(table),
              child: control(
                'calling_${known[table]?.id ?? table.name}',
                (key) => ActionChip(
                  key: key,
                  avatar: Icon(TableLook.calling.icon),
                  label: Text(strings.table(table)),
                  // The calls can know a new or renamed table sooner.
                  onPressed: () => switch (known[table]) {
                    null => widget.onRetry(),
                    final table => _select(table),
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _zones(List<String?> zones, String? shown, FloorStrings strings) =>
      SingleChildScrollView(
        scrollDirection: .horizontal,
        child: Row(
          spacing: 8,
          children: [
            for (final (index, zone) in zones.indexed)
              control(
                'zone_$index',
                (key) => ChoiceChip(
                  key: key,
                  label: Text(zone ?? strings.noZone),
                  selected: zone == shown,
                  onSelected: (_) => setState(() {
                    _zone = zone;
                    _selectedId = null;
                  }),
                ),
              ),
          ],
        ),
      );

  Widget _tables(
    List<FloorTable> tables,
    FloorTable? selected,
    FloorStrings strings,
  ) {
    final placed = [
      for (final table in tables)
        if (table.table.spot != null) table,
    ];
    final others = [
      for (final table in tables)
        if (table.table.spot == null) table,
    ];
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            if (placed.isNotEmpty)
              FloorPlanView(
                tables: placed,
                selectedId: selected?.id,
                height: constraints.maxHeight,
                onSelect: _select,
              ),
            if (placed.isNotEmpty && others.isNotEmpty)
              Text(
                strings.notOnPlan,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            if (others.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final table in others)
                    SizedBox(
                      key: ValueKey('other ${table.id}'),
                      width: 96,
                      height: 64,
                      child: TableTile(
                        table: table,
                        isSelected: table.id == selected?.id,
                        onTap: () => _select(table),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
