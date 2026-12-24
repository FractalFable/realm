import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/tables_cubit.dart';
import '../print/table_cards.dart';
import '../repositories/table_repository.dart';
import 'floor_plan_dialog.dart';
import 'table_dialogs.dart';
import 'tables_strings.dart';

/// The venue's tables, for admins. Needs a [TablesCubit] above it.
class TablesScreen extends StatelessWidget {
  /// Creates the screen.
  const TablesScreen({
    required this.venueName,
    required this.link,
    required this.onPrint,
    super.key,
  });

  /// Goes on the cards.
  final String venueName;

  /// The address that a table's QR code opens.
  final Uri Function(TableDto table) link;

  /// Prints a page, or returns `false` if the browser does not allow it.
  final bool Function(String html) onPrint;

  @override
  Widget build(BuildContext context) {
    final strings = TablesStrings.of(context);
    return switch (context.watch<TablesCubit>().state) {
      TablesLoading() => Center(
        child: CircularProgressIndicator(semanticsLabel: strings.loading),
      ),
      TablesFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            _button(
              'retry_button',
              (key) => FilledButton(
                key: key,
                onPressed: context.read<TablesCubit>().load,
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
      ),
      TablesReady(:final list) => ListView(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: .stretch,
                children: _content(context, strings, list.tables),
              ),
            ),
          ),
        ],
      ),
    };
  }

  List<Widget> _content(
    BuildContext context,
    TablesStrings strings,
    List<TableDto> tables,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final zones = {for (final table in tables) table.zone};
    return [
      Wrap(
        alignment: .spaceBetween,
        crossAxisAlignment: .center,
        spacing: 16,
        runSpacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(strings.title, style: textTheme.headlineSmall),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _button(
                'refresh_button',
                (key) => IconButton(
                  key: key,
                  tooltip: strings.refresh,
                  icon: const Icon(Icons.refresh),
                  onPressed: () => _refresh(context),
                ),
              ),
              if (tables.isNotEmpty)
                _button(
                  'plan_button',
                  (key) => OutlinedButton.icon(
                    key: key,
                    icon: const Icon(Icons.map_outlined),
                    label: Text(strings.floorPlan),
                    onPressed: () => _editPlan(context, tables),
                  ),
                ),
              if (tables.isNotEmpty)
                _button(
                  'print_all_button',
                  (key) => OutlinedButton.icon(
                    key: key,
                    icon: const Icon(Icons.print_outlined),
                    label: Text(strings.printAll),
                    onPressed: () => _print(context, tables),
                  ),
                ),
              _button(
                'add_button',
                (key) => FilledButton.icon(
                  key: key,
                  icon: const Icon(Icons.add),
                  label: Text(strings.add),
                  onPressed: () => _edit(context, null),
                ),
              ),
            ],
          ),
        ],
      ),
      if (tables.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(strings.empty, textAlign: .center),
        ),
      for (final zone in zones) ...[
        // A venue without zones needs no headings.
        if (zones.length > 1 || zone != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Semantics(
              header: true,
              child: Text(zone ?? strings.noZone, style: textTheme.titleLarge),
            ),
          ),
        const Divider(height: 8),
        for (final table in tables)
          if (table.zone == zone)
            Row(
              key: ValueKey('table ${table.id}'),
              children: [
                Expanded(child: Text(table.name, style: textTheme.titleMedium)),
                _menu(context, strings, table),
              ],
            ),
      ],
    ];
  }

  Widget _menu(BuildContext context, TablesStrings strings, TableDto table) =>
      _button(
        'menu_${table.id}',
        (key) => PopupMenuButton<_Action>(
          key: key,
          tooltip: '${strings.actions}: ${table.name}',
          onSelected: (action) => _act(context, action, table),
          itemBuilder: (_) => [
            for (final (action, label) in [
              (_Action.print, strings.printCard),
              (_Action.edit, strings.edit),
              (_Action.newCode, strings.newCode),
              (_Action.delete, strings.delete),
            ])
              PopupMenuItem(
                key: ValueKey('tavern_tables_${action.name}'),
                value: action,
                child: Semantics(
                  identifier: 'tavern_tables_${action.name}',
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(action.icon),
                      Flexible(child: Text(label)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );

  Future<void> _act(
    BuildContext context,
    _Action action,
    TableDto table,
  ) async {
    final strings = TablesStrings.of(context);
    switch (action) {
      case .print:
        _print(context, [table]);
      case .edit:
        await _edit(context, table);
      case .newCode:
        if (await confirmAction(
              context,
              action: strings.newCode,
              name: table.name,
              text: strings.newCodeQuestion,
            ) &&
            context.mounted) {
          await _tell(context, (tables) => tables.renewCode(table.id));
        }
      case .delete:
        if (await confirmAction(
              context,
              action: strings.delete,
              name: table.name,
              text: strings.deleteQuestion,
            ) &&
            context.mounted) {
          await _tell(context, (tables) => tables.delete(table.id));
        }
    }
  }

  Future<void> _edit(BuildContext context, TableDto? table) {
    final cubit = context.read<TablesCubit>();
    final tables = switch (cubit.state) {
      TablesReady(:final list) => list.tables,
      _ => const <TableDto>[],
    };
    return editTable(
      context,
      table: table,
      zones: {for (final table in tables) ?table.zone}.toList(),
      send: (request) => cubit.change((tables) => tables.save(request)),
    );
  }

  Future<void> _editPlan(BuildContext context, List<TableDto> tables) {
    final cubit = context.read<TablesCubit>();
    return editFloorPlan(
      context,
      tables: tables,
      send: (request) => cubit.change((tables) => tables.savePlan(request)),
    );
  }

  void _print(BuildContext context, List<TableDto> tables) {
    final page = tableCardsPage(tables, venueName: venueName, link: link);
    if (!onPrint(page)) {
      _say(ScaffoldMessenger.of(context), TablesStrings.of(context).blocked);
    }
  }

  /// Makes a change that ends a code, and says so if it failed. The app itself deals with errors
  /// about the session.
  Future<void> _tell(
    BuildContext context,
    Future<ApiResult<void>> Function(TableRepository tables) change,
  ) async {
    final strings = TablesStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final result = await context.read<TablesCubit>().change(
      change,
      endsCode: true,
    );
    if (result.errorOrNull case final error?
        when error.code != .unauthorized && error.code != .forbidden) {
      _say(messenger, strings.explain(error));
    }
  }

  Future<void> _refresh(BuildContext context) async {
    final strings = TablesStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (await context.read<TablesCubit>().refresh() case final error?) {
      _say(messenger, strings.explain(error));
    }
  }
}

enum _Action {
  print(Icons.print_outlined),
  edit(Icons.edit_outlined),
  newCode(Icons.qr_code_2),
  delete(Icons.delete_outlined);

  const _Action(this.icon);

  final IconData icon;
}

/// Gives a control the same name for tests and for the browser.
Widget _button(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_tables_$id',
  child: build(ValueKey('tavern_tables_$id')),
);

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));
