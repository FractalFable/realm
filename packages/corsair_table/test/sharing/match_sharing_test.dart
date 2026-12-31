import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:web_socket/testing.dart';
import 'package:web_socket/web_socket.dart';

void main() {
  late AppStorage storage;
  late ValueNotifier<bool> isSignedIn;
  late FakeSharedMatchRepository server;
  late MatchSharing sharing;
  late TableCubit table;
  late List<WebSocket> lines;

  setUp(() {
    storage = MemoryAppStorage();
    isSignedIn = ValueNotifier(true);
    lines = [];
    server = FakeSharedMatchRepository()
      ..onOpen = (_) async {
        final (device, end) = fakes();
        lines.add(end);
        return device;
      };
    sharing = MatchSharing(
      storage,
      server,
      session: isSignedIn,
      isSignedIn: () => isSignedIn.value,
    );
    table = TableCubit(catalog: buildStarterCatalog());
    addTearDown(isSignedIn.dispose);
    addTearDown(sharing.dispose);
    addTearDown(table.close);
  });

  Future<void> pump(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await table.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      botDeck: buildStarterDeck(.blue),
      seed: 7,
    );
    await tester.pumpWidget(
      MatchSharingScope(
        sharing: sharing,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          home: BlocProvider.value(
            value: table,
            child: SharesMatch(
              child: GameTableScreen(
                onBack: () {},
                onOpenSettings: (_) => _settings++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(280, 653), Size(1280, 800)]) {
    testWidgets('says who watches, at $size', (tester) async {
      _settings = 0;
      await pump(tester, size);
      expect(find.byIcon(RealmIcons.eye), findsNothing);

      lines.single.sendText(jsonEncode(const WatchersMessage(2).toJson()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('2 people are watching this match'), findsOneWidget);
      expect(find.byIcon(RealmIcons.eye), findsOneWidget);
      // Not in steps of 5 seconds: the border of the board rests for less.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('corsair_table_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('corsair_watchers')));
      await tester.pumpAndSettle();
      expect(_settings, 1);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  }

  testWidgets('sends the table when nobody sees the page any more', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 800));
    final heard = <String>[];
    lines.single.events.listen((event) {
      if (event case TextDataReceived(:final text)) heard.add(text);
    });
    await tester.pumpAndSettle();
    bool isTable(String text) => text.startsWith('{"type":"table"');
    expect(heard, isNot(contains(predicate(isTable))));
    const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump();
    expect(heard.where(isTable), hasLength(1));
    const [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('sends the table of a match that opens where nobody sees it', (
    tester,
  ) async {
    sharing.isOn = false;
    await pump(tester, const Size(1280, 800));
    const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    final heard = <String>[];
    server.onOpen = (_) async {
      final (device, end) = fakes();
      end.events.listen((event) {
        if (event case TextDataReceived(:final text)) heard.add(text);
      });
      return device;
    };
    sharing.isOn = true;
    // A page that nobody sees draws nothing.
    tester.binding.buildOwner!.buildScope(tester.binding.rootElement!);
    await tester.pump(const Duration(seconds: 1));
    const [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    expect(heard.where((it) => it.startsWith('{"type":"table"')), isNotEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('stops at once when the player does not want it, or signs out', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 800));
    expect(lines, hasLength(1));
    sharing.isOn = false;
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(await lines.single.events.last, isA<CloseReceived>());

    sharing.isOn = true;
    await tester.pumpAndSettle();
    expect(lines, hasLength(2));
    isSignedIn.value = false;
    await tester.pumpAndSettle(const Duration(seconds: 1));
    isSignedIn.value = true;
    await tester.pumpAndSettle();
    expect(lines, hasLength(3));

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  test('the choice is remembered', () {
    expect(sharing.isOn, isTrue);
    sharing.isOn = false;
    MatchSharing again() => MatchSharing(
      storage,
      server,
      session: isSignedIn,
      isSignedIn: () => true,
    );
    final off = again();
    addTearDown(off.dispose);
    expect(off.isOn, isFalse);
    expect(off.isSharing, isFalse);
    sharing.isOn = true;
    final on = again();
    addTearDown(on.dispose);
    expect(on.isSharing, isTrue);
  });
}

int _settings = 0;
