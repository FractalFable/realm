import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

const _button = ValueKey('tavern_board_takeaway_button');

void main() {
  late FakeOrderBoardRepository repository;
  setUp(() => repository = FakeOrderBoardRepository());

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildRealmTheme(
          VenueBranding(name: 'Example Venue', primaryColorArgb: color),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider(
            create: (_) => TakeawayCubit(repository, onRefused: () {})..start(),
            child: const TakeawayBar(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('pauses takeaway and takes orders again', (tester) async {
    await pump(tester);
    expect(find.text('Guests can order without a table.'), findsOneWidget);
    await tester.tap(find.byKey(_button));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paused.'), findsOneWidget);
    expect(repository.takeaway.isPaused, isTrue);

    repository.takeawayErrors.add(
      ApiError(code: .networkError, message: 'Offline.'),
    );
    await tester.tap(find.text('Take orders again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('We could not change this.'), findsOneWidget);
    expect(repository.takeaway.isPaused, isTrue);
    await tester.tap(find.text('Take orders again'));
    await tester.pumpAndSettle();
    expect(find.text('Guests can order without a table.'), findsOneWidget);
  });

  testWidgets('says when nobody can order anyway, and if it does not know', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.takeaway = const TakeawayDto(
      isVenueOpen: false,
      isPaused: false,
    );
    await pump(tester);
    expect(find.textContaining('Lokal je zaprt'), findsOneWidget);
    expect(find.text('Začasno ustavi'), findsOneWidget);
    repository.takeawayErrors.add(
      ApiError(code: .networkError, message: 'Offline.'),
    );
    await pump(tester);
    expect(find.text('Strežnik ni dosegljiv.'), findsOneWidget);
    expect(find.byKey(_button), findsNothing);
  });

  testWidgets('meets accessibility guidelines on phone and desktop', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (size, brightness, color, isPaused) in const [
      (Size(320, 568), Brightness.light, 0xFF6B2D5C, true),
      (Size(1280, 800), Brightness.dark, 0xFF1B5E20, true),
      (Size(390, 844), Brightness.dark, 0xFF6B2D5C, false),
    ]) {
      repository.takeaway = TakeawayDto(isVenueOpen: true, isPaused: isPaused);
      await tester.binding.setSurfaceSize(size);
      await pump(tester, brightness: brightness, color: color);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    semantics.dispose();
  });
}
