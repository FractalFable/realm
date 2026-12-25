import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_checklists/tavern_checklists.dart';

import '../sample.dart';

void main() {
  late FakeChecklistRepository repository;
  setUp(() => repository = FakeChecklistRepository());

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(800, 1200),
    bool isAdmin = true,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = ChecklistsCubit(
      repository,
      onRefused: () {},
      clock: () => DateTime(2026, 6, 17, 16, 30),
    );
    addTearDown(() => unawaited(cubit.close()));
    unawaited(cubit.refresh());
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          theme: buildRealmTheme(
            AppBranding(name: 'Example Venue', primaryColorArgb: seed),
            brightness: brightness,
          ),
          home: Scaffold(body: ChecklistsScreen(isAdmin: isAdmin)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(ValueKey('tavern_checklists_$name'));
  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('deletes a list only after a question', (tester) async {
    repository.checklists.addAll([
      sample('Opening'),
      sample('Deep clean', days: {.monday}),
    ]);
    await pump(tester);
    await tap(tester, 'menu_Deep clean');
    await tap(tester, 'delete');
    await tap(tester, 'cancel_button');
    expect(repository.checklists, hasLength(2));
    await tap(tester, 'menu_Deep clean');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(repository.checklists.single.name, 'Opening');
    repository.errors.add(ApiError(code: .notFound, message: 'Gone.'));
    await tap(tester, 'menu_Opening');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('already'), findsNothing);
    expect(find.text('Someone else has deleted this.'), findsOneWidget);
  });

  testWidgets('others cannot change anything', (tester) async {
    repository.checklists.addAll([
      sample('Opening'),
      sample('Deep clean', days: {.monday}),
    ]);
    await pump(tester, isAdmin: false);
    for (final name in ['add_button', 'menu_Opening', 'menu_Deep clean']) {
      expect(key(name), findsNothing);
    }
  });
}
