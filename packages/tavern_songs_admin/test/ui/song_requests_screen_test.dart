import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';

import '../sample.dart';

void main() {
  late FakeSongRequestRepository repository;
  setUp(
    () => repository = FakeSongRequestRepository([
      sample('First', artist: 'The Examples'),
      sample('Second'),
      sample('Done', status: .declined),
    ]),
  );

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = SongRequestsCubit(repository, onRefused: () {});
    addTearDown(() => unawaited(cubit.close()));
    unawaited(cubit.refresh());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: const SongRequestsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('staff play a song, and put it back', (tester) async {
    await pump(tester);
    expect(find.text('The Examples'), findsOneWidget);
    expect(find.text('Table 12 · Terrace · 20:15'), findsNWidgets(2));
    expect(top(tester, 'First'), lessThan(top(tester, 'Second')));
    expect(top(tester, 'Second'), lessThan(top(tester, 'Done')));

    await tap(tester, 'played id of First');
    expect(repository.requests.first.status, SongRequestStatus.played);
    expect(find.text('Played · Table 12 · Terrace · 20:15'), findsOneWidget);
    expect(top(tester, 'Second'), lessThan(top(tester, 'First')));
    await tap(tester, 'waiting id of First');
    expect(top(tester, 'First'), lessThan(top(tester, 'Second')));
  });

  testWidgets('says when a decision did not arrive', (tester) async {
    await pump(tester);
    repository.errors.addAll([offline, offline]);
    await tap(tester, 'declined id of First');
    expect(find.textContaining('Try again'), findsOneWidget);
    expect(find.textContaining('out of date'), findsOneWidget);
    expect(find.text('First'), findsOneWidget);
  });

  testWidgets('has something to say without songs, or a server', (
    tester,
  ) async {
    repository.requests.clear();
    repository.errors.add(offline);
    await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'tavern_songs_retry_button');
    expect(find.textContaining('Nobody has asked'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('Glasbene želje'), findsOneWidget);
  });

  testWidgets('has room for large Slovenian text on a small phone', (
    tester,
  ) async {
    tester.platformDispatcher
      ..localeTestValue = const Locale('sl')
      ..textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pump(tester, size: const Size(320, 568)); // Fails if it overflows.
    expect(find.text('Zavrni'), findsWidgets);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.light, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      repository.requests.insert(
        0,
        sample(('Long ' * 16).trim(), artist: 'x' * 80),
      );
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
