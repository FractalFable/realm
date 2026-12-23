import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum TablesStrings {
  en(
    title: 'Tables',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    empty: 'There are no tables yet. Add one, and print its card. Guests scan it with their phone.',
    noZone: 'Without an area',
    actions: 'Change',
    add: 'Add table',
    edit: 'Edit',
    printCard: 'Print card',
    printAll: 'Print all cards',
    newCode: 'New QR code',
    newCodeQuestion: 'The card that is on the table now stops working. Print the new one after this.',
    delete: 'Delete',
    deleteQuestion: 'The table disappears, and its card stops working.',
    name: 'Name or number',
    zone: 'Area, such as Terrace (optional)',
    save: 'Save',
    cancel: 'Cancel',
    invalidName: 'Enter up to $maxTableNameLength characters.',
    taken: 'There is already a table with this name in this area.',
    blocked: 'The browser blocked the new tab. Allow pop-ups for this page, and try again.',
    openBill: 'This table still has an open bill, so it has to stay.',
    gone: 'This table is gone. Look at the list again.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Mize',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    empty: 'Miz še ni. Dodajte prvo in natisnite njeno kartico. Gostje jo skenirajo s telefonom.',
    noZone: 'Brez območja',
    actions: 'Spremeni',
    add: 'Dodaj mizo',
    edit: 'Uredi',
    printCard: 'Natisni kartico',
    printAll: 'Natisni vse kartice',
    newCode: 'Nova koda QR',
    newCodeQuestion:
        'Kartica, ki je zdaj na mizi, ne bo več delovala. Nato natisnite novo.',
    delete: 'Izbriši',
    deleteQuestion: 'Miza bo izginila, njena kartica pa ne bo več delovala.',
    name: 'Ime ali številka',
    zone: 'Območje, na primer Terasa (neobvezno)',
    save: 'Shrani',
    cancel: 'Prekliči',
    invalidName: 'Vnesite največ $maxTableNameLength znakov.',
    taken: 'V tem območju že obstaja miza s tem imenom.',
    blocked: 'Brskalnik je preprečil nov zavihek. Dovolite pojavna okna za to stran in poskusite znova.',
    openBill: 'Ta miza ima še odprt račun, zato mora ostati.',
    gone: 'Te mize ni več. Znova poglejte seznam.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const TablesStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.empty,
    required this.noZone,
    required this.actions,
    required this.add,
    required this.edit,
    required this.printCard,
    required this.printAll,
    required this.newCode,
    required this.newCodeQuestion,
    required this.delete,
    required this.deleteQuestion,
    required this.name,
    required this.zone,
    required this.save,
    required this.cancel,
    required this.invalidName,
    required this.taken,
    required this.blocked,
    required this.openBill,
    required this.gone,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String retry;
  final String refresh;
  final String empty;
  final String noZone;
  final String actions;
  final String add;
  final String edit;
  final String printCard;
  final String printAll;
  final String newCode;
  final String newCodeQuestion;
  final String delete;
  final String deleteQuestion;
  final String name;
  final String zone;
  final String save;
  final String cancel;
  final String invalidName;
  final String taken;
  final String blocked;
  final String openBill;
  final String gone;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static TablesStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// What to tell the admin about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict when error.fieldErrors.containsKey('bill') => openBill,
    .conflict => taken,
    .notFound => gone,
    _ => failed,
  };
}
