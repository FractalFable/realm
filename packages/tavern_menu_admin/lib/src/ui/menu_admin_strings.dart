import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum MenuAdminStrings {
  en(
    title: 'Menu',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    empty: 'There is nothing on the menu yet.',
    emptyAdmin: 'There is nothing on the menu yet. Start with a category, such as Drinks, or bring in a spreadsheet.',
    noItems: 'No items yet',
    onSale: 'Available',
    soldOut: 'Sold out',
    noChoiceLeft: 'Guests cannot order it: too few choices are left',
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
    moreLanguages: 'More languages for guests. Where a text is missing, they see it in English, or in another language that it has.',
    category: 'Category',
    station: 'Made by',
    bar: 'Bar',
    kitchen: 'Kitchen',
    price: 'Price',
    currency: 'Currency',
    allergens: 'Allergens',
    noAllergens:
        'None chosen. Guests with an allergy rely on this, so please check.',
    options: 'Choices and extras',
    optionsHint:
        'Ask guests something about an item, such as which milk, or offer '
        'extras. Many items can share the same group.',
    addGroup: 'Add group',
    editGroup: 'Edit group',
    deleteGroupQuestion:
        'Guests can no longer choose any of it, on every item that has it.',
    option: 'Option',
    addOption: 'Add option',
    removeOption: 'Remove',
    surcharge: 'Adds to the price',
    free: 'free',
    atLeast: 'Guests pick at least',
    atMost: 'Guests pick at most',
    invalidRange: 'This has to be at least as many as above.',
    taxHint:
        'On receipts, options are part of the item and have its tax rate. '
        'Sell something with another rate as an item of its own.',
    save: 'Save',
    cancel: 'Cancel',
    importTitle: 'Menu as a spreadsheet',
    importHint:
        'Download the menu, change it in Excel or another spreadsheet app, '
        'save it as CSV, and choose that file here. Each row is an item. '
        'Write none if it has no allergens.',
    download: 'Download',
    chooseFile: 'Choose file',
    wholeMenu: 'The file is the whole menu',
    wholeMenuHint:
        'What is not in the file leaves the menu. Otherwise, the file only '
        'adds and changes items.',
    import: 'Import',
    imported: 'The menu is imported.',
    newItems: 'New items',
    changedItems: 'Changed items',
    removedItems: 'Items that leave the menu',
    changedCategories: 'Categories with another name or station',
    removedCategories: 'Categories that leave the menu',
    fileOrder: 'The menu gets the order of the file.',
    nothingNew: 'The menu is already like this file.',
    correctFirst: 'Correct this in the file, and choose it again:',
    menuChanged:
        'The menu has changed meanwhile, and nothing is imported yet. Check '
        'this again.',
    notCsv:
        'This file cannot be read, or it is too large. Save the spreadsheet '
        'as CSV with UTF-8.',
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
    emptyAdmin: 'Na meniju še ni ničesar. Začnite s kategorijo, na primer Pijače, ali uvozite preglednico.',
    noItems: 'Ni še izdelkov',
    onSale: 'Na voljo',
    soldOut: 'Razprodano',
    noChoiceLeft: 'Gostje ne morejo naročiti: ostalo je premalo možnosti',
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
    moreLanguages: 'Več jezikov za goste. Kjer besedilo manjka, ga vidijo v angleščini ali v drugem jeziku, v katerem obstaja.',
    category: 'Kategorija',
    station: 'Pripravi',
    bar: 'Točilnica',
    kitchen: 'Kuhinja',
    price: 'Cena',
    currency: 'Valuta',
    allergens: 'Alergeni',
    noAllergens:
        'Nič ni izbrano. Gostje z alergijo se zanašajo na to, zato preverite.',
    options: 'Izbire in dodatki',
    optionsHint:
        'Goste vprašajte nekaj o izdelku, na primer katero mleko želijo, ali '
        'ponudite dodatke. Isto skupino lahko uporablja več izdelkov.',
    addGroup: 'Dodaj skupino',
    editGroup: 'Uredi skupino',
    deleteGroupQuestion:
        'Gostje tega ne bodo mogli več izbrati pri nobenem izdelku, ki to '
        'ima.',
    option: 'Možnost',
    addOption: 'Dodaj možnost',
    removeOption: 'Odstrani',
    surcharge: 'Doplačilo',
    free: 'brez doplačila',
    atLeast: 'Gost izbere najmanj',
    atMost: 'Gost izbere največ',
    invalidRange: 'To mora biti vsaj toliko kot zgoraj.',
    taxHint:
        'Na računih so možnosti del izdelka in imajo njegovo davčno stopnjo. '
        'Kar ima drugo stopnjo, prodajajte kot samostojen izdelek.',
    save: 'Shrani',
    cancel: 'Prekliči',
    importTitle: 'Meni kot preglednica',
    importHint:
        'Prenesite meni, ga spremenite v Excelu ali drugi preglednici, '
        'shranite kot CSV in tukaj izberite to datoteko. Vsaka vrstica je '
        'en izdelek. Če nima alergenov, napišite none.',
    download: 'Prenesi',
    chooseFile: 'Izberi datoteko',
    wholeMenu: 'Datoteka je celoten meni',
    wholeMenuHint:
        'Česar ni v datoteki, izgine z menija. Sicer datoteka samo dodaja '
        'in spreminja izdelke.',
    import: 'Uvozi',
    imported: 'Meni je uvožen.',
    newItems: 'Novi izdelki',
    changedItems: 'Spremenjeni izdelki',
    removedItems: 'Izdelki, ki izginejo z menija',
    changedCategories: 'Kategorije z drugim imenom ali pripravo',
    removedCategories: 'Kategorije, ki izginejo z menija',
    fileOrder: 'Meni dobi vrstni red iz datoteke.',
    nothingNew: 'Meni je že enak tej datoteki.',
    correctFirst: 'Popravite to v datoteki in jo znova izberite:',
    menuChanged:
        'Meni se je medtem spremenil in nič še ni uvoženo. Znova preverite.',
    notCsv:
        'Te datoteke ni mogoče prebrati ali pa je prevelika. Preglednico '
        'shranite kot CSV z UTF-8.',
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
    required this.noChoiceLeft,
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
    required this.moreLanguages,
    required this.category,
    required this.station,
    required this.bar,
    required this.kitchen,
    required this.price,
    required this.currency,
    required this.allergens,
    required this.noAllergens,
    required this.options,
    required this.optionsHint,
    required this.addGroup,
    required this.editGroup,
    required this.deleteGroupQuestion,
    required this.option,
    required this.addOption,
    required this.removeOption,
    required this.surcharge,
    required this.free,
    required this.atLeast,
    required this.atMost,
    required this.invalidRange,
    required this.taxHint,
    required this.save,
    required this.cancel,
    required this.importTitle,
    required this.importHint,
    required this.download,
    required this.chooseFile,
    required this.wholeMenu,
    required this.wholeMenuHint,
    required this.import,
    required this.imported,
    required this.newItems,
    required this.changedItems,
    required this.removedItems,
    required this.changedCategories,
    required this.removedCategories,
    required this.fileOrder,
    required this.nothingNew,
    required this.correctFirst,
    required this.menuChanged,
    required this.notCsv,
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
  final String noChoiceLeft;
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
  final String moreLanguages;
  final String category;

  /// Asks who makes the items of a category.
  final String station;
  final String bar;
  final String kitchen;
  final String price;
  final String currency;
  final String allergens;
  final String noAllergens;
  final String options;
  final String optionsHint;
  final String addGroup;
  final String editGroup;
  final String deleteGroupQuestion;
  final String option;
  final String addOption;
  final String removeOption;
  final String surcharge;
  final String free;
  final String atLeast;
  final String atMost;
  final String invalidRange;
  final String taxHint;
  final String save;
  final String cancel;
  final String importTitle;
  final String importHint;
  final String download;
  final String chooseFile;
  final String wholeMenu;
  final String wholeMenuHint;
  final String import;
  final String imported;
  final String newItems;
  final String changedItems;
  final String removedItems;
  final String changedCategories;
  final String removedCategories;
  final String fileOrder;
  final String nothingNew;
  final String correctFirst;
  final String menuChanged;
  final String notCsv;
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

  /// Label of the name in [language].
  String nameIn(GuestLanguage language) => switch (this) {
    en => 'Name in ${_english(language)}',
    sl => 'Ime v ${_slovenian(language)}i',
  };

  /// Label of the description in [language].
  String descriptionIn(GuestLanguage language) => switch (this) {
    en => 'Description in ${_english(language)} (optional)',
    sl => 'Opis v ${_slovenian(language)}i (neobvezno)',
  };

  /// Label of the button that shows the fields for [language].
  String addLanguage(GuestLanguage language) => switch (this) {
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

  /// How many options guests pick, such as "Pick 1".
  String picks(OptionGroupDto group) => switch ((this, group.min, group.max)) {
    (en, 0, final max) => 'Optional, up to $max',
    (sl, 0, final max) => 'Neobvezno, največ $max',
    (en, final min, final max) when min == max => 'Pick $min',
    (sl, final min, final max) when min == max => 'Izbira: $min',
    (en, final min, final max) => 'Pick $min to $max',
    (sl, final min, final max) => 'Izbira: $min do $max',
  };

  /// What is wrong with a file, and where.
  String explainProblem(MenuImportProblem problem) {
    final what = switch ((this, problem.kind)) {
      (en, .unreadable) => 'a quotation mark is never closed',
      (sl, .unreadable) => 'narekovaj ni zaključen',
      (en, .noRows) => 'there are no items below the first row',
      (sl, .noRows) => 'pod prvo vrstico ni izdelkov',
      (en, .tooManyRows) => 'at most $maxMenuCsvRows items fit in one file',
      (sl, .tooManyRows) =>
        'v eni datoteki je lahko največ $maxMenuCsvRows izdelkov',
      (en, .missingColumn) => 'this column is missing',
      (sl, .missingColumn) => 'ta stolpec manjka',
      (en, .unknownColumn) =>
        'this column is not known or there twice, so delete or rename it',
      (sl, .unknownColumn) =>
        'stolpec ni znan ali je podvojen, zato ga izbrišite ali preimenujte',
      (en, .extraCell) => 'there are more cells than columns with a name',
      (sl, .extraCell) => 'celic je več kot stolpcev z imenom',
      (en, .empty) => 'this cell is empty',
      (sl, .empty) => 'ta celica je prazna',
      (en, .invalid) => 'this does not fit here',
      (sl, .invalid) => 'to ne sodi sem',
      (en, .otherCurrency) => 'the menu has prices in another currency',
      (sl, .otherCurrency) => 'meni ima cene v drugi valuti',
      (en, .conflict) => 'another row says something else about this category',
      (sl, .conflict) => 'druga vrstica o tej kategoriji pove nekaj drugega',
      (en, .duplicate) => 'another row is about the same item',
      (sl, .duplicate) => 'druga vrstica govori o istem izdelku',
      (en, .ambiguous) =>
        'the menu has several items with this name, so add the id column',
      (sl, .ambiguous) =>
        'na meniju je več izdelkov s tem imenom, zato dodajte stolpec id',
    };
    final where = [
      if (problem.row case final row?) '${this == en ? 'Row' : 'Vrstica'} $row',
      ?problem.column,
    ].join(', ');
    return where.isEmpty
        ? '${what[0].toUpperCase()}${what.substring(1)}.'
        : '$where: $what.';
  }

  /// What to tell staff about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    _ when error.fieldErrors['price'] == 'currency' => otherCurrency,
    .notFound || .conflict => gone,
    _ => failed,
  };
}
