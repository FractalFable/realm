import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum TicketsStrings {
  en(
    bar: 'Bar',
    kitchen: 'Kitchen',
    loading: 'Loading the orders',
    retry: 'Try again',
    empty: 'Nothing to make. New orders show up here by themselves.',
    offline:
        'No live connection. New orders are checked now and then, and can be '
        'a little late.',
    outdated: 'We cannot reach the server. These orders may be out of date.',
    soundOn: 'Turn the sound off',
    soundOff: 'Turn the sound on',
    done: 'Done',
    now: 'Just now',
    late: 'Waiting long',
    recipe: 'Recipe',
    tooLate: 'It was cancelled, or is ready already.',
    unreachable: 'We could not reach the server. Look at the order again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    bar: 'Točilnica',
    kitchen: 'Kuhinja',
    loading: 'Nalaganje naročil',
    retry: 'Poskusi znova',
    empty: 'Ni ničesar za pripravo. Nova naročila se tu pokažejo sama.',
    offline:
        'Ni žive povezave. Nova naročila se preverjajo občasno in lahko malo '
        'zamujajo.',
    outdated: 'Strežnik ni dosegljiv. Ta naročila so morda zastarela.',
    soundOn: 'Izklopi zvok',
    soundOff: 'Vklopi zvok',
    done: 'Končano',
    now: 'Pravkar',
    late: 'Dolgo čaka',
    recipe: 'Recept',
    tooLate: 'Naročilo je preklicano ali že pripravljeno.',
    unreachable: 'Strežnik ni dosegljiv. Znova poglejte naročilo.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const TicketsStrings({
    required this.bar,
    required this.kitchen,
    required this.loading,
    required this.retry,
    required this.empty,
    required this.offline,
    required this.outdated,
    required this.soundOn,
    required this.soundOff,
    required this.done,
    required this.now,
    required this.late,
    required this.recipe,
    required this.tooLate,
    required this.unreachable,
    required this.failed,
  });

  final String bar;
  final String kitchen;
  final String loading;
  final String retry;
  final String empty;
  final String offline;
  final String outdated;

  /// On the button while the sound is on.
  final String soundOn;

  /// On the button while the sound is off.
  final String soundOff;
  final String done;
  final String now;

  /// Says what the warning icon means.
  final String late;

  /// Says what a line with a recipe opens.
  final String recipe;
  final String tooLate;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static TicketsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names a [station].
  String station(PrepStation station) => switch (station) {
    .bar => bar,
    .kitchen => kitchen,
  };

  /// Names a table, such as `Table 12, Terrace`, or who collects an order.
  String table(GuestTableDto table) => [
    switch (this) {
      en =>
        table.isTakeaway ? 'Takeaway: ${table.name}' : 'Table ${table.name}',
      sl =>
        table.isTakeaway ? 'Za s seboj: ${table.name}' : 'Miza ${table.name}',
    },
    ?table.zone,
  ].join(', ');

  /// Names an order by its [number].
  String order(int number) => switch (this) {
    en => 'Order $number',
    sl => 'Naročilo $number',
  };

  /// Says how long a guest has waited.
  String wait(Duration wait) => switch (wait.inMinutes) {
    < 1 => now,
    final minutes when minutes < 60 => '$minutes min',
    final minutes => '${minutes ~/ 60} h ${minutes % 60} min',
  };

  /// What to tell the staff about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict || .notFound => tooLate,
    _ => failed,
  };
}
