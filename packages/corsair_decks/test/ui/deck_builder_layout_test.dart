import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  final catalog = buildDefaultCorsairCatalog();

  Future<DeckBuilderCubit> pumpBuilder(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cubit = DeckBuilderCubit(
      repository: FakeDeckRepository(
        catalog: catalog,
        clock: () => DateTime.utc(2026, 12, 24, 12),
      ),
      catalog: catalog,
    );
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Arena',
          primaryColorArgb: 0xFF1565C0,
        ),
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: DeckBuilderScreen(
              catalog: catalog,
              onPlaySolo: (_) {},
              onSelectForOnline: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  testWidgets('counts the filters, and removes each with a tap', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    // So high that no chip is cut off where the sheet scrolls.
    final cubit = await pumpBuilder(tester, size: const Size(390, 1100));
    DeckBuilderReady state() => cubit.state as DeckBuilderReady;
    expect(find.text('Filters'), findsOneWidget);

    await tester.tap(_key('corsair_decks_filters_button'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_type_character'));
    await tester.ensureVisible(_key('corsair_decks_keyword_evasive'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_keyword_evasive'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(_key('corsair_decks_filters_done'));
    await tester.pumpAndSettle();
    expect(find.text('Filters (2)'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    await tester.tap(_key('corsair_decks_active_type'));
    await tester.pumpAndSettle();
    expect(find.text('Filters (1)'), findsOneWidget);
    expect(state().typeFilter, isNull);
    expect(state().keywordFilter, CardKeyword.evasive);
    expect(_key('corsair_decks_active_type'), findsNothing);

    await tester.tap(_key('corsair_decks_filters_button'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_filters_clear'));
    await tester.pumpAndSettle();
    expect(state().keywordFilter, isNull);
    semantics.dispose();
  });
}
