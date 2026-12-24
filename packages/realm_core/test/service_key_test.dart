import 'package:realm_core/realm_core.dart';
import 'package:test/test.dart';

void main() {
  test('survives being saved, whatever the parts are', () {
    final key = ServiceKey('example-test', const [
      'https://till.example.com/a b?c=1',
      ' 42\n',
      'p:a%s/s+č€',
    ]);
    final text = key.encode();
    expect(normalizeApiKey(text), text);
    final read = ServiceKey.tryParse('$text\n')!;
    expect(read.name, 'example-test');
    expect(read.parts, [
      'https://till.example.com/a b?c=1',
      '42',
      'p:a%s/s+č€',
    ]);
    expect(read.encode(), text);
  });

  test('is easy to write by hand', () {
    final key = ServiceKey.tryParse('example:42:secret-1:secret_2')!;
    expect(key.parts, ['42', 'secret-1', 'secret_2']);
  });

  test('refuses anything else', () {
    for (final text in [
      '',
      'sk-0123456789',
      'example',
      'example:',
      'example:a::b',
      'example:%20',
      'example:%',
      'example:%FF',
      'Example:a',
      ':a',
    ]) {
      expect(ServiceKey.tryParse(text), isNull, reason: text);
    }
    expect(() => ServiceKey('example', const []), throwsArgumentError);
  });

  test('never prints a part', () {
    expect(
      '${ServiceKey('example', const ['hunter2'])}',
      'ServiceKey(example)',
    );
    expect(
      () => ServiceKey('Bad name', const ['hunter2']),
      throwsA(
        isA<ArgumentError>().having(
          (e) => '$e',
          'text',
          isNot(contains('hunter2')),
        ),
      ),
    );
  });
}
