import 'dart:async';

import 'package:corsair/src/app_version.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a build knows its commit without being told', () async {
    await loadAppVersion(rootBundle);
    expect(
      appVersion,
      matches(RegExp(r'^[0-9a-f]{12}_\d{4}-\d\d-\d\d(\+changed)?$')),
    );
  });

  test('what the builder says comes first', () async {
    await loadAppVersion(rootBundle, configured: '1.2.3');
    expect(appVersion, '1.2.3');
  });

  test('the app also starts without a version', () async {
    await loadAppVersion(_NoBundle());
    expect(appVersion, isNull);
    await loadAppVersion(_EmptyBundle());
    expect(appVersion, isNull);
  });

  testWidgets('the app does not wait long for its version', (tester) async {
    var isDone = false;
    unawaited(loadAppVersion(_SilentBundle()).then((_) => isDone = true));
    await tester.pump(const Duration(seconds: 3));
    expect(isDone, isTrue);
    expect(appVersion, isNull);
  });
}

class _SilentBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => Completer<ByteData>().future;
}

class _NoBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => throw Exception('Not there');
}

class _EmptyBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData(0);
}
