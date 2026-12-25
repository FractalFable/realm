import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum VenueCodeStrings {
  en(
    title: 'Code for guests',
    hint: 'Guests need it to order at a table. Write it on a board.',
    loading: 'Loading the code for guests',
    change: 'Change',
    question: 'Make a new code?',
    warning:
        'The old one stops working at once. Write the new one on the board, '
        'or guests cannot order.',
    confirm: 'Make a new code',
    cancel: 'Cancel',
    retry: 'Try again',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Koda za goste',
    hint: 'Gostje jo potrebujejo za naročanje pri mizi. Napišite jo na tablo.',
    loading: 'Nalaganje kode za goste',
    change: 'Zamenjaj',
    question: 'Ustvarim novo kodo?',
    warning:
        'Stara takoj preneha veljati. Novo napišite na tablo, sicer gostje ne '
        'bodo mogli naročati.',
    confirm: 'Ustvari novo kodo',
    cancel: 'Prekliči',
    retry: 'Poskusi znova',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const VenueCodeStrings({
    required this.title,
    required this.hint,
    required this.loading,
    required this.change,
    required this.question,
    required this.warning,
    required this.confirm,
    required this.cancel,
    required this.retry,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String hint;
  final String loading;
  final String change;
  final String question;
  final String warning;
  final String confirm;
  final String cancel;
  final String retry;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static VenueCodeStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}
