import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';

/// A password that is fine, and that the fake server accepts.
const goodPassword = 'kava ob petih';

const _orders = AuthGate(
  heading: Text('Example Venue'),
  child: Scaffold(
    appBar: PreferredSize(
      preferredSize: Size.fromHeight(56),
      child: SignedInBar(),
    ),
    body: Text('Orders'),
  ),
);

/// Shows [home] in a small app, the way the staff app does.
Future<SessionCubit> pumpStaffApp(
  WidgetTester tester,
  FakeAuthRepository repository, {
  Widget home = _orders,
  Map<String, WidgetBuilder> pages = const {},
  String? initialRoute,
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = const Size(390, 844),
  DateTime Function() clock = DateTime.now,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final cubit = SessionCubit(repository, clock: clock);
  addTearDown(cubit.close);
  unawaited(cubit.load());
  await tester.pumpWidget(
    RepositoryProvider<AuthRepository>.value(
      value: repository,
      child: BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          theme: buildRealmTheme(
            AppBranding(name: 'Example Venue', primaryColorArgb: seed),
            brightness: brightness,
          ),
          routes: {'/': (_) => home, ...pages},
          initialRoute: initialRoute,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return cubit;
}

Finder byKey(String key) => find.byKey(ValueKey(key));

Future<void> enter(WidgetTester tester, String field, String text) =>
    tester.enterText(byKey('tavern_auth_${field}_field'), text);

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(byKey(key));
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

Future<void> submit(WidgetTester tester) =>
    tap(tester, 'tavern_auth_submit_button');

Future<void> expectAccessible(WidgetTester tester) async {
  for (final guideline in [
    textContrastGuideline,
    androidTapTargetGuideline,
    iOSTapTargetGuideline,
    labeledTapTargetGuideline,
  ]) {
    await expectLater(tester, meetsGuideline(guideline));
  }
}
