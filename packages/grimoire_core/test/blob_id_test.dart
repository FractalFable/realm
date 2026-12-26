import 'package:grimoire_core/grimoire_core.dart';
import 'package:test/test.dart';

void main() {
  test('new ids are valid, random, and version 4', () {
    final ids = {for (var i = 0; i < 1000; i++) newBlobId()};
    expect(ids, hasLength(1000));
    expect(ids, everyElement(predicate(isBlobId)));
    expect(ids, everyElement(matches(r'^.{8}-.{4}-4.{3}-[89ab].{3}-.{12}$')));
  });

  test('a title or another spelling is no id', () {
    final id = newBlobId();
    for (final wrong in [
      '',
      'my-secret-title',
      id.substring(1),
      ' $id',
      '$id\n',
      '${id}0',
      id.replaceAll('-', ''),
      'A${id.substring(1)}',
      'g${id.substring(1)}',
    ]) {
      expect(isBlobId(wrong), isFalse, reason: wrong);
    }
  });
}
