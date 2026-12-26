import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_texts/tavern_texts.dart';

void main() {
  test('a form starts with the languages that the venue uses', () {
    expect(languagesOf(const []), {GuestLanguage.en, GuestLanguage.sl});
    expect(
      languagesOf([
        LocalizedText(const {'hr': 'Pivo'}),
        LocalizedText(const {'en': 'Beer', 'fr': 'Bière'}),
      ]),
      {GuestLanguage.en, GuestLanguage.sl, GuestLanguage.hr},
    );
  });

  test('editing keeps languages that no form shows', () {
    final editors = TextEditors(
      LocalizedText(const {'en': 'Beer', 'fr': 'Bière'}),
    );
    addTearDown(editors.dispose);
    editors.byLanguage[GuestLanguage.en]!.text = '  ';
    editors.byLanguage[GuestLanguage.de]!.text = ' Bier ';
    expect(editors.typed(.de), 'Bier');
    expect(editors.value, LocalizedText(const {'de': 'Bier', 'fr': 'Bière'}));
  });

  test('a text without any language is no text', () {
    final editors = TextEditors(null);
    addTearDown(editors.dispose);
    expect(editors.value, isNull);
  });

  test('names every language in both languages', () {
    expect(LanguageStrings.en.within(.de), 'in German');
    expect(LanguageStrings.sl.within(.de), 'v nemščini');
    expect(LanguageStrings.sl.add(.hr), 'Dodaj hrvaščino');
    for (final strings in LanguageStrings.values) {
      expect({
        for (final language in GuestLanguage.values) strings.add(language),
      }, hasLength(GuestLanguage.values.length));
    }
  });

  for (final (brightness, seed, size, scale) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844), 1.0),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800), 1.0),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568), 2.0),
  ]) {
    testWidgets('offers the other languages on $size, ${brightness.name}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final shown = {GuestLanguage.en, GuestLanguage.sl};
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            child: RealmPage(
              child: SingleChildScrollView(
                child: StatefulBuilder(
                  builder: (context, setState) => MoreLanguages(
                    prefix: 'test',
                    shown: shown,
                    onAdd: (language) => setState(() => shown.add(language)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      for (final language in ['de', 'it', 'hr']) {
        await tester.ensureVisible(find.byKey(ValueKey('test_add_$language')));
        await tester.tap(find.byKey(ValueKey('test_add_$language')));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('test_add_$language')), findsNothing);
      }
      expect(shown, GuestLanguage.values.toSet());
      expect(find.byType(Text), findsNothing);
    });
  }
}
