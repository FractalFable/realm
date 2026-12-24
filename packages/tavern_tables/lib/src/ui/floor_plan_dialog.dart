import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/floor_plan_cubit.dart';
import 'floor_plan_canvas.dart';
import 'table_dialogs.dart';
import 'tables_strings.dart';

/// Lets an admin arrange [tables] on the whole screen, and saves that with
/// [send]. It stays open until that has worked.
Future<void> editFloorPlan(
  BuildContext context, {
  required List<TableDto> tables,
  required Future<ApiResult<void>> Function(SavePlanRequest request) send,
}) => showDialog(
  context: context,
  barrierDismissible: false,
  builder: (_) => BlocProvider(
    create: (_) => FloorPlanCubit(tables),
    child: _FloorPlanDialog(send: send),
  ),
);

class _FloorPlanDialog extends StatefulWidget {
  const _FloorPlanDialog({required this.send});

  final Future<ApiResult<void>> Function(SavePlanRequest request) send;

  @override
  State<_FloorPlanDialog> createState() => _FloorPlanDialogState();
}

class _FloorPlanDialogState extends State<_FloorPlanDialog> {
  bool _isBusy = false;
  ApiError? _error;

  Future<void> _save(Map<String, TableSpot?> changes) async {
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final result = await widget.send(SavePlanRequest(changes));
    if (!mounted) {
      return;
    }
    final isRefused = switch (result.errorOrNull?.code) {
      .unauthorized || .forbidden => true,
      _ => false,
    };
    // Someone who is no longer an admin has nothing to save here.
    if (result.isOk || isRefused) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context);
      }
      return;
    }
    context.read<FloorPlanCubit>().saveFailed(changes.keys);
    setState(() {
      _isBusy = false;
      _error = result.errorOrNull;
    });
  }

  Future<void> _askToDiscard() async {
    final strings = TablesStrings.of(context);
    if (await confirmAction(
          context,
          action: strings.discard,
          name: strings.floorPlan,
          text: strings.discardQuestion,
        ) &&
        mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = TablesStrings.of(context);
    final state = context.watch<FloorPlanCubit>().state;
    final changes = state.changes;
    final error = _error;
    return PopScope(
      canPop: !_isBusy && changes.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && !_isBusy) {
          await _askToDiscard();
        }
      },
      child: Dialog.fullscreen(
        key: const ValueKey('tavern_tables_plan_dialog'),
        child: Scaffold(
          appBar: AppBar(
            leading: _control(
              'plan_close_button',
              (key) => IconButton(
                key: key,
                tooltip: strings.close,
                icon: const Icon(Icons.close),
                onPressed: _isBusy ? null : () => Navigator.maybePop(context),
              ),
            ),
            title: Text(strings.floorPlan),
            actions: [
              _control(
                'plan_save_button',
                (key) => FilledButton(
                  key: key,
                  onPressed: _isBusy || changes.isEmpty
                      ? null
                      : () => _save(changes),
                  child: Text(_isBusy ? strings.loading : strings.save),
                ),
              ),
              const SizedBox(width: 16),
            ],
          ),
          body: _Locked(
            isLocked: _isBusy,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  if (error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        strings.explain(error),
                        key: const ValueKey('tavern_tables_plan_error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (state.zones.length > 1) _zones(strings, state),
                  Expanded(child: _content(strings, state)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _zones(TablesStrings strings, FloorPlanState state) =>
      SingleChildScrollView(
        scrollDirection: .horizontal,
        child: Row(
          spacing: 8,
          children: [
            for (final (index, zone) in state.zones.indexed)
              _control(
                'plan_zone_$index',
                (key) => ChoiceChip(
                  key: key,
                  label: Text(zone ?? strings.noZone),
                  selected: zone == state.zone,
                  onSelected: (_) =>
                      context.read<FloorPlanCubit>().showZone(zone),
                ),
              ),
          ],
        ),
      );

  Widget _content(TablesStrings strings, FloorPlanState state) => LayoutBuilder(
    builder: (context, constraints) {
      final panel = Column(
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          if (state.unplaced.isNotEmpty) _tray(strings, state.unplaced),
          if (state.selected case final table?)
            _TableControls(table: table, spot: state.placed[table]!)
          else
            Text(strings.planHint),
        ],
      );
      if (constraints.maxWidth < 900) {
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            const FloorPlanCanvas(),
            const SizedBox(height: 16),
            panel,
          ],
        );
      }
      return Row(
        crossAxisAlignment: .start,
        spacing: 24,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              // Scrolls if the window is too low for the smallest plan.
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight < 384
                          ? 384
                          : constraints.maxHeight,
                    ),
                    child: const FloorPlanCanvas(),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: 280, child: SingleChildScrollView(child: panel)),
        ],
      );
    },
  );

  Widget _tray(TablesStrings strings, List<TableDto> tables) => Column(
    crossAxisAlignment: .start,
    spacing: 8,
    children: [
      Text(strings.notOnPlan, style: Theme.of(context).textTheme.titleSmall),
      Wrap(
        spacing: 8,
        children: [
          for (final table in tables)
            _control(
              'plan_place_${table.id}',
              (key) => ActionChip(
                key: key,
                avatar: const Icon(Icons.add),
                label: Text(table.name),
                onPressed: () => context.read<FloorPlanCubit>().place(table),
              ),
            ),
        ],
      ),
    ],
  );
}

/// Keeps fingers and keys away from [child], so that nothing changes that would
/// not be saved.
class _Locked extends StatelessWidget {
  const _Locked({required this.isLocked, required this.child});

  final bool isLocked;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    excluding: isLocked,
    child: AbsorbPointer(absorbing: isLocked, child: child),
  );
}

/// Changes the chosen table without dragging, such as with a screen reader.
class _TableControls extends StatelessWidget {
  const _TableControls({required this.table, required this.spot});

  final TableDto table;
  final TableSpot spot;

  @override
  Widget build(BuildContext context) {
    final strings = TablesStrings.of(context);
    final cubit = context.read<FloorPlanCubit>();
    // Off where it would change nothing, such as at a wall.
    Widget step(String id, String label, IconData icon, TableSpot next) =>
        _control(
          'plan_$id',
          (key) => IconButton(
            key: key,
            tooltip: label,
            icon: Icon(icon),
            onPressed: next.onPlan == spot
                ? null
                : () => cubit.put(table, next),
          ),
        );
    Widget row(String label, List<Widget> steps) => Row(
      children: [
        Expanded(child: Text(label)),
        ...steps,
      ],
    );
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            table.name,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        row(strings.move, [
          step(
            'left',
            strings.left,
            Icons.arrow_back,
            spot.copyWith(x: spot.x - 1),
          ),
          step(
            'up',
            strings.up,
            Icons.arrow_upward,
            spot.copyWith(y: spot.y - 1),
          ),
          step(
            'down',
            strings.down,
            Icons.arrow_downward,
            spot.copyWith(y: spot.y + 1),
          ),
          step(
            'right',
            strings.right,
            Icons.arrow_forward,
            spot.copyWith(x: spot.x + 1),
          ),
        ]),
        row(strings.width, [
          step(
            'narrower',
            strings.narrower,
            Icons.remove,
            spot.copyWith(width: spot.width - 1),
          ),
          Text('${spot.width}'),
          step(
            'wider',
            strings.wider,
            Icons.add,
            spot.copyWith(width: spot.width + 1),
          ),
        ]),
        row(strings.length, [
          step(
            'shorter',
            strings.shorter,
            Icons.remove,
            spot.copyWith(height: spot.height - 1),
          ),
          Text('${spot.height}'),
          step(
            'longer',
            strings.longer,
            Icons.add,
            spot.copyWith(height: spot.height + 1),
          ),
        ]),
        _control(
          'plan_round',
          (key) => SwitchListTile(
            key: key,
            contentPadding: .zero,
            title: Text(strings.round),
            value: spot.shape == .round,
            onChanged: (isRound) => cubit.put(
              table,
              spot.copyWith(shape: isRound ? .round : .rectangle),
            ),
          ),
        ),
        _control(
          'plan_remove',
          (key) => OutlinedButton.icon(
            key: key,
            icon: const Icon(Icons.remove_circle_outline),
            label: Text(strings.takeOff),
            onPressed: () => cubit.remove(table),
          ),
        ),
      ],
    );
  }
}

/// Gives a control the same name for tests and for the browser.
Widget _control(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_tables_$id',
  child: build(ValueKey('tavern_tables_$id')),
);
