import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_staff/src/staff_texts.dart';

void main() {
  test('every text of the frame is in Slovenian too', () {
    final missing = <String>[];
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') ||
          file.path.endsWith('staff_texts.dart')) {
        continue;
      }
      for (final (index, line) in file.readAsLinesSync().indexed) {
        if (RegExp(r'^\s*(//|import |export )').hasMatch(line)) continue;
        for (final text in _untranslated(line)) {
          missing.add('${file.path}:${index + 1}: $text');
        }
      }
    }
    expect(
      missing,
      isEmpty,
      reason: 'Show these with context.staffText and add them to staff_texts',
    );
  });

  test('finds texts that skip the translation', () {
    expect(_untranslated(r"title: '${branding.name} Staff',"), ['Staff']);
    expect(_untranslated("Text('Staff'),"), ['Staff']);
    expect(_untranslated("label: 'Not in the list',"), ['Not in the list']);
    expect(_untranslated("Text(context.staffText('Staff')),"), isEmpty);
    expect(_untranslated("label: 'Staff',"), isEmpty);
    expect(_untranslated(r"key: ValueKey('tavern_${area.key}'),"), isEmpty);
  });
}

/// The texts in [line] that stay in English: those without a translation, and
/// those shown as they are, alone or beside a value.
List<String> _untranslated(String line) {
  final value = RegExp(r'\$(\{[^}]*\}|\w+)');
  return [
    for (final match in RegExp(r"'([A-Z][^'$]*)'").allMatches(line))
      if (!slovenianTexts.containsKey(match[1]) ||
          line.contains("Text('${match[1]}'") &&
              !line.contains("staffText('${match[1]}'"))
        match[1]!,
    for (final match in RegExp(
      "'([^']*)'",
    ).allMatches(line.contains(value) ? line.replaceAll(value, '') : ''))
      if (RegExp('[A-Z][a-z]|[a-z] [a-z]').hasMatch(match[1]!))
        match[1]!.trim(),
  ];
}
