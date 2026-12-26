import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_events_admin/tavern_events_admin.dart';

import '../sample_events.dart';
import 'pump_events.dart';

void main() {
  late FakeEventAdminRepository repository;
  late FakePhotoPicker picker;
  setUp(() {
    repository = sampleRepository();
    picker = FakePhotoPicker();
  });

  testWidgets('adds a gallery with photos', (tester) async {
    await pumpEvents(tester, repository, picker: picker);
    expect(find.text('2 photos'), findsOneWidget);
    expect(find.text('0 photos · Hidden from guests'), findsOneWidget);
    await tap(tester, 'add_gallery');
    await tester.enterText(control('title_en_field'), 'Friday');
    await tap(tester, 'save_button');
    await tap(tester, 'gallery_new-1');
    expect(find.textContaining('once it has photos'), findsOneWidget);
    picker.files = List.filled(3, const FakePhotoFile());
    await tap(tester, 'add_photos');
    expect(picker.wasMultiple, isTrue);
    expect(control('upload_dialog'), findsNothing);
    expect(find.text('3 / 60'), findsOneWidget);
    expect(repository.galleries.first.photos, hasLength(3));
  });

  testWidgets('shows how far it is, and what did not work', (tester) async {
    await pumpEvents(tester, repository, picker: picker);
    await tap(tester, 'gallery_autumn');
    picker.files = const [
      FakePhotoFile(isReadable: false),
      FakePhotoFile(),
      FakePhotoFile(),
    ];
    final answer = Completer<void>();
    repository
      ..delay = answer.future
      ..errors.addAll([null, full]);
    await tester.tap(control('add_photos'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1 of 3 done'), findsOneWidget);
    expect(control('close_button'), findsNothing);
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('cannot read one file'), findsOneWidget);
    expect(find.textContaining('no room for more'), findsOneWidget);
    expect(find.text('1 of 3 added.'), findsOneWidget);
    await tap(tester, 'close_button');
    expect(find.text('3 / 60'), findsOneWidget);
  });

  testWidgets('does nothing if no photo is chosen', (tester) async {
    await pumpEvents(tester, repository, picker: picker);
    await tap(tester, 'gallery_autumn');
    picker.files = const [];
    await tap(tester, 'add_photos');
    expect(control('upload_dialog'), findsNothing);
    expect(find.text('2 / 60'), findsOneWidget);
  });

  testWidgets('takes no more photos when it is full', (tester) async {
    repository.galleries = [
      gallery(
        'all',
        'Full',
        photos: [
          for (var i = 0; i < maxGalleryPhotos; i++)
            .new(id: 'p$i', width: 4, height: 3),
        ],
      ),
    ];
    await pumpEvents(tester, repository);
    await tap(tester, 'gallery_all');
    final button = tester.widget<RealmButton>(control('add_photos'));
    expect(button.onPressed, isNull);
  });

  testWidgets('changes and deletes', (tester) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'gallery_autumn');
    await tap(tester, 'delete_photo_a1');
    await tap(tester, 'cancel_button');
    expect(repository.galleries.first.photos, hasLength(2));
    await tap(tester, 'delete_photo_a1');
    await tap(tester, 'confirm_button');
    expect(repository.galleries.first.photos.single.id, 'a2');
    await tap(tester, 'edit_gallery');
    await tap(tester, 'published_switch');
    await tap(tester, 'save_button');
    expect(find.text('1 / 60 · Hidden from guests'), findsOneWidget);
    await tap(tester, 'delete_gallery');
    repository.errors.add(offline);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'delete_gallery');
    await tap(tester, 'confirm_button');
    expect(control('gallery_autumn'), findsNothing);
    expect(control('gallery_empty'), findsOneWidget); // Back on the list.
  });

  testWidgets('says so when someone else deleted the gallery', (tester) async {
    final cubit = await pumpEvents(tester, repository);
    await tap(tester, 'gallery_autumn');
    repository.galleries = [];
    await cubit.refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('This gallery is not here'), findsOneWidget);
    await tap(tester, 'back_button');
    expect(control('add_gallery'), findsOneWidget);
  });

  testWidgets('says so when it cannot show a change', (tester) async {
    await pumpEvents(tester, repository, picker: picker);
    await tap(tester, 'gallery_autumn');
    repository.errors.addAll([null, offline]);
    await tap(tester, 'add_photos');
    expect(find.textContaining('could not reach'), findsOneWidget);
    expect(find.textContaining('This gallery is not here'), findsNothing);
    await tap(tester, 'retry_button');
    expect(find.text('3 / 60'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpEvents(tester, repository, picker: picker);
    expect(find.text('Fotografij: 2'), findsOneWidget);
    await tap(tester, 'gallery_autumn');
    picker.files = const [FakePhotoFile(isReadable: false)];
    await tap(tester, 'add_photos');
    expect(find.textContaining('Izpuščenih: 1.'), findsOneWidget);
  });

  for (final (brightness, seed, size) in looks) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpEvents(
        tester,
        repository,
        picker: picker,
        brightness: brightness,
        seed: seed,
        size: size,
      );
      await scrollTo(tester, 'gallery_empty');
      await expectAccessible(tester);
      await tap(tester, 'gallery_autumn');
      await expectAccessible(tester);
      picker.files = const [FakePhotoFile(isReadable: false)];
      await tap(tester, 'add_photos');
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}
