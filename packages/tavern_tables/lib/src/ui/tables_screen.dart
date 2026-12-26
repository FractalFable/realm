import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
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
        child: RealmSpinner(semanticsLabel: strings.loading),
      ),
      TablesFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            _button(
              'retry_button',
              (key) => RealmButton(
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
    final texts = context.texts;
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
            child: Text(strings.title, style: texts.heading),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _button(
                'refresh_button',
                (key) => RealmIconButton(
                  key: key,
                  tooltip: strings.refresh,
                  icon: const Icon(RealmIcons.refresh),
                  onPressed: () => _refresh(context),
                ),
              ),
              if (tables.isNotEmpty)
                _button(
                  'plan_button',
                  (key) => RealmButton.outline(
                    key: key,
                    icon: const Icon(RealmIcons.map),
                    child: Text(strings.floorPlan),
                    onPressed: () => _editPlan(context, tables),
                  ),
                ),
              if (tables.isNotEmpty)
                _button(
                  'print_all_button',
                  (key) => RealmButton.outline(
                    key: key,
                    icon: const Icon(RealmIcons.printer),
                    child: Text(strings.printAll),
                    onPressed: () => _print(context, tables),
                  ),
                ),
              _button(
                'add_button',
                (key) => RealmButton(
                  key: key,
                  icon: const Icon(RealmIcons.add),
                  child: Text(strings.add),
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
              child: Text(zone ?? strings.noZone, style: texts.heading),
            ),
          ),
        const RealmDivider(space: 8),
        for (final table in tables)
          if (table.zone == zone)
            Row(
              key: ValueKey('table ${table.id}'),
              children: [
                Expanded(child: Text(table.name, style: texts.name)),
                _menu(context, strings, table),
              ],
            ),
      ],
    ];
  }

  Widget _menu(BuildContext context, TablesStrings strings, TableDto table) =>
      _button(
        'menu_${table.id}',
        (key) => RealmMenuButton<_Action>(
          key: key,
          tooltip: '${strings.actions}: ${table.name}',
          onSelected: (action) => _act(context, action, table),
          options: [
            for (final (action, label) in [
              (_Action.print, strings.printCard),
              (_Action.edit, strings.edit),
              (_Action.newCode, strings.newCode),
              (_Action.delete, strings.delete),
            ])
              RealmOption(
                key: ValueKey('tavern_tables_${action.name}'),
                value: action,
                identifier: 'tavern_tables_${action.name}',
                icon: Icon(action.icon),
                child: Text(label),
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
      _say(RealmToasts.of(context), TablesStrings.of(context).blocked);
    }
  }

  /// Makes a change that ends a code, and says so if it failed. The app itself deals with errors
  /// about the session.
  Future<void> _tell(
    BuildContext context,
    Future<ApiResult<void>> Function(TableRepository tables) change,
  ) async {
    final strings = TablesStrings.of(context);
    final toasts = RealmToasts.of(context);
    final result = await context.read<TablesCubit>().change(
      change,
      endsCode: true,
    );
    if (result.errorOrNull case final error?
        when error.code != .unauthorized && error.code != .forbidden) {
      _say(toasts, strings.explain(error));
    }
  }

  Future<void> _refresh(BuildContext context) async {
    final strings = TablesStrings.of(context);
    final toasts = RealmToasts.of(context);
    if (await context.read<TablesCubit>().refresh() case final error?) {
      _say(toasts, strings.explain(error));
    }
  }
}

enum _Action {
  print(RealmIcons.printer),
  edit(RealmIcons.edit),
  newCode(RealmIcons.qrCode),
  delete(RealmIcons.delete);

  const _Action(this.icon);

  final IconData icon;
}

/// Gives a control the same name for tests and for the browser.
Widget _button(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_tables_$id',
  child: build(ValueKey('tavern_tables_$id')),
);

void _say(RealmToasts toasts, String text) => toasts.show(text);
