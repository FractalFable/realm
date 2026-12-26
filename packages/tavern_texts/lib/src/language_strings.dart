import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

/// What the forms say about languages. A form names its own fields, such as
/// `Title in German`, with [within].
enum LanguageStrings {
  en,
  sl;

  /// The texts in the language of the device, or in English.
  static LanguageStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Explains the buttons that add a language.
  String get moreLanguages => switch (this) {
    en =>
      'More languages for guests. Where a text is missing, they see it in '
          'English, or in another language that it has.',
    sl =>
      'Več jezikov za goste. Kjer besedilo manjka, ga vidijo v angleščini ali '
          'v drugem jeziku, v katerem obstaja.',
  };

  /// Says in which [language] something is, such as `in German`.
  String within(GuestLanguage language) => switch (this) {
    en => 'in ${_english(language)}',
    sl => 'v ${_slovenian(language)}i',
  };

  /// Label of the button that shows the fields for [language].
  String add(GuestLanguage language) => switch (this) {
    en => 'Add ${_english(language)}',
    sl => 'Dodaj ${_slovenian(language)}o',
  };

  static String _english(GuestLanguage language) => switch (language) {
    .en => 'English',
    .sl => 'Slovenian',
    .de => 'German',
    .it => 'Italian',
    .hr => 'Croatian',
  };

  /// Without its ending.
  static String _slovenian(GuestLanguage language) => switch (language) {
    .en => 'angleščin',
    .sl => 'slovenščin',
    .de => 'nemščin',
    .it => 'italijanščin',
    .hr => 'hrvaščin',
  };
}
