/// Which build of the app this is, such as `0.1.0 (1a2b3c4d5e6f)`, or `null` if
/// whoever built it did not pass `--dart-define=CORSAIR_BUILD=...`. The private
/// logs of matches have it, so that nobody has to look it up for a report.
String? get appVersion => _build.isEmpty ? null : _build;

const _build = String.fromEnvironment('CORSAIR_BUILD');
