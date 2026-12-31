import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  test('one thing has no s, and some words need more than one', () {
    expect(counted(0, 'card'), '0 cards');
    expect(counted(1, 'card'), '1 card');
    expect(counted(2, 'card'), '2 cards');
    expect(counted(1, 'copy', 'copies'), '1 copy');
    expect(counted(3, 'copy', 'copies'), '3 copies');
  });

  test('a share is a whole percentage', () {
    expect(percentText(0), '0%');
    expect(percentText(0.703), '70%');
    expect(percentText(0.995), '100%');
    expect(percentText(1), '100%');
  });
}
