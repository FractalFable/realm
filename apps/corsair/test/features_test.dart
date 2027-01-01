import 'dart:convert';
import 'dart:io';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair/src/features.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/testing.dart';

/// Has the list at once. The real one never comes while time stands still.
class _Bundle(final String list) extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => key == AppFeatures.asset
      ? ByteData.sublistView(utf8.encode(list))
      : await rootBundle.load(key);
}

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealmFonts);

  test('each line of the list can be read by players', () {
    final file = File('features.md').readAsStringSync();
    final groups = AppFeatures.parse(file);
    expect(groups.first.title, 'Easy to Miss');
    expect(groups.first.features.first.name, contains('mouse wheel'));
    expect(
      groups.map((group) => group.title),
      isNot(contains(contains('Owner'))),
    );
    final features = [for (final group in groups) ...group.features];
    expect(features.length, greaterThan(150));
    for (final AppFeature(:name, :text) in features) {
      expect('$name $text', isNot(matches(RegExp(r'\*\*|[|`]|\d{4}-\d\d'))));
    }
    for (final (index, group) in groups.indexed) {
      expect(
        group.features.isNotEmpty || groups[index + 1].isPart,
        isTrue,
        reason: group.title,
      );
    }
  });

  test('the build puts the list into the app', () async {
    expect(
      await rootBundle.loadString(AppFeatures.asset),
      File('features.md').readAsStringSync(),
    );
  });

  test('an entry of another form is refused', () {
    for (final line in [
      '- **Dice**: roll them.',
      '| a | b | c |',
      '| a | b | c | soon |',
      '* **Dice**: roll them. (2027-01-01)',
      '  - **Dice**: roll them. (2027-01-01)',
      '1. Dice',
      '- **Dice**: roll them. (2027-01-01)\nor not.',
    ]) {
      expect(
        () => AppFeatures.parse('## New\n\n$line'),
        throwsFormatException,
        reason: line,
      );
    }
  });

  const list =
      'For developers.\n\n## Easy to Miss\n\n'
      '| Do this | Where | What happens | Since |\n| :--- | :--- | :--- | :--- |\n'
      '| Turn the wheel | Table | Takes Energy | 2027-01-01 |\n\n'
      '## Settings\n\nOpen them.\n\n### Sound\n\nFor the trash, a KO, and counters.\n\n'
      '- **Volume**: how loud. (2027-01-01)\n\n'
      '### Window\n\n- **Fullscreen**: for a Leader. (2027-01-01)\n\n'
      '## For the Owner of a Server\n\n- **Invites**: links. (2027-01-01)\n';

  test('it has the words of the cards', () {
    final groups = AppFeatures.parse(
      list,
      words: const GameWords(
        energy: 'Mana',
        leader: 'Captain',
        trash: 'Grave',
        knockedOut: 'Sunk',
        counter: 'Parry',
      ),
    );
    expect(groups.map((group) => group.title), [
      'Easy to Miss',
      'Settings',
      'Sound',
      'Window',
    ]);
    expect(groups.first.features.single.text, 'Takes Mana. (Table)');
    expect(groups.last.features.single.text, 'for a Captain.');
    expect(groups[1].about, 'Open them.');
    expect(groups[2].about, 'For the grave, a Sunk, and parrys.');
  });

  test('a search keeps the headings above what it finds', () {
    final groups = AppFeatures.parse(list);
    List<String> find(String search) => [
      for (final group in AppFeatures.find(groups, search)) group.title,
    ];
    expect(find('  '), hasLength(4));
    expect(find('LOUD vol'), ['Settings', 'Sound']);
    expect(find('fullscreen'), ['Settings', 'Window']);
    expect(find('settings'), ['Settings', 'Sound', 'Window']);
    expect(find('sound'), ['Settings', 'Sound']);
    expect(find('sound fullscreen'), isEmpty);
    expect(find('wheel'), ['Easy to Miss']);
    expect(find('wheel loud'), isEmpty);
  });

  for (final (size, textScale, brightness) in [
    (const Size(1280, 800), 1.0, Brightness.light),
    (const Size(360, 740), 2.0, Brightness.dark),
  ]) {
    testWidgets('players find it in the settings, $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _Bundle(File('features.md').readAsStringSync()),
          child: CorsairApp(
            brightness: brightness,
            dependencies: CorsairDependencies.offline(
              catalogRepository: const FakeCatalogRepository(),
              storage: MemoryAppStorage(),
              branding: AppBranding(
                name: 'Example',
                primaryColorArgb: 0xFF1565C0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final name in ['settings_button', 'settings_features']) {
        await tester.ensureVisible(_key(name));
        await tester.pumpAndSettle();
        await tester.tap(_key(name));
        await tester.pumpAndSettle();
      }
      expect(_key('features_page'), findsOneWidget);
      expect(find.text('Easy to Miss'), findsOneWidget);

      await tester.enterText(_key('features_search'), 'mouse wheel');
      await tester.pumpAndSettle();
      expect(find.text('Easy to Miss'), findsOneWidget);
      expect(find.text('Apps and Updates'), findsNothing);
      await tester.enterText(_key('features_search'), 'no such thing');
      await tester.pumpAndSettle();
      expect(find.text('Nothing found.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
