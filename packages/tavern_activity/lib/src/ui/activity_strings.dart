import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'change_texts.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum ActivityStrings {
  en(
    title: 'Activity',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    older: 'Show older ones',
    person: 'Who',
    everyone: 'Everyone',
    group: 'What',
    everything: 'Everything',
    groups: {
      .discounts: 'Discounts',
      .removals: 'Removed and cancelled',
      .money: 'Refunds and receipts',
      .stock: 'Stock',
      .keys: 'API keys',
      .menu: 'Menu',
      .settings: 'Settings and tables',
    },
    nothingYet:
        'Nothing here yet. Discounts, removed items, refunds and more show up '
        'as soon as somebody makes one.',
    nothingFound: 'There is nothing like this.',
    explanation:
        'Not listed here, among others: moving something on the menu up or down, '
        'pausing takeaway, what you enter about something in stock, changes to '
        'staff accounts and the sign-out time, recipes, checklists, shifts, '
        'events and quiz questions, and commands on the server itself. If you delete something from the stock, its entries go too. So '
        'does the one about a receipt by hand once its payment is undone.',
    unknownPerson: 'Unknown',
    today: 'Today',
    yesterday: 'Yesterday',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Dejavnost',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    older: 'Pokaži starejše',
    person: 'Kdo',
    everyone: 'Vsi',
    group: 'Kaj',
    everything: 'Vse',
    groups: {
      .discounts: 'Popusti',
      .removals: 'Odstranjeno in preklicano',
      .money: 'Vračila in davčni računi',
      .stock: 'Zaloga',
      .keys: 'Ključi API',
      .menu: 'Meni',
      .settings: 'Nastavitve in mize',
    },
    nothingYet:
        'Tu še ni ničesar. Popusti, odstranjene postavke, vračila in drugo se '
        'pokažejo, takoj ko jih kdo naredi.',
    nothingFound: 'Ničesar takega ni.',
    explanation:
        'Tu med drugim ni premikov po meniju gor in dol, ustavitev naročil za s '
        'seboj, sprememb podatkov o zalogi, računov osebja in časa do odjave, '
        'receptov, opravil, izmen, dogodkov in vprašanj za kviz ter ukazov na '
        'samem strežniku. '
        'Če kaj izbrišete iz zaloge, izginejo tudi vnosi o tem. Vnos o ročno '
        'izdanem računu izgine, ko kdo razveljavi njegovo plačilo.',
    unknownPerson: 'Neznano',
    today: 'Danes',
    yesterday: 'Včeraj',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const ActivityStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.older,
    required this.person,
    required this.everyone,
    required this.group,
    required this.everything,
    required this.groups,
    required this.nothingYet,
    required this.nothingFound,
    required this.explanation,
    required this.unknownPerson,
    required this.today,
    required this.yesterday,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String retry;
  final String refresh;
  final String older;
  final String person;
  final String everyone;
  final String group;
  final String everything;
  final Map<ActivityGroup, String> groups;
  final String nothingYet;
  final String nothingFound;
  final String explanation;
  final String unknownPerson;
  final String today;
  final String yesterday;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static ActivityStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Says what somebody did, such as `20% off 2 × Lager`.
  String what(ActivityDto entry) {
    final stock = entry.stockName ?? '';
    return switch (entry.kind) {
      .discount when entry.percentOff == 0 => _in(
        'Discount taken back: ${_items(entry)}',
        'Popust umaknjen: ${_items(entry)}',
      ),
      .discount => _in(
        '${entry.percentOff}% off ${_items(entry)}',
        '${entry.percentOff} % popusta: ${_items(entry)}',
      ),
      .itemRemoved => _in(
        'Removed ${_items(entry)}',
        'Odstranjeno: ${_items(entry)}',
      ),
      .orderCancelled => _in('Order cancelled', 'Naročilo preklicano'),
      .paymentUndone => _in('Payment undone', 'Plačilo razveljavljeno'),
      .refund => _in('Refund', 'Vračilo denarja'),
      .excessReturned => _in(
        'Online payment given back that was not due',
        'Vrnjeno odvečno spletno plačilo',
      ),
      .receiptByHand => _in(
        'Receipt made by hand in the till',
        'Račun ročno izdan v blagajni',
      ),
      .receiptCorrected => _in(
        'Receipt corrected in the till',
        'Račun popravljen v blagajni',
      ),
      .stockCounted => _in('Counted: $stock', 'Prešteto: $stock'),
      .stockReceived => _in('Delivery: $stock', 'Dobava: $stock'),
      .stockOpened => _in('Opened the next: $stock', 'Načeto novo: $stock'),
      .keySaved => _in(
        'API key saved: ${_service(entry.provider)}',
        'Ključ API shranjen: ${_service(entry.provider)}',
      ),
      .keyDeleted => _in(
        'API key deleted: ${_service(entry.provider)}',
        'Ključ API izbrisan: ${_service(entry.provider)}',
      ),
      final kind => whatChanged(kind, entry.change),
    };
  }

  /// Says more about [entry], one line each.
  List<String> details(ActivityDto entry) {
    return [
      if (entry.table case final table?)
        [
          switch (table.isTakeaway) {
            true => _in('Takeaway: ${table.name}', 'Za s seboj: ${table.name}'),
            false => _in('Table ${table.name}', 'Miza ${table.name}'),
          },
          ?table.zone,
          if (entry.orderNumber case final number?)
            _in('order $number', 'naročilo $number'),
        ].join(', '),
      if (entry.method case final method?)
        switch (method) {
          .cash => _in('In cash', 'V gotovini'),
          .card => _in('By card', 'S kartico'),
          .online => _in('Online', 'Na spletu'),
        },
      if (entry.reason case final reason?)
        _in('Reason: $reason', 'Razlog: $reason'),
      if (entry.stockChange case final change?) ?_change(entry, change),
      if (entry.change case final change?) ...moreAbout(change),
    ];
  }

  /// Says how a count or a delivery changed the stock. Opening a container
  /// always does the same.
  String? _change(ActivityDto entry, StockLevel change) {
    final StockLevel(:inStock, :openMl) = change;
    if (entry.kind == .stockOpened) {
      return null;
    }
    if (inStock == 0 && openMl == 0) {
      return _in('As expected', 'Kot pričakovano');
    }
    if (!entry.isPoured) {
      return _in('Pieces: ${_signed(inStock)}', 'Kosov: ${_signed(inStock)}');
    }
    return [
      if (inStock != 0)
        _in('Full ones: ${_signed(inStock)}', 'Polnih: ${_signed(inStock)}'),
      if (openMl != 0)
        _in(
          'in the open one: ${_signed(openMl / 1000)} l',
          'v načetem: ${_signed(openMl / 1000)} l',
        ),
    ].join(', ');
  }

  String _in(String english, String slovenian) =>
      this == en ? english : slovenian;

  String _items(ActivityDto entry) {
    final count = entry.quantity ?? 1;
    return switch (entry.item) {
      final item? => '$count × ${item.resolve(name)}',
      null => switch (this) {
        en => count == 1 ? '1 item' : '$count items',
        sl =>
          '$count ${switch (count % 100) {
            1 => 'postavka',
            2 => 'postavki',
            3 || 4 => 'postavke',
            _ => 'postavk',
          }}',
      },
    };
  }

  String _service(IntegrationProvider? provider) {
    return switch (provider) {
      null => '?',
      .aiLlm => _in('AI assistant', 'Pomočnik UI'),
      .payments => _in('Online payments', 'Spletna plačila'),
      .posFiscal => _in(
        'Till and fiscal receipts',
        'Blagajna in davčni računi',
      ),
      .email => _in('Email', 'E-pošta'),
      .sms => _in('Text messages', 'Sporočila SMS'),
    };
  }

  String _signed(num count) {
    final text = NumberFormat('0.###', name).format(count.abs());
    return '${count < 0 ? '−' : '+'}$text';
  }

  /// Writes the amount of [entry], with a plus if a guest owes more again.
  String? amount(ActivityDto entry) => switch (entry.amount) {
    null => null,
    final money =>
      '${entry.kind == .discount && money.minorUnits > 0 ? '+' : ''}'
          '${price(money)}',
  };

  /// Writes [money] with its currency.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));

  /// Names the day of [at], as seen from [now].
  String day(DateTime at, DateTime now) {
    final day = DateTime(at.year, at.month, at.day);
    if (day == DateTime(now.year, now.month, now.day)) {
      return today;
    }
    if (day == DateTime(now.year, now.month, now.day - 1)) {
      return yesterday;
    }
    return switch (this) {
      en => day.englishShort,
      sl => '${day.day}. ${day.month}. ${day.year}',
    };
  }

  /// Writes the time of day of [at].
  String time(DateTime at) => DateFormat('HH:mm').format(at);

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}
