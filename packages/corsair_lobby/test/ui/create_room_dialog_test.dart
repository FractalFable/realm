import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  Future<void> pumpHost(
    WidgetTester tester, {
    required void Function(CreateRoomDraft? draft) onResult,
    String? initialTitle,
    RoomVisibility initialVisibility = .publicRoom,
    bool initialAllowSpectators = true,
    Brightness brightness = .light,
    int seedColorArgb = 0xFF0E6BA8,
    Size viewport = const Size(390, 844),
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Arena',
          primaryColorArgb: seedColorArgb,
        ),
        brightness: brightness,
        home: RealmPage(
          child: Builder(
            builder: (context) => Center(
              child: RealmButton(
                key: const ValueKey('open_create_room'),
                onPressed: () async {
                  final draft = await showCreateRoomDialog(
                    context,
                    initialTitle: initialTitle,
                    initialVisibility: initialVisibility,
                    initialAllowSpectators: initialAllowSpectators,
                  );
                  onResult(draft);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_create_room')));
    await tester.pumpAndSettle();
  }

  test('roomVisibilityDescription returns distinct non-empty copy', () {
    final descriptions = [
      for (final visibility in RoomVisibility.values)
        roomVisibilityDescription(visibility),
    ];
    for (final description in descriptions) {
      expect(description.trim(), isNotEmpty);
    }
    expect(descriptions.toSet(), hasLength(RoomVisibility.values.length));
  });

  test('validateCreateRoomTitle enforces required and max-length rules', () {
    expect(validateCreateRoomTitle(null), 'Enter a room title.');
    expect(validateCreateRoomTitle(''), 'Enter a room title.');
    expect(validateCreateRoomTitle('   \t\n  '), 'Enter a room title.');
    expect(validateCreateRoomTitle('Harbor Duel'), isNull);

    final exactMax = 'a' * createRoomTitleMaxLength;
    expect(validateCreateRoomTitle(exactMax), isNull);
    expect(validateCreateRoomTitle('  $exactMax  '), isNull);

    final overMax = 'a' * (createRoomTitleMaxLength + 1);
    expect(
      validateCreateRoomTitle(overMax),
      'Room title must be $createRoomTitleMaxLength characters or fewer.',
    );
  });

  testWidgets('renders default state and live room preview', (tester) async {
    await pumpHost(tester, onResult: (_) {});

    expect(
      find.byKey(const ValueKey('corsair_lobby_create_dialog')),
      findsOneWidget,
    );
    expect(find.text('0/$createRoomTitleMaxLength characters'), findsOneWidget);
    expect(find.text(roomVisibilityDescription(.publicRoom)), findsOneWidget);
    expect(
      find.text('Let other players watch this match live.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('corsair_lobby_create_preview')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('corsair_lobby_create_preview_title')),
          )
          .data,
      'Untitled Room',
    );
    expect(find.text('Public listing'), findsOneWidget);
    expect(find.text('Spectators allowed'), findsOneWidget);
  });

  testWidgets(
    'shows validation error on empty submit, clears via preset, and submits',
    (tester) async {
      CreateRoomDraft? result;
      await pumpHost(tester, onResult: (draft) => result = draft);

      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_create_confirm_button')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('corsair_lobby_create_dialog')),
        findsOneWidget,
      );
      expect(find.text('Enter a room title.'), findsOneWidget);

      final preset = createRoomTitlePresets[1];
      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_title_preset_1')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Enter a room title.'), findsNothing);
      expect(
        find.text('${preset.length}/$createRoomTitleMaxLength characters'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('corsair_lobby_create_preview_title')),
            )
            .data,
        preset,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_create_confirm_button')),
      );
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.title, preset);
      expect(result!.visibility, RoomVisibility.publicRoom);
      expect(result!.allowSpectators, isTrue);
    },
  );

  testWidgets(
    'updates preview live on edits, trims title, and returns configured draft',
    (tester) async {
      CreateRoomDraft? result;
      await pumpHost(tester, onResult: (draft) => result = draft);

      await tester.enterText(
        find.byKey(const ValueKey('corsair_lobby_room_title_field')),
        '  Evening Duel  ',
      );
      await tester.tap(find.text('Private'));
      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_allow_spectators_switch')),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('corsair_lobby_create_preview_title')),
            )
            .data,
        'Evening Duel',
      );
      expect(
        find.text(roomVisibilityDescription(.privateRoom)),
        findsOneWidget,
      );
      expect(find.text('Invite code only'), findsOneWidget);
      expect(
        find.text('Only seated players can open the match table.'),
        findsOneWidget,
      );
      expect(find.text('Spectators off'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_create_confirm_button')),
      );
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.title, 'Evening Duel');
      expect(result!.visibility, RoomVisibility.privateRoom);
      expect(result!.allowSpectators, isFalse);
    },
  );

  testWidgets(
    'pre-populates controls from initial values and returns null on cancel',
    (tester) async {
      var called = false;
      CreateRoomDraft? result;
      await pumpHost(
        tester,
        initialTitle: 'Deck Testing',
        initialVisibility: .privateRoom,
        initialAllowSpectators: false,
        onResult: (draft) {
          called = true;
          result = draft;
        },
      );

      expect(
        find.text(
          '${'Deck Testing'.length}/$createRoomTitleMaxLength characters',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('corsair_lobby_create_preview_title')),
            )
            .data,
        'Deck Testing',
      );
      expect(find.text('Invite code only'), findsOneWidget);
      expect(find.text('Spectators off'), findsOneWidget);
      expect(
        tester
            .widget<RealmChip>(
              find.byKey(const ValueKey('corsair_lobby_title_preset_1')),
            )
            .selected,
        isTrue,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_create_cancel_button')),
      );
      await tester.pumpAndSettle();

      expect(called, isTrue);
      expect(result, isNull);
    },
  );

  const layoutCases = <(String, Brightness, int, Size)>[
    ('light_ocean_compact', .light, 0xFF0E6BA8, Size(390, 844)),
    ('dark_ocean_expanded', .dark, 0xFF0E6BA8, Size(1280, 800)),
    ('light_crimson_expanded', .light, 0xFF8B2635, Size(1280, 800)),
    ('dark_crimson_compact', .dark, 0xFF8B2635, Size(390, 844)),
  ];

  for (final (label, brightness, seed, size) in layoutCases) {
    testWidgets('renders cleanly in $label without overflow', (tester) async {
      await pumpHost(
        tester,
        initialTitle: 'Practice Match',
        brightness: brightness,
        seedColorArgb: seed,
        viewport: size,
        onResult: (_) {},
      );

      expect(
        find.byKey(const ValueKey('corsair_lobby_create_dialog')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('corsair_lobby_create_preview')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'satisfies Flutter accessibility guidelines in ${brightness.name} mode',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await pumpHost(tester, brightness: brightness, onResult: (_) {});
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      },
    );
  }
}
