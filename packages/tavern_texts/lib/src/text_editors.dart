import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

/// The languages that a form shows at first: English and Slovenian, and those
/// that the venue already uses in [texts], so that nobody forgets one of them.
Set<GuestLanguage> languagesOf(Iterable<LocalizedText> texts) {
  final used = {for (final text in texts) ...text.translations.keys};
  return {
    for (final language in GuestLanguage.values)
      if (language == .en || language == .sl || used.contains(language.name))
        language,
  };
}

/// A text in every [GuestLanguage], while someone edits it.
class TextEditors {
  /// Starts with [text].
  TextEditors(LocalizedText? text)
    : _others = {...?text?.translations}
        ..removeWhere(
          (key, _) => GuestLanguage.values.asNameMap().containsKey(key),
        ),
      byLanguage = {
        for (final language in GuestLanguage.values)
          language: TextEditingController(
            text: text?.translations[language.name],
          ),
      };

  /// Languages that no form shows, such as from an import. They stay.
  final Map<String, String> _others;

  /// The controller for each language.
  final Map<GuestLanguage, TextEditingController> byLanguage;

  /// What is typed in [language], without spaces around it.
  String typed(GuestLanguage language) => byLanguage[language]!.text.trim();

  /// The languages of the text that no form shows.
  Set<String> get otherLanguages => _others.keys.toSet();

  /// Whether every field is empty. There can still be a text in one of the
  /// [otherLanguages].
  bool get isBlank =>
      GuestLanguage.values.every((language) => typed(language).isEmpty);

  /// The text now, or `null` if there is none in any language.
  LocalizedText? get value => valueWith(otherLanguages);

  /// Like [value], but of the [otherLanguages] only with those in [others].
  LocalizedText? valueWith(Set<String> others) {
    final translations = {
      for (final language in GuestLanguage.values)
        if (typed(language) case final text when text.isNotEmpty)
          language.name: text,
      for (final MapEntry(:key, :value) in _others.entries)
        if (others.contains(key)) key: value,
    };
    return translations.isEmpty ? null : LocalizedText(translations);
  }

  /// Releases the controllers.
  void dispose() {
    for (final controller in byLanguage.values) {
      controller.dispose();
    }
  }
}
