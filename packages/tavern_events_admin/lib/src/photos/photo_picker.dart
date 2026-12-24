import 'dart:typed_data';

import 'package:meta/meta.dart';

/// A photo that is ready for the server, as two JPEG files without anything
/// but the picture.
@immutable
class PreparedPhoto {
  /// Creates a photo from its two versions.
  const PreparedPhoto({required this.photo, required this.small});

  /// The photo, as large as the server takes it.
  final Uint8List photo;

  /// The same photo with few pixels, for lists.
  final Uint8List small;
}

/// A file that the person has chosen.
// Not a function, so that a list of them says what it holds.
// ignore: one_member_abstracts
abstract interface class PhotoFile {
  /// Makes the photo smaller, or returns `null` if it is not a picture that
  /// this device can read. Takes memory, so do it for one after the other.
  Future<PreparedPhoto?> prepare();
}

/// Lets the person choose photos on their device.
// ignore: one_member_abstracts
abstract interface class PhotoPicker {
  /// Opens the device's own window for files. Returns nothing if the person
  /// closes it.
  ///
  /// Call this straight from their tap, before waiting for anything else, or
  /// the browser refuses.
  Future<List<PhotoFile>> pick({required bool isMultiple});
}

/// A picker for tests and previews.
final class FakePhotoPicker implements PhotoPicker {
  /// Creates a picker where the person chooses [files].
  FakePhotoPicker([this.files = const [FakePhotoFile()]]);

  /// What the person chooses next.
  List<PhotoFile> files;

  /// Whether the last window let the person choose more than one.
  bool? wasMultiple;

  @override
  Future<List<PhotoFile>> pick({required bool isMultiple}) async {
    wasMultiple = isMultiple;
    return files;
  }
}

/// A file for tests and previews.
final class FakePhotoFile implements PhotoFile {
  /// Creates a file. Without [isReadable] it is not a picture.
  const FakePhotoFile({this.isReadable = true});

  /// Whether this device can read it.
  final bool isReadable;

  @override
  Future<PreparedPhoto?> prepare() async => isReadable
      ? PreparedPhoto(photo: Uint8List(1), small: Uint8List(1))
      : null;
}
