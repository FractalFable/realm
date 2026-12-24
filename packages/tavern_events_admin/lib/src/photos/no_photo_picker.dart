import 'photo_picker.dart';

/// Only a browser has files to choose from, and this is none.
final class BrowserPhotoPicker implements PhotoPicker {
  /// Creates a picker that never finds anything.
  const BrowserPhotoPicker();

  @override
  Future<List<PhotoFile>> pick({required bool isMultiple}) async => const [];
}
