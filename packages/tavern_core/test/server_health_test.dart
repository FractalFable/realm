import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('names of services and problems survive the trip', () {
    for (final service in OutsideService.values) {
      expect(OutsideService.fromName(service.name), service);
    }
    for (final problem in ServiceProblem.values) {
      expect(ServiceProblem.fromName(problem.name), problem);
    }
    expect(() => OutsideService.fromName('fax'), throwsArgumentError);
    expect(() => ServiceProblem.fromName('ghosts'), throwsArgumentError);
  });

  test(
    'a backup is overdue after a day and two hours, or if none is known',
    () {
      final now = DateTime.utc(2026, 6, 17, 12);
      DateTime ago(int hours, [int minutes = 0]) =>
          now.subtract(Duration(hours: hours, minutes: minutes));
      expect(isBackupOverdue(ago(0), now: now), isFalse);
      expect(isBackupOverdue(ago(26), now: now), isFalse);
      expect(isBackupOverdue(ago(26, 1), now: now), isTrue);
      expect(isBackupOverdue(null, now: now), isTrue);
    },
  );
}
