import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart' show printPage;
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_tables/tavern_tables.dart';

/// The tables section, for admins.
class TableEditing extends StatelessWidget {
  /// Creates the section. It needs a [TableRepository] above it.
  const TableEditing({required this.venueName, super.key});

  /// Goes on the printed cards.
  final String venueName;

  @override
  Widget build(BuildContext context) {
    // Answers can come after the person has left this section.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final tables = TablesCubit(
          context.read<TableRepository>(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(tables.load());
        return tables;
      },
      child: TablesScreen(
        venueName: venueName,
        // The guest app is at the root of the same address.
        link: (table) => Uri.base.resolve('/t/${table.code.value}'),
        onPrint: printPage,
      ),
    );
  }
}
