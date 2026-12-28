import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';

const phone = Size(390, 844);
const desktop = Size(1280, 800);

/// Real phones with their text sizes, of which the last two leave little room.
const phones = [
  (phone, 1.0),
  (Size(667, 375), 1.0),
  (Size(667, 375), 2.0),
  (Size(320, 568), 2.0),
];

Finder key(String name) => find.byKey(ValueKey('tavern_bills_$name'));

/// Shows the bills of [repository], with a live connection.
Future<void> pumpBills(
  WidgetTester tester,
  FakeBillRepository repository, {
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = phone,
  double textScale = 1,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final cubit = BillsCubit(repository, onRefused: () {})..start();
  repository.say(const LiveConnected());
  await tester.pumpWidget(
    RealmApp(
      title: 'Example Realm',
      key: UniqueKey(),
      branding: VenueBranding(name: 'Example Venue', primaryColorArgb: seed),
      brightness: brightness,
      home: RealmPage(
        child: BlocProvider(create: (_) => cubit, child: const BillsScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Scrolls to the control and taps on it.
Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// Runs [check] in light and dark, with two brands, on a phone and a desktop,
/// and checks the accessibility guidelines each time.
Future<void> checkEverywhere(
  WidgetTester tester,
  FakeBillRepository repository,
  Future<void> Function() check,
) async {
  final semantics = tester.ensureSemantics();
  for (final size in [phone, desktop]) {
    for (final brightness in Brightness.values) {
      for (final seed in [0xFF6B2D5C, 0xFF00695C]) {
        await pumpBills(
          tester,
          repository,
          brightness: brightness,
          seed: seed,
          size: size,
        );
        await check();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    }
  }
  semantics.dispose();
}
