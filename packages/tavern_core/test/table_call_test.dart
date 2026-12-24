import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('finds a kind by its name', () {
    for (final kind in TableCallKind.values) {
      expect(TableCallKind.fromName(kind.name), kind);
    }
    for (final bad in ['', 'Waiter', 'taxi']) {
      expect(() => TableCallKind.fromName(bad), throwsArgumentError);
    }
  });
}
