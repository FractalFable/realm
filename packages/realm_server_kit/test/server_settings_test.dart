import 'dart:io';

import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:test/test.dart';

void main() {
  test('a blank setting counts as unset', () {
    const settings = ServerSettings({
      'NAME': '  ',
      'PORT': '',
      'PUBLIC_URL': ' ',
      'TRUST_PROXY': '',
      'HOST': '',
      'COLOR': '',
      'FOLDER': '',
    });
    expect(settings.read('NAME'), isNull);
    expect(settings.readPort(), 8080);
    expect(settings.readPort(ifUnset: 8081), 8081);
    expect(settings.publicUrl, isNull);
    expect(settings.trustProxy, isFalse);
    expect(settings.readSwitch('OTHER', ifUnset: true), isTrue);
    expect(settings.host, '127.0.0.1');
    expect(settings.readColor('COLOR', ifUnset: 0xFF102030), 0xFF102030);
    expect(
      settings.readFolder('FOLDER', ifUnset: Directory('default')).path,
      'default',
    );
  });

  test('reads what is set, without the spaces around it', () {
    const settings = ServerSettings({
      'NAME': ' Example ',
      'PORT': '0',
      'PUBLIC_URL': 'https://example.com/',
      'TRUST_PROXY': 'true',
      'HOST': '0.0.0.0',
      'COLOR': '#0a5C36',
      'FOLDER': '/data',
    });
    expect(settings.read('NAME'), 'Example');
    expect(settings.readPort(), 0);
    expect(settings.publicUrl, Uri.parse('https://example.com/'));
    expect(settings.trustProxy, isTrue);
    expect(settings.host, '0.0.0.0');
    expect(settings.readColor('COLOR', ifUnset: 0), 0xFF0A5C36);
    expect(
      settings.readFolder('FOLDER', ifUnset: Directory('default')).path,
      '/data',
    );
  });

  test('a wrong value names the setting', () {
    void refuses(
      String name,
      List<String> values,
      Object? Function(ServerSettings settings) read,
    ) {
      for (final value in values) {
        expect(
          () => read(ServerSettings({name: value})),
          throwsA(
            isStateError.having((e) => e.message, 'message', contains(name)),
          ),
          reason: '$name=$value',
        );
      }
    }

    refuses('PORT', ['-1', '65536', '80a', '8.5'], (s) => s.readPort());
    refuses('TRUST_PROXY', ['yes', 'True', '1'], (s) => s.trustProxy);
    refuses('COLOR', [
      '12345',
      '1234567',
      '12345g',
      '##123456',
    ], (s) => s.readColor('COLOR', ifUnset: 0));
    refuses('PUBLIC_URL', [
      'example.com',
      'ftp://example.com',
      'https://example.com/app',
      'https://example.com/?a=b',
      'https://example.com/#a',
    ], (s) => s.publicUrl);
  });
}
