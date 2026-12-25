import 'dart:typed_data';

/// A file that the person has chosen.
// Not a function, so that it says what it is.
// ignore: one_member_abstracts
abstract interface class LogoFile {
  /// Makes a PNG file of it that the server takes, or returns `null` if it is
  /// not a picture that this device can read.
  Future<Uint8List?> prepare();
}

/// Lets the person choose a logo on their device.
// ignore: one_member_abstracts
abstract interface class LogoPicker {
  /// Opens the device's own window for files. Returns `null` if the person
  /// closes it.
  ///
  /// Call this straight from their tap, before waiting for anything else, or
  /// the browser refuses.
  Future<LogoFile?> pick();
}

/// A picker for tests and previews.
final class FakeLogoPicker implements LogoPicker {
  /// Creates a picker where the person chooses [file].
  FakeLogoPicker([this.file = const FakeLogoFile()]);

  /// What the person chooses next.
  LogoFile? file;

  @override
  Future<LogoFile?> pick() async => file;
}

/// A file for tests and previews.
final class FakeLogoFile implements LogoFile {
  /// Creates a file. Without [isReadable] it is not a picture.
  const FakeLogoFile({this.isReadable = true});

  /// Whether this device can read it.
  final bool isReadable;

  @override
  Future<Uint8List?> prepare() async => isReadable ? Uint8List(1) : null;
}
