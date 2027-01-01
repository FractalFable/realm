import 'picked_file.dart';

/// Whether [pickFiles] can ask the person for files.
bool get canPickFiles => false;

/// Whether it can also ask for a whole folder.
bool get canPickFolder => false;

/// Only a browser has a window for this. Gives `null`.
Future<PickedFile?> pickFile({required int maxBytes, String accept = ''}) =>
    Future.value();

/// Only a browser has a window for this. Gives no files.
Future<List<PickedFile>> pickFiles({
  required bool Function(String path) reads,
  required int maxBytes,
  String accept = '',
  bool isFolder = false,
}) => Future.value(const []);
