import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  test('writes dates as people in English do', () {
    final day = DateTime(2026, 12, 26);
    expect(day.englishMonthDay, 'Dec 26');
    expect(day.englishShort, 'Dec 26, 2026');
    expect(day.englishFull, 'Saturday, December 26, 2026');
    expect(DateTime(2027, 5, 2).englishFull, 'Sunday, May 2, 2027');
  });
}
