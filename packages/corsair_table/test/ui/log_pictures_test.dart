import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_preview.dart';
import 'package:corsair_table/src/ui/log_picture.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

final _toggle = _key('corsair_log_pictures_button');
final _pictures = find.byType(LogPicture);

void main() {
  final catalog = buildStarterCatalog();
  final cards = catalog.byId.values.toList();
  final leader = cards.firstWhere((card) => card.type == .leader);
  final [one, two, ...] = [
    for (final card in cards)
      if (card.type == .character) card,
  ];

  GameLogEntry entry(String message, {int sequence = 1}) => GameLogEntry(
    sequence: sequence,
    turnNumber: 1 + sequence ~/ 6,
    actor: .p1,
    type: 'attackDeclared',
    kind: 'attack',
    message: message,
  );

  Future<void> pump(
    WidgetTester tester,
    List<GameLogEntry> entries, {
    AppStorage? storage,
    String p2Handle = 'Beta',
    Size size = const Size(1400, 900),
    double width = 396,
    double textScale = 1,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: CardPreviewHost(
            child: Align(
              alignment: .centerRight,
              child: SizedBox(
                width: width,
                child: ActionLogSheet(
                  entries: entries,
                  p1Handle: 'Alpha',
                  p2Handle: p2Handle,
                  words: const GameWords(),
                  viewerSeat: .p1,
                  cards: LogCards(catalog: catalog),
                  storage: storage,
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> shown(WidgetTester tester) => [
    for (final picture in tester.widgetList<LogPicture>(_pictures))
      picture.card.definition.id,
  ];

  testWidgets('the button changes names to pictures and back, and the device '
      'remembers it', (tester) async {
    final storage = MemoryAppStorage();
    final entries = [
      entry(
        "P1 attacked P2's ${one.name} (${one.id}, 5000) with "
        '${two.nameWithId}, not Nobody (ZZ99-999).',
      ),
    ];
    await pump(tester, entries, storage: storage);
    expect(_pictures, findsNothing);
    final names =
        "You attacked Beta's ${one.name} (${one.id}, 5000) with "
        '${two.nameWithId}, not Nobody (ZZ99-999).';
    expect(find.text(names), findsOneWidget);

    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(shown(tester), [one.id, two.id]);
    // The power is not on the small picture, and an unknown card has none.
    expect(
      find.text(
        "You attacked Beta's \uFFFC 5000 with \uFFFC, not Nobody (ZZ99-999).",
      ),
      findsOneWidget,
    );
    for (final card in [one, two]) {
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(card.nameWithId))),
        findsWidgets,
      );
    }

    // The next match.
    await tester.pumpWidget(const SizedBox());
    await pump(tester, entries, storage: storage);
    expect(shown(tester), [one.id, two.id]);

    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(find.text(names), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, entries, storage: storage);
    expect(_pictures, findsNothing);
  });

  testWidgets('a player who is called after a card keeps the name', (
    tester,
  ) async {
    await pump(tester, [
      entry("P2's ${one.nameWithId} attacked."),
    ], p2Handle: leader.nameWithId);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(shown(tester), [one.id]);
    expect(
      find.text("${leader.nameWithId}'s \uFFFC attacked."),
      findsOneWidget,
    );
  });

  testWidgets('a picture gets large below the mouse, and opens with a tap', (
    tester,
  ) async {
    await pump(tester, [
      entry('P1 played ${one.nameWithId} and ${two.nameWithId}.'),
    ]);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final preview = _key('corsair_card_preview');
    for (final (i, card) in [one, two].indexed) {
      await mouse.moveTo(tester.getCenter(_pictures.at(i)));
      await tester.pump(CardPreviewHost.delay);
      await tester.pump();
      expect(tester.widget<CardPreview>(preview).card.definition, card);
      // The log stays in sight.
      expect(
        tester.getRect(preview).right,
        lessThanOrEqualTo(tester.getRect(_key('corsair_action_log_list')).left),
      );
    }
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(preview, findsNothing);

    await tester.tap(_pictures.last);
    await tester.pumpAndSettle();
    expect(_key('corsair_card_inspector_dialog'), findsOneWidget);
    expect(find.text(two.name), findsWidgets);
  });

  testWidgets('whoever selects a text with pictures copies the names', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await pump(tester, [
      entry('P1 played ${one.nameWithId} and ${two.nameWithId} now.'),
    ]);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    final text = tester.getRect(find.textContaining('You played'));
    final mouse = await tester.startGesture(text.topLeft, kind: .mouse);
    await tester.pump();
    await mouse.moveTo(text.bottomRight);
    await tester.pump();
    await mouse.up();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      copied!.replaceAll(RegExp(r'\s+'), ' '),
      'You played ${one.nameWithId} and ${two.nameWithId} now.',
    );
  });

  for (final (brightness, seed, size, scale) in const [
    (Brightness.light, 0xFF6B2D5C, Size(280, 653), 1.0),
    (Brightness.dark, 0xFF1D4ED8, Size(390, 844), 1.3),
    (Brightness.dark, 0xFF1D4ED8, Size(1400, 900), 1.0),
  ]) {
    testWidgets('a long log with pictures stays at its end at $size', (
      tester,
    ) async {
      final entries = [
        for (var i = 1; i <= 40; i++)
          entry(
            'P1 attacked ${one.nameWithId}, ${two.nameWithId}, and '
            '${leader.nameWithId} with ${two.nameWithId}.',
            sequence: i,
          ),
      ];
      await pump(
        tester,
        entries,
        size: size,
        width: size.width < 396 ? size.width : 396,
        textScale: scale,
        brightness: brightness,
        seed: seed,
      );
      for (var i = 0; i < 2; i++) {
        await tester.tap(_toggle);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('#40').hitTestable(), findsOneWidget);
        expect(_key('corsair_log_jump_latest'), findsNothing);
      }
      await tester.tap(_toggle);
      await tester.pumpAndSettle();
      final list = tester.getRect(_key('corsair_action_log_list'));
      for (final element in _pictures.evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        expect(rect.left, greaterThanOrEqualTo(list.left));
        expect(rect.right, lessThanOrEqualTo(list.right));
      }
    });
  }

  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    testWidgets('the log of a match has pictures at $size', (tester) async {
      final storage = MemoryAppStorage();
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startGoldfish(playerDeck: buildStarterDeck(.red), seed: 5);
      await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
      await cubit.submitAction(const MulliganAction(keepHand: true));
      for (var i = 0; i < 4; i++) {
        await cubit.endTurn();
      }
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(storage: storage),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_combat_log'));
      await tester.pumpAndSettle();
      await tester.tap(_toggle);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_pictures, findsWidgets);
      // Closed and opened again.
      await tester.tap(_key('corsair_action_log_close'));
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_combat_log'));
      await tester.pumpAndSettle();
      expect(_pictures, findsWidgets);
    });
  }
}
