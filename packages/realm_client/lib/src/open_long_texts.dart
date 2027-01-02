import 'app_storage.dart';
import 'long_texts.dart';

/// The long texts of [app] on this device. A file can be as long as it wants, so
/// they are in [storage].
LongTexts openLongTexts(String app, AppStorage storage) =>
    StoredLongTexts(storage);
