import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart' show EnglishDate;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum StockStrings {
  en(
    title: 'Stock',
    loading: 'Loading',
    retry: 'Try again',
    stale: 'The connection is lost, so these numbers can be old.',
    emptyForAdmin: 'Nothing is counted yet. Add your kegs and bottles, and say which items on the menu they are for. Every order then takes from them.',
    empty: 'Nothing is counted yet. An admin can add kegs and bottles.',
    out: 'Out of stock',
    changeIt: 'Should be empty',
    low: 'Running low',
    count: 'Count',
    receive: 'Delivery',
    openNext: 'Open next',
    openNextTitle: 'Open the next one?',
    whatIsLeft: 'What is left in the open one is no longer counted:',
    noneLeft: 'No full one should be left. Open one anyway?',
    actions: 'Change',
    add: 'Add',
    addTitle: 'Add to stock',
    edit: 'Edit',
    delete: 'Delete',
    deleteHint: 'Orders will no longer count it, and its history goes away.',
    save: 'Save',
    cancel: 'Cancel',
    nameLabel: 'Name, such as Lager keg',
    byPiece: 'By the piece',
    poured: 'Poured',
    byPieceHint: 'For what is sold whole, such as bottles and snacks.',
    pouredHint: 'For what is poured from a keg or a bottle.',
    containerSize: 'A full one holds (litres)',
    lowPieces: 'Warn when this many are left',
    lowContainers: 'Warn when this many full ones are left',
    piecesNow: 'How many are there?',
    fullNow: 'Full ones, not opened yet',
    openNow: 'Left in the open one (litres)',
    cameNow: 'How many came?',
    uses: 'Used by',
    addUse: 'Add an item from the menu',
    addOptionUse: 'Add a choice or an extra',
    optionUseHint:
        'A choice or an extra takes this on top of what its item takes.',
    pieceEach: 'Pieces each',
    litresEach: 'Litres each',
    notOnMenu: 'No longer on the menu',
    remove: 'Remove',
    invalidName: 'Enter up to $maxStockNameLength characters.',
    invalidCount: 'A whole number, such as 24',
    invalidLitres: 'Such as 0.5',
    taken: 'There is already something with this name.',
    changed: 'A colleague was faster. Look at the numbers again.',
    itemGone:
        'Something here is no longer on the menu. Remove it and save again.',
    gone: 'Somebody has deleted this already.',
    tooMany: 'That is too many.',
    unreachable: 'We could not reach the server. Please try again.',
    shoppingList: 'Shopping list',
    nothingLow: 'Nothing is running low, so there is nothing to get.',
    noSupplier: 'No supplier entered',
    shoppingHint: 'An admin can say who delivers something, and how many there should be, under Edit.',
    copy: 'Copy',
    copied: 'Copied',
    printIt: 'Print',
    cannotCopy:
        'The browser did not allow copying. Try to print the list instead.',
    cannotPrint: 'The browser blocked the new tab. Allow pop-ups for this page, and try again.',
    close: 'Close',
    howMany: 'How many?',
    product: 'What',
    left: 'Left',
    amount: 'Get',
    fillPieces: 'Fill up to this many pieces (optional)',
    fillContainers: 'Fill up to this many full ones (optional)',
    supplierLabel: 'Supplier (optional)',
    pickSupplier: 'Choose a supplier',
    invalidTarget: 'A whole number above the one for the warning',
    failed: 'Something went wrong. Please try again.',
  ),
  sl(
    title: 'Zaloga',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    stale: 'Povezava je prekinjena, zato so številke lahko stare.',
    emptyForAdmin: 'Nič še ni na seznamu. Dodajte sode in steklenice ter povejte, za kaj na meniju so. Vsako naročilo potem odšteje porabo.',
    empty: 'Nič še ni na seznamu. Sode in steklenice lahko doda skrbnik.',
    out: 'Zmanjkalo',
    changeIt: 'Moral bi biti prazen',
    low: 'Zmanjkuje',
    count: 'Preštej',
    receive: 'Dostava',
    openNext: 'Odpri naslednjega',
    openNextTitle: 'Odprem naslednjega?',
    whatIsLeft: 'Kar je ostalo v odprtem, se ne šteje več:',
    noneLeft: 'Polnega ne bi smelo biti več. Vseeno odprem?',
    actions: 'Spremeni',
    add: 'Dodaj',
    addTitle: 'Dodaj v zalogo',
    edit: 'Uredi',
    delete: 'Izbriši',
    deleteHint: 'Naročila tega ne bodo več štela, zgodovina pa se izbriše.',
    save: 'Shrani',
    cancel: 'Prekliči',
    nameLabel: 'Ime, na primer Sod piva',
    byPiece: 'Po kosih',
    poured: 'Točeno',
    byPieceHint:
        'Za to, kar se proda v celoti, na primer steklenice in prigrizki.',
    pouredHint: 'Za to, kar se toči iz soda ali steklenice.',
    containerSize: 'Poln vsebuje (litrov)',
    lowPieces: 'Opozori, ko jih ostane',
    lowContainers: 'Opozori, ko ostane polnih',
    piecesNow: 'Koliko jih je?',
    fullNow: 'Polni, brez odprtega',
    openNow: 'Ostanek v odprtem (litrov)',
    cameNow: 'Koliko jih je prišlo?',
    uses: 'Za kaj se porablja',
    addUse: 'Dodaj z menija',
    addOptionUse: 'Dodaj izbiro ali dodatek',
    optionUseHint:
        'Izbira ali dodatek porabi to poleg tega, kar porabi izdelek sam.',
    pieceEach: 'Kosov na porcijo',
    litresEach: 'Litrov na porcijo',
    notOnMenu: 'Ni več na meniju',
    remove: 'Odstrani',
    invalidName: 'Vnesite največ $maxStockNameLength znakov.',
    invalidCount: 'Celo število, na primer 24',
    invalidLitres: 'Na primer 0,5',
    taken: 'Nekaj s tem imenom že obstaja.',
    changed: 'Nekdo je bil hitrejši. Znova poglejte številke.',
    itemGone: 'Nečesa od tega ni več na meniju. Odstranite in shranite znova.',
    gone: 'To je nekdo že izbrisal.',
    tooMany: 'To je preveč.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    shoppingList: 'Nabavni seznam',
    nothingLow: 'Ničesar ne zmanjkuje, zato ni treba nič kupiti.',
    noSupplier: 'Brez dobavitelja',
    shoppingHint:
        'Skrbnik lahko pod Uredi vnese, kdo kaj dobavlja in koliko naj ga bo.',
    copy: 'Kopiraj',
    copied: 'Kopirano',
    printIt: 'Natisni',
    cannotCopy: 'Brskalnik ni dovolil kopiranja. Seznam lahko natisnete.',
    cannotPrint: 'Brskalnik je blokiral nov zavihek. Dovolite pojavna okna za to stran in poskusite znova.',
    close: 'Zapri',
    howMany: 'Koliko?',
    product: 'Kaj',
    left: 'Ostalo',
    amount: 'Kupi',
    fillPieces: 'Dopolni do toliko kosov (neobvezno)',
    fillContainers: 'Dopolni do toliko polnih (neobvezno)',
    supplierLabel: 'Dobavitelj (neobvezno)',
    pickSupplier: 'Izberi dobavitelja',
    invalidTarget: 'Celo število, večje od tistega za opozorilo',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const StockStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.stale,
    required this.emptyForAdmin,
    required this.empty,
    required this.out,
    required this.changeIt,
    required this.low,
    required this.count,
    required this.receive,
    required this.openNext,
    required this.openNextTitle,
    required this.whatIsLeft,
    required this.noneLeft,
    required this.actions,
    required this.add,
    required this.addTitle,
    required this.edit,
    required this.delete,
    required this.deleteHint,
    required this.save,
    required this.cancel,
    required this.nameLabel,
    required this.byPiece,
    required this.poured,
    required this.byPieceHint,
    required this.pouredHint,
    required this.containerSize,
    required this.lowPieces,
    required this.lowContainers,
    required this.piecesNow,
    required this.fullNow,
    required this.openNow,
    required this.cameNow,
    required this.uses,
    required this.addUse,
    required this.addOptionUse,
    required this.optionUseHint,
    required this.pieceEach,
    required this.litresEach,
    required this.notOnMenu,
    required this.remove,
    required this.invalidName,
    required this.invalidCount,
    required this.invalidLitres,
    required this.taken,
    required this.changed,
    required this.itemGone,
    required this.gone,
    required this.tooMany,
    required this.unreachable,
    required this.shoppingList,
    required this.nothingLow,
    required this.noSupplier,
    required this.shoppingHint,
    required this.copy,
    required this.copied,
    required this.printIt,
    required this.cannotCopy,
    required this.cannotPrint,
    required this.close,
    required this.howMany,
    required this.product,
    required this.left,
    required this.amount,
    required this.fillPieces,
    required this.fillContainers,
    required this.supplierLabel,
    required this.pickSupplier,
    required this.invalidTarget,
    required this.failed,
  });

  final String title;
  final String loading;
  final String retry;
  final String stale;
  final String emptyForAdmin;
  final String empty;
  final String out;
  final String changeIt;
  final String low;
  final String count;
  final String receive;
  final String openNext;
  final String openNextTitle;
  final String whatIsLeft;
  final String noneLeft;
  final String actions;
  final String add;
  final String addTitle;
  final String edit;
  final String delete;
  final String deleteHint;
  final String save;
  final String cancel;
  final String nameLabel;
  final String byPiece;
  final String poured;
  final String byPieceHint;
  final String pouredHint;
  final String containerSize;
  final String lowPieces;
  final String lowContainers;
  final String piecesNow;
  final String fullNow;
  final String openNow;
  final String cameNow;
  final String uses;
  final String addUse;
  final String addOptionUse;
  final String optionUseHint;
  final String pieceEach;
  final String litresEach;
  final String notOnMenu;
  final String remove;
  final String invalidName;
  final String invalidCount;
  final String invalidLitres;
  final String taken;
  final String changed;
  final String itemGone;
  final String gone;
  final String tooMany;
  final String unreachable;
  final String shoppingList;
  final String nothingLow;
  final String noSupplier;
  final String shoppingHint;
  final String copy;
  final String copied;
  final String printIt;
  final String cannotCopy;
  final String cannotPrint;
  final String close;
  final String howMany;
  final String product;
  final String left;
  final String amount;
  final String fillPieces;
  final String fillContainers;
  final String supplierLabel;
  final String pickSupplier;
  final String invalidTarget;
  final String failed;

  /// The texts in the language of the device, or in English.
  static StockStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Writes [ml] in litres as people type it, such as `0.5`.
  String litres(int ml) {
    final text = (ml / 1000)
        .toStringAsFixed(3)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    return this == sl ? text.replaceAll('.', ',') : text;
  }

  /// Writes roughly how much [ml] is, such as `34.5 l`.
  String aboutLitres(int ml) => '${litres((ml / 100).round() * 100)} l';

  /// How many pieces or full containers there are, such as `2 full`.
  String inStock(StockItemDto item) => switch (this) {
    en => item.isPoured ? '${item.level.inStock} full' : _piecesEn(item),
    sl => item.isPoured ? 'Polnih: ${item.level.inStock}' : _piecesSl(item),
  };

  static String _piecesEn(StockItemDto item) =>
      item.level.inStock == 1 ? '1 piece' : '${item.level.inStock} pieces';

  static String _piecesSl(StockItemDto item) => 'Kosov: ${item.level.inStock}';

  /// What the open container still holds, such as `Open: 34.5 of 50 l`. It can
  /// be below zero in the estimate, but not in the keg.
  String open(StockItemDto item) {
    final containerMl = item.containerMl!;
    final about = (item.level.openMl / 100).round() * 100;
    final left = litres(about.clamp(0, containerMl));
    final size = litres(containerMl);
    return switch (this) {
      en => 'Open: $left of $size l',
      sl => 'Odprt: $left od $size l',
    };
  }

  /// What to get, such as `2 × Lager keg (50 l)`, or only what it is if nobody
  /// has said how many.
  String toGet(StockItemDto item) => [
    if (item.missing case final count?) '$count ×',
    nameWithSize(item),
  ].join(' ');

  /// What it is, such as `Lager keg (50 l)`.
  String nameWithSize(StockItemDto item) => switch (item.containerMl) {
    final ml? => '${item.name} (${litres(ml)} l)',
    null => item.name,
  };

  /// Names the button that opens the shopping list with [count] things on it.
  String shoppingListOf(int count) =>
      count == 0 ? shoppingList : '$shoppingList ($count)';

  /// Writes a date, such as `Dec 26, 2026`.
  String date(DateTime day) => switch (this) {
    en => day.englishShort,
    sl => '${day.day}. ${day.month}. ${day.year}',
  };

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict when error.fieldErrors.containsKey('inStock') => changed,
    .conflict => taken,
    .notFound when error.fieldErrors.containsKey('uses') => itemGone,
    .notFound => gone,
    .validationFailed when error.fieldErrors.containsKey('count') => tooMany,
    _ => failed,
  };
}
