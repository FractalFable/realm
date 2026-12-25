import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_songs/src/ui/songs_strings.dart';
import 'package:tavern_songs/tavern_songs.dart';

void main() {
  late FakeSongRepository repository;
  setUp(
    () => repository = FakeSongRepository([
      MySongDto(
        song: SongDto(title: 'Old Song', artist: 'The Examples'),
        status: .played,
      ),
    ]),
  );

  Finder key(String name) => find.byKey(ValueKey('tavern_songs_$name'));

  Future<SongsCubit> pump(
    WidgetTester tester, {
    String? tableCode,
    bool needsVenueCode = false,
    String language = 'en',
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = SongsCubit(
      repository,
      tableCode: tableCode ?? TableCode.random().value,
      needsVenueCode: needsVenueCode,
    );
    unawaited(cubit.refresh());
    addTearDown(() => unawaited(cubit.close()));
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          theme: buildRealmTheme(
            AppBranding(name: 'Example Venue', primaryColorArgb: seed),
            brightness: brightness,
          ),
          home: Scaffold(body: SongsButton(languageCode: language)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('a guest asks for a song', (tester) async {
    final cubit = await pump(tester, needsVenueCode: true);
    await tap(tester, 'button');
    expect(find.text('Old Song'), findsOneWidget);
    expect(find.text('The Examples · Played'), findsOneWidget);

    await tap(tester, 'send_button');
    expect(find.textContaining('name of the song'), findsOneWidget);
    expect(find.textContaining('four characters'), findsOneWidget);
    await tester.enterText(key('title_field'), 'New Song');
    await tester.enterText(key('code_field'), '7kq4');
    await tap(tester, 'send_button');
    expect(find.text('Our staff have your wish.'), findsOneWidget);
    expect(find.text('New Song'), findsOneWidget); // The field is empty again.
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.text('7kq4'), findsOneWidget);
    await tap(tester, 'back_button');
    expect(key('button'), findsOneWidget);
    unawaited(cubit.close());
  });

  testWidgets('keeps the text of a song that was refused', (tester) async {
    await pump(tester);
    await tap(tester, 'button');
    await tester.enterText(key('title_field'), 'x' * 81);
    await tester.pump();
    expect(find.textContaining('short text'), findsOneWidget);
    await tester.enterText(key('title_field'), 'New Song');
    repository.errors.add(ApiError(code: .conflict, message: 'Full.'));
    await tap(tester, 'send_button');
    expect(find.textContaining('waiting for 3 songs'), findsOneWidget);
    expect(find.text('New Song'), findsOneWidget);
    await tap(tester, 'back_button');
    await tap(tester, 'button');
    expect(find.textContaining('waiting for 3 songs'), findsNothing);
  });

  testWidgets('is not there without a table', (tester) async {
    await pump(tester, tableCode: '?');
    expect(key('button'), findsNothing);
  });

  testWidgets('speaks Slovenian', (tester) async {
    await pump(tester, language: 'sl');
    await tap(tester, 'button');
    expect(find.text('The Examples · Predvajano'), findsOneWidget);
  });

  testWidgets('fits on a small phone in every language', (tester) async {
    for (final GuestLanguage(:name) in GuestLanguage.values) {
      final strings = SongsStrings.fromCode(name);
      expect(strings.name, name);
      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        language: name,
        needsVenueCode: true,
        size: const Size(320, 568),
      );
      await tap(tester, 'button');
      await tester.ensureVisible(key('send_button'));
      await tap(tester, 'send_button');
      expect(find.text(strings.noSong), findsOneWidget);
      expect(find.text(strings.badCode), findsOneWidget);
    }
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.light, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await pump(
        tester,
        needsVenueCode: true,
        brightness: brightness,
        seed: seed,
        size: size,
      );
      await check();
      await tap(tester, 'button');
      await tester.enterText(key('title_field'), 'x' * 81);
      await tester.pumpAndSettle();
      await check();
      semantics.dispose();
    });
  }
}
