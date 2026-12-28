import 'package:corsair_backup/corsair_backup.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../example_part.dart';

/// In a file of its own, because the real letters of the other tests are so thin
/// that their edges count as their color.
void main() {
  for (final (brightness, color) in const [
    (Brightness.light, 0xFF1565C0),
    (Brightness.dark, 0xFF6B2D5C),
  ]) {
    testWidgets('can be read in ${brightness.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      final files = FakeBackupFiles();
      await tester.pumpWidget(
        RealmApp(
          title: 'Example',
          branding: AppBranding(name: 'Example', primaryColorArgb: color),
          brightness: brightness,
          home: Builder(
            builder: (context) => Center(
              child: RealmButton(
                onPressed: () => showBackupDialog(
                  context,
                  parts: [
                    ExamplePart('one', {'a'}),
                  ],
                  files: files,
                  onRestored: () {},
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String name) async {
        final button = find.byKey(ValueKey('corsair_backup_$name'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await tap('save');
      files.picked = const TextFile(name: 'x', text: 'x');
      await tap('pick');
      expect(
        find.byKey(const ValueKey('corsair_backup_problem')),
        findsOneWidget,
      );
      files.picked = files.files.single;
      await tap('pick');
      await tap('restore');
      semantics.dispose();
    });
  }
}
