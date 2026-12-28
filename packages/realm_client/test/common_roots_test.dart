import 'package:realm_client/src/common_roots.dart';
import 'package:test/test.dart';

void main() {
  test('adds the roots, also to a computer that has them', () {
    expect(trustCommonRoots, returnsNormally);
    expect(trustCommonRoots, returnsNormally);
  });
}
