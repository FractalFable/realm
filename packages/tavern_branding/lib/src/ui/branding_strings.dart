import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum BrandingStrings {
  en(
    title: 'Branding',
    intro: 'What guests and staff see in their apps.',
    loading: 'Loading',
    retry: 'Try again',
    name: 'Name of the venue',
    invalidName: 'Enter a name of up to 60 characters.',
    tagline: 'Tagline (optional)',
    invalidTagline: 'Enter up to 100 characters.',
    color: 'Main color',
    colorCode: 'Color code',
    colorHint: 'All other colors follow from this one.',
    invalidColor: 'Enter a code such as #6B2D5C.',
    colors: ['Plum', 'Red', 'Orange', 'Gold', 'Green', 'Teal', 'Blue', 'Gray'],
    preview: 'Preview',
    light: 'Light',
    dark: 'Dark',
    sampleItem: 'House lager',
    sampleButton: 'Order',
    save: 'Save',
    saved: 'Saved. Others see it when they open the app again.',
    logo: 'Logo',
    logoHint:
        'It is saved as soon as you choose it. A small one with a transparent '
        'background looks best.',
    chooseLogo: 'Choose a logo',
    changeLogo: 'Choose another logo',
    removeLogo: 'Remove the logo',
    notAPicture: 'This file cannot be read. Try a PNG, JPEG or SVG picture.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Podoba lokala',
    intro: 'Kar vidijo gostje in osebje v svojih aplikacijah.',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    name: 'Ime lokala',
    invalidName: 'Vnesite ime z največ 60 znaki.',
    tagline: 'Slogan (neobvezno)',
    invalidTagline: 'Vnesite največ 100 znakov.',
    color: 'Glavna barva',
    colorCode: 'Koda barve',
    colorHint: 'Vse druge barve sledijo iz te.',
    invalidColor: 'Vnesite kodo, na primer #6B2D5C.',
    colors: [
      'Slivova',
      'Rdeča',
      'Oranžna',
      'Zlata',
      'Zelena',
      'Turkizna',
      'Modra',
      'Siva',
    ],
    preview: 'Predogled',
    light: 'Svetlo',
    dark: 'Temno',
    sampleItem: 'Hišno pivo',
    sampleButton: 'Naroči',
    save: 'Shrani',
    saved: 'Shranjeno. Drugi to vidijo, ko znova odprejo aplikacijo.',
    logo: 'Logotip',
    logoHint:
        'Shrani se takoj, ko ga izberete. Najlepši je majhen logotip s '
        'prosojnim ozadjem.',
    chooseLogo: 'Izberi logotip',
    changeLogo: 'Izberi drug logotip',
    removeLogo: 'Odstrani logotip',
    notAPicture:
        'Te datoteke ni mogoče prebrati. Poskusite s sliko PNG, JPEG ali SVG.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const BrandingStrings({
    required this.title,
    required this.intro,
    required this.loading,
    required this.retry,
    required this.name,
    required this.invalidName,
    required this.tagline,
    required this.invalidTagline,
    required this.color,
    required this.colorCode,
    required this.colorHint,
    required this.invalidColor,
    required this.colors,
    required this.preview,
    required this.light,
    required this.dark,
    required this.sampleItem,
    required this.sampleButton,
    required this.save,
    required this.saved,
    required this.logo,
    required this.logoHint,
    required this.chooseLogo,
    required this.changeLogo,
    required this.removeLogo,
    required this.notAPicture,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String intro;
  final String loading;
  final String retry;
  final String name;
  final String invalidName;
  final String tagline;
  final String invalidTagline;
  final String color;
  final String colorCode;
  final String colorHint;
  final String invalidColor;

  /// The names of the suggested colors, in their order.
  final List<String> colors;
  final String preview;
  final String light;
  final String dark;
  final String sampleItem;
  final String sampleButton;
  final String save;
  final String saved;
  final String logo;
  final String logoHint;
  final String chooseLogo;
  final String changeLogo;
  final String removeLogo;
  final String notAPicture;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static BrandingStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// What to tell the admin about [error].
  String explain(ApiError error) => switch (error) {
    ApiError(fieldErrors: {'logo': _}) => notAPicture,
    ApiError(code: .networkError || .serviceUnavailable) => unreachable,
    _ => failed,
  };
}
