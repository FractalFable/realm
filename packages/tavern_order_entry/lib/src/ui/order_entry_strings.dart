import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum OrderEntryStrings {
  en(
    enter: 'Take an order',
    check: 'Check the last order',
    title: 'New order',
    close: 'Close',
    back: 'Back to the menu',
    table: 'Table',
    chooseTable: 'Choose a table',
    noTable: 'No table, by name',
    guestName: 'Name of the guest',
    enterName: 'Enter a name',
    nameInvalid: 'Use up to $maxPickupNameLength characters.',
    loading: 'Loading the menu',
    failed: 'We could not load the menu.',
    retry: 'Try again',
    emptyMenu: 'The menu is empty.',
    search: 'Search the menu',
    clear: 'Clear the search',
    all: 'All',
    nothingFound: 'Nothing on the menu matches.',
    soldOut: 'Sold out',
    notServed: 'Guests cannot order this now',
    days: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    contains: 'Contains',
    pickFirst: 'Pick the options first',
    add: 'Add',
    order: 'Order',
    emptyOrder: 'Nothing chosen yet. Tap on what the guests want.',
    note: 'Note for the bar and the kitchen (optional)',
    noteTooLong: 'The note is too long.',
    total: 'Total',
    send: 'Send the order',
    sending: 'Sending',
    sendAgain: 'Send again',
    unsure:
        'There was no answer, so the order may have arrived or not. Send it '
        'again to find out. It is never ordered twice.',
    changed:
        'The menu has changed. What is sold out is no longer in the order. '
        'Check it and the total, and send it again.',
    tableGone: 'This table is gone. Choose another one.',
    otherCurrency:
        'This table has an open bill in another currency. It has to be paid '
        'first.',
    refused: 'The server did not take the order.',
    discardTitle: 'Discard this order?',
    discardText: 'It has not been sent.',
    discard: 'Discard',
    keep: 'Go on',
  ),
  sl(
    enter: 'Sprejmi naročilo',
    check: 'Preveri zadnje naročilo',
    title: 'Novo naročilo',
    close: 'Zapri',
    back: 'Nazaj na meni',
    table: 'Miza',
    chooseTable: 'Izberite mizo',
    noTable: 'Brez mize, na ime',
    guestName: 'Ime gosta',
    enterName: 'Vpišite ime',
    nameInvalid: 'Uporabite največ $maxPickupNameLength znakov.',
    loading: 'Nalaganje menija',
    failed: 'Menija ni bilo mogoče naložiti.',
    retry: 'Poskusi znova',
    emptyMenu: 'Meni je prazen.',
    search: 'Išči po meniju',
    clear: 'Počisti iskanje',
    all: 'Vse',
    nothingFound: 'Na meniju ni ničesar takega.',
    soldOut: 'Razprodano',
    notServed: 'Gostje tega zdaj ne morejo naročiti',
    days: ['pon.', 'tor.', 'sre.', 'čet.', 'pet.', 'sob.', 'ned.'],
    contains: 'Vsebuje',
    pickFirst: 'Najprej izberite možnosti',
    add: 'Dodaj',
    order: 'Naročilo',
    emptyOrder: 'Nič še ni izbrano. Tapnite, kar želijo gostje.',
    note: 'Opomba za točilnico in kuhinjo (neobvezno)',
    noteTooLong: 'Opomba je predolga.',
    total: 'Skupaj',
    send: 'Pošlji naročilo',
    sending: 'Pošiljanje',
    sendAgain: 'Pošlji znova',
    unsure:
        'Odgovora ni bilo, zato je naročilo morda prispelo ali pa ne. '
        'Pošljite ga znova, da izveste. Nikoli se ne naroči dvakrat.',
    changed:
        'Meni se je spremenil. Kar je razprodano, ni več v naročilu. Preverite '
        'naročilo in znesek ter ga pošljite znova.',
    tableGone: 'Te mize ni več. Izberite drugo.',
    otherCurrency:
        'Ta miza ima odprt račun v drugi valuti. Najprej ga je treba plačati.',
    refused: 'Strežnik naročila ni sprejel.',
    discardTitle: 'Zavrži to naročilo?',
    discardText: 'Ni še bilo poslano.',
    discard: 'Zavrzi',
    keep: 'Nadaljuj',
  );

  const OrderEntryStrings({
    required this.enter,
    required this.check,
    required this.title,
    required this.close,
    required this.back,
    required this.table,
    required this.chooseTable,
    required this.noTable,
    required this.guestName,
    required this.enterName,
    required this.nameInvalid,
    required this.loading,
    required this.failed,
    required this.retry,
    required this.emptyMenu,
    required this.search,
    required this.clear,
    required this.all,
    required this.nothingFound,
    required this.soldOut,
    required this.notServed,
    required this.days,
    required this.contains,
    required this.pickFirst,
    required this.add,
    required this.order,
    required this.emptyOrder,
    required this.note,
    required this.noteTooLong,
    required this.total,
    required this.send,
    required this.sending,
    required this.sendAgain,
    required this.unsure,
    required this.changed,
    required this.tableGone,
    required this.otherCurrency,
    required this.refused,
    required this.discardTitle,
    required this.discardText,
    required this.discard,
    required this.keep,
  });

  final String enter;
  final String check;
  final String title;
  final String close;
  final String back;
  final String table;
  final String chooseTable;
  final String noTable;
  final String guestName;
  final String enterName;
  final String nameInvalid;
  final String loading;
  final String failed;
  final String retry;
  final String emptyMenu;
  final String search;
  final String clear;
  final String all;
  final String nothingFound;
  final String soldOut;
  final String notServed;

  /// Short names, from Monday.
  final List<String> days;
  final String contains;
  final String pickFirst;
  final String add;
  final String order;
  final String emptyOrder;
  final String note;
  final String noteTooLong;
  final String total;
  final String send;
  final String sending;
  final String sendAgain;
  final String unsure;
  final String changed;
  final String tableGone;
  final String otherCurrency;
  final String refused;
  final String discardTitle;
  final String discardText;
  final String discard;
  final String keep;

  /// The texts in the app's language.
  static OrderEntryStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'sl' ? sl : en;

  /// Names a table, such as `Table 12, Terrace`, or who gets an order without
  /// one.
  String tableName(GuestTableDto table) => table.isTakeaway
      ? table.name
      : ['${this.table} ${table.name}', ?table.zone].join(', ');

  /// Opens the order on a phone, such as `Order (3)  €11.40`.
  String openOrder(Cart cart) =>
      ['$order (${cart.count})', ?_price(cart.total)].join('  ');

  /// Takes one away.
  String less(String item) => switch (this) {
    en => 'One less: $item',
    sl => 'Eno manj: $item',
  };

  /// Adds one.
  String more(String item) => switch (this) {
    en => 'One more: $item',
    sl => 'Eno več: $item',
  };

  /// Says that an order has arrived.
  String taken(OrderDto order) => switch (this) {
    en => '${tableName(order.table)}: order ${order.number} is in.',
    sl => '${tableName(order.table)}: naročilo ${order.number} je oddano.',
  };

  /// Says how many options of [group] somebody can pick.
  String howMany(OptionGroupDto group) => switch ((
    this,
    group.min,
    group.max,
  )) {
    (en, 0, final max) when max == group.options.length => 'Any number',
    (sl, 0, final max) when max == group.options.length => 'Poljubno število',
    (en, 0, final max) => 'Up to $max',
    (sl, 0, final max) => 'Največ $max',
    (en, final min, final max) when min == max => 'Pick $min',
    (sl, final min, final max) when min == max => 'Izberite $min',
    (en, final min, final max) => 'Pick $min to $max',
    (sl, final min, final max) => 'Izberite od $min do $max',
  };

  /// Says that [category] is only for guests who asked in time, such as
  /// `Guests cannot order this now · Mon–Fri 11:00–15:00`.
  String notServedNow(MenuCategoryDto category) => [
    notServed,
    [for (final hours in category.hours) hours.describe(days)].join('; '),
  ].join(' · ');

  /// Says why the server did not take the order.
  String explain(ApiError error) => switch (error) {
    ApiError(fieldErrors: {'items': _}) => changed,
    ApiError(fieldErrors: {'bill': 'currency'}) => otherCurrency,
    ApiError(code: .notFound) => tableGone,
    _ => refused,
  };

  String? _price(Money? money) => money == null ? null : price(money);

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));

  /// What [item] costs now, and otherwise.
  String priceOf(MenuItemDto item) => switch ((this, item.priceNow)) {
    (_, null) => price(item.price),
    (en, final now?) => '${price(now)} instead of ${price(item.price)}',
    (sl, final now?) => '${price(now)} namesto ${price(item.price)}',
  };

  /// Names [allergens] in legal order.
  String allergens(Set<Allergen> allergens) => [
    for (final allergen in Allergen.values)
      if (allergens.contains(allergen)) allergen.label.resolve(name),
  ].join(', ');
}
