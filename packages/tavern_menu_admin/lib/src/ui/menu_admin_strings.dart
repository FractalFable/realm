import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum MenuAdminStrings {
  en(
    title: 'Menu',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    empty: 'There is nothing on the menu yet.',
    emptyAdmin: 'There is nothing on the menu yet. Start with a category, such as Drinks.',
    noItems: 'No items yet',
    onSale: 'Available',
    soldOut: 'Sold out',
    actions: 'Change',
    addCategory: 'Add category',
    editCategory: 'Edit category',
    addItem: 'Add item',
    editItem: 'Edit',
    moveUp: 'Move up',
    moveDown: 'Move down',
    delete: 'Delete',
    deleteQuestion:
        'It disappears from the menu for good. If it is only sold out, use the '
        'switch instead.',
    deleteCategoryQuestion: 'The empty category disappears from the menu.',
    notEmpty: 'Delete the items in this category first, or edit them to move them to another one.',
    nameEn: 'Name in English',
    nameSl: 'Name in Slovenian',
    descriptionEn: 'Description in English (optional)',
    descriptionSl: 'Description in Slovenian (optional)',
    category: 'Category',
    station: 'Made by',
    bar: 'Bar',
    kitchen: 'Kitchen',
    price: 'Price',
    currency: 'Currency',
    allergens: 'Allergens',
    noAllergens:
        'None chosen. Guests with an allergy rely on this, so please check.',
    save: 'Save',
    cancel: 'Cancel',
    oneName: 'Enter a name in at least one language.',
    invalidName: 'Enter up to $maxMenuNameLength characters.',
    invalidDescription: 'Enter up to $maxMenuDescriptionLength characters.',
    invalidPrice: 'Enter a price such as',
    invalidCurrency: 'Enter three letters, such as EUR.',
    otherCurrency:
        'The menu already has prices in another currency. Close this and look '
        'at the menu again.',
    gone: 'This has changed meanwhile. Look at the menu again.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Meni',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    empty: 'Na meniju še ni ničesar.',
    emptyAdmin:
        'Na meniju še ni ničesar. Začnite s kategorijo, na primer Pijače.',
    noItems: 'Ni še izdelkov',
    onSale: 'Na voljo',
    soldOut: 'Razprodano',
    actions: 'Spremeni',
    addCategory: 'Dodaj kategorijo',
    editCategory: 'Uredi kategorijo',
    addItem: 'Dodaj izdelek',
    editItem: 'Uredi',
    moveUp: 'Premakni gor',
    moveDown: 'Premakni dol',
    delete: 'Izbriši',
    deleteQuestion:
        'Izdelek bo za vedno izginil z menija. Če je samo razprodan, raje '
        'uporabite stikalo.',
    deleteCategoryQuestion: 'Prazna kategorija bo izginila z menija.',
    notEmpty: 'Najprej izbrišite izdelke v tej kategoriji ali jih z urejanjem prestavite v drugo.',
    nameEn: 'Ime v angleščini',
    nameSl: 'Ime v slovenščini',
    descriptionEn: 'Opis v angleščini (neobvezno)',
    descriptionSl: 'Opis v slovenščini (neobvezno)',
    category: 'Kategorija',
    station: 'Pripravi',
    bar: 'Točilnica',
    kitchen: 'Kuhinja',
    price: 'Cena',
    currency: 'Valuta',
    allergens: 'Alergeni',
    noAllergens:
        'Nič ni izbrano. Gostje z alergijo se zanašajo na to, zato preverite.',
    save: 'Shrani',
    cancel: 'Prekliči',
    oneName: 'Vnesite ime v vsaj enem jeziku.',
    invalidName: 'Vnesite največ $maxMenuNameLength znakov.',
    invalidDescription: 'Vnesite največ $maxMenuDescriptionLength znakov.',
    invalidPrice: 'Vnesite ceno, na primer',
    invalidCurrency: 'Vnesite tri črke, na primer EUR.',
    otherCurrency:
        'Na meniju so že cene v drugi valuti. Zaprite to okno in znova '
        'poglejte meni.',
    gone: 'To se je medtem spremenilo. Znova poglejte meni.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const MenuAdminStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.empty,
    required this.emptyAdmin,
    required this.noItems,
    required this.onSale,
    required this.soldOut,
    required this.actions,
    required this.addCategory,
    required this.editCategory,
    required this.addItem,
    required this.editItem,
    required this.moveUp,
    required this.moveDown,
    required this.delete,
    required this.deleteQuestion,
    required this.deleteCategoryQuestion,
    required this.notEmpty,
    required this.nameEn,
    required this.nameSl,
    required this.descriptionEn,
    required this.descriptionSl,
    required this.category,
    required this.station,
    required this.bar,
    required this.kitchen,
    required this.price,
    required this.currency,
    required this.allergens,
    required this.noAllergens,
    required this.save,
    required this.cancel,
    required this.oneName,
    required this.invalidName,
    required this.invalidDescription,
    required this.invalidPrice,
    required this.invalidCurrency,
    required this.otherCurrency,
    required this.gone,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String retry;
  final String refresh;
  final String empty;
  final String emptyAdmin;
  final String noItems;
  final String onSale;
  final String soldOut;
  final String actions;
  final String addCategory;
  final String editCategory;
  final String addItem;
  final String editItem;
  final String moveUp;
  final String moveDown;
  final String delete;
  final String deleteQuestion;
  final String deleteCategoryQuestion;
  final String notEmpty;
  final String nameEn;
  final String nameSl;
  final String descriptionEn;
  final String descriptionSl;
  final String category;

  /// Asks who makes the items of a category.
  final String station;
  final String bar;
  final String kitchen;
  final String price;
  final String currency;
  final String allergens;
  final String noAllergens;
  final String save;
  final String cancel;
  final String oneName;
  final String invalidName;
  final String invalidDescription;
  final String invalidPrice;
  final String invalidCurrency;
  final String otherCurrency;
  final String gone;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static MenuAdminStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Formats [money] the way this language writes it.
  String formatPrice(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));

  /// Writes [money] without its currency, as someone would type it.
  String typedPrice(Money money) => switch (this) {
    en => money.decimalText,
    sl => money.decimalText.replaceAll('.', ','),
  };

  /// What to tell staff about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    _ when error.fieldErrors['price'] == 'currency' => otherCurrency,
    .notFound || .conflict => gone,
    _ => failed,
  };
}
