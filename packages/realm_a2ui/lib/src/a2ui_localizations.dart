import 'package:material_ui/material_ui.dart';

/// The words in the date pickers and text menus of A2UI surfaces, in English
/// whatever language the app speaks.
///
/// These open above the page, so the app needs this too: give it to `RealmApp`,
/// after the translations of the app.
class A2uiLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  /// Creates the delegate.
  const A2uiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      DefaultMaterialLocalizations.load(locale);

  @override
  bool shouldReload(A2uiLocalizationsDelegate old) => false;
}
