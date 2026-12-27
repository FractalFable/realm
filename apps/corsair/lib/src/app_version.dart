import 'package:flutter/services.dart';

/// Which build of the app this is, such as `1a2b3c4d5e6f_2026-12-27`. The private
/// logs of matches have it, so that nobody has to look it up for a report.
///
/// This is `null` before [loadAppVersion], and in a build that was made without
/// Git and without `--dart-define=CORSAIR_BUILD=...`.
String? get appVersion => _version;

String? _version;

/// Finds out [appVersion]: what `CORSAIR_BUILD` says, or else the commit that
/// each build puts in [bundle]. Never fails, because the app works without it.
Future<void> loadAppVersion(
  AssetBundle bundle, {
  String configured = const String.fromEnvironment('CORSAIR_BUILD'),
}) async {
  var version = configured;
  if (version.isEmpty) {
    try {
      version = await bundle
          .loadString('assets/build_version.txt')
          .timeout(const Duration(seconds: 3));
    } on Object {
      // The server is gone or does not answer, for example.
    }
  }
  version = version.trim();
  _version = version.isEmpty ? null : version;
}
