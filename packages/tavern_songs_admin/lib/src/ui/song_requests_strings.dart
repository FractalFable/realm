import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum SongRequestsStrings {
  en(
    title: 'Song requests',
    loading: 'Loading the song requests',
    empty: 'Nobody has asked for a song. New ones show up here by themselves.',
    nothingWaits: 'No song is waiting.',
    decided: 'Decided',
    play: 'Played',
    decline: 'Decline',
    putBack: 'Put back',
    played: 'Played',
    declined: 'Declined',
    waiting: 'Waiting',
    outdated: 'We cannot reach the server. This list may be out of date.',
    retry: 'Try again',
    gone: 'This request is gone.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Glasbene želje',
    loading: 'Nalaganje glasbenih želja',
    empty: 'Nihče še ni zaželel pesmi. Nove želje se tu pokažejo same.',
    nothingWaits: 'Nobena pesem ne čaka.',
    decided: 'Urejeno',
    play: 'Predvajano',
    decline: 'Zavrni',
    putBack: 'Vrni med čakajoče',
    played: 'Predvajano',
    declined: 'Zavrnjeno',
    waiting: 'Čaka',
    outdated: 'Strežnik ni dosegljiv. Ta seznam je morda zastarel.',
    retry: 'Poskusi znova',
    gone: 'Te želje ni več.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const SongRequestsStrings({
    required this.title,
    required this.loading,
    required this.empty,
    required this.nothingWaits,
    required this.decided,
    required this.play,
    required this.decline,
    required this.putBack,
    required this.played,
    required this.declined,
    required this.waiting,
    required this.outdated,
    required this.retry,
    required this.gone,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String empty;
  final String nothingWaits;
  final String decided;
  final String play;
  final String decline;
  final String putBack;
  final String played;
  final String declined;
  final String waiting;
  final String outdated;
  final String retry;
  final String gone;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static SongRequestsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// The name of [status].
  String status(SongRequestStatus status) => switch (status) {
    .waiting => waiting,
    .played => played,
    .declined => declined,
  };

  /// Who asked and when, such as `Table 12 · Terrace · 20:15`.
  String origin(SongRequestDto request) => [
    switch (this) {
      en => 'Table ${request.table.name}',
      sl => 'Miza ${request.table.name}',
    },
    ?request.table.zone,
    DateFormat('HH:mm').format(request.requestedAt.toLocal()),
  ].join(' · ');

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .notFound => gone,
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}
