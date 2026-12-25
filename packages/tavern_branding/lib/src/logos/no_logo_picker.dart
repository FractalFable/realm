import 'logo_picker.dart';

/// Only a browser has files to choose from, and this is none.
final class BrowserLogoPicker implements LogoPicker {
  /// Creates a picker that never finds anything.
  const BrowserLogoPicker();

  @override
  Future<LogoFile?> pick() async => null;
}
