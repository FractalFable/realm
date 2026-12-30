import 'dart:io';

import 'package:corsair/src/offline_repositories.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

/// An iPhone takes the color of the bar with the clock from the page while it
/// opens, and keeps it when the app paints the page itself.
void main() {
  test('the page has the ground of the app before the app is there', () {
    final page = File('web/index.html').readAsStringSync();
    final inPage = [
      for (final match in RegExp(
        'html, body { background: #([0-9a-f]{6}); }',
      ).allMatches(page))
        Color(int.parse('ff${match[1]}', radix: 16)),
    ];
    expect(inPage, [
      for (final brightness in [Brightness.light, Brightness.dark])
        RealmColors.of(
          Color(defaultCorsairBranding().primaryColorArgb),
          brightness,
          finish: .ink,
        ).ground,
    ]);
    expect(inPage.last, const Color(0xFF000000));
  });
}
