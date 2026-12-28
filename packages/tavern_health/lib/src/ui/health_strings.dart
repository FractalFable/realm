import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum HealthStrings {
  en(
    title: 'Server health',
    loading: 'Checking the server',
    refresh: 'Check again',
    noProblems: 'No known problems.',
    server: 'Server',
    database: 'Database',
    slow: 'It is slow. The server may have too much to do.',
    backup: 'Backup',
    noBackup:
        'There is no backup that the server knows of. Without one, everything '
        'is lost if the server breaks.',
    oldBackup: 'There should be one every day. Look at the backup service.',
    outside: 'Outside services',
    outsideHint:
        'Tavern does not call a service only to check it, because that can '
        'cost money. This is how the last calls went since the server started.',
    services: {
      .payments: 'Online payments',
      .till: 'Till',
      .assistant: 'AI assistant',
      .email: 'Emails to guests',
      .sms: 'Text messages to guests',
      .notifications: 'Notifications',
      .weather: 'Weather',
    },
    off: 'Not set up',
    unused: 'Set up, but not used yet',
    problems: {
      .key: 'The key is not accepted. Check it under API keys.',
      .unreadableKey:
          'The saved key cannot be read, because the server has another master '
          'key now. Enter the key again under API keys.',
      .limit: 'The account has reached its limit, or has no credit left.',
      .unavailable: 'The service cannot be reached.',
      .failed: 'The last call did not work.',
    },
    unreachable: 'The server cannot be reached. Check your connection too.',
    broken:
        'The server is running, but cannot say how it is doing. Its database '
        'may be down.',
    unknown: 'The server could not be checked.',
  ),
  sl(
    title: 'Stanje strežnika',
    loading: 'Preverjanje strežnika',
    refresh: 'Preveri znova',
    noProblems: 'Ni znanih težav.',
    server: 'Strežnik',
    database: 'Podatkovna baza',
    slow: 'Je počasna. Strežnik ima morda preveč dela.',
    backup: 'Varnostna kopija',
    noBackup:
        'Strežnik ne ve za nobeno varnostno kopijo. Brez nje je ob okvari '
        'strežnika vse izgubljeno.',
    oldBackup: 'Morala bi biti vsak dan. Preverite storitev za kopije.',
    outside: 'Zunanje storitve',
    outsideHint:
        'Tavern storitev ne kliče samo zato, da bi jih preveril, ker lahko to '
        'stane. Tako so se končali zadnji klici od zagona strežnika.',
    services: {
      .payments: 'Spletna plačila',
      .till: 'Blagajna',
      .assistant: 'Pomočnik AI',
      .email: 'E-pošta gostom',
      .sms: 'Sporočila SMS gostom',
      .notifications: 'Obvestila',
      .weather: 'Vreme',
    },
    off: 'Ni nastavljeno',
    unused: 'Nastavljeno, a še ni bilo uporabljeno',
    problems: {
      .key: 'Ključ ni sprejet. Preverite ga med ključi API.',
      .unreadableKey:
          'Shranjenega ključa ni mogoče prebrati, ker ima strežnik zdaj drug '
          'glavni ključ. Znova ga vnesite med ključi API.',
      .limit: 'Račun je dosegel omejitev ali nima več dobroimetja.',
      .unavailable: 'Storitev ni dosegljiva.',
      .failed: 'Zadnji klic ni uspel.',
    },
    unreachable: 'Strežnik ni dosegljiv. Preverite tudi svojo povezavo.',
    broken:
        'Strežnik teče, a ne more povedati, kako je z njim. Morda ne deluje '
        'njegova podatkovna baza.',
    unknown: 'Strežnika ni bilo mogoče preveriti.',
  );

  const HealthStrings({
    required this.title,
    required this.loading,
    required this.refresh,
    required this.noProblems,
    required this.server,
    required this.database,
    required this.slow,
    required this.backup,
    required this.noBackup,
    required this.oldBackup,
    required this.outside,
    required this.outsideHint,
    required this.services,
    required this.off,
    required this.unused,
    required this.problems,
    required this.unreachable,
    required this.broken,
    required this.unknown,
  });

  final String title;
  final String loading;
  final String refresh;

  /// Not more than that, because nobody may have used a service yet.
  final String noProblems;
  final String server;
  final String database;
  final String slow;
  final String backup;
  final String noBackup;
  final String oldBackup;
  final String outside;
  final String outsideHint;
  final Map<OutsideService, String> services;
  final String off;
  final String unused;
  final Map<ServiceProblem, String> problems;
  final String unreachable;
  final String broken;
  final String unknown;

  /// The texts in the language of the device, or in English.
  static HealthStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Counts what is wrong, such as `2 things need attention.`
  String attention(int count) => switch (this) {
    en =>
      count == 1 ? '1 thing needs attention.' : '$count things need attention.',
    sl => switch (count % 100) {
      1 => '$count stvar potrebuje pozornost.',
      2 => '$count stvari potrebujeta pozornost.',
      3 || 4 => '$count stvari potrebujejo pozornost.',
      _ => '$count stvari potrebuje pozornost.',
    },
  };

  /// How long the server has been running.
  String runningFor(Duration time) {
    final (count, unit) = _coarse(time);
    return switch (this) {
      en => 'Running for ${_english(count, unit)}',
      sl =>
        'Teče že $count ${_pick(count, switch (unit) {
          .minute => ('minuto', 'minuti', 'minute', 'minut'),
          .hour => ('uro', 'uri', 'ure', 'ur'),
          .day => ('dan', 'dni', 'dni', 'dni'),
        })}',
    };
  }

  /// How long ago something was, such as `5 minutes ago`.
  String ago(Duration time) {
    final (count, unit) = _coarse(time);
    return switch (this) {
      en => '${_english(count, unit)} ago',
      sl =>
        'pred $count ${_pick(count, switch (unit) {
          .minute => ('minuto', 'minutama', 'minutami', 'minutami'),
          .hour => ('uro', 'urama', 'urami', 'urami'),
          .day => ('dnevom', 'dnevoma', 'dnevi', 'dnevi'),
        })}',
    };
  }

  /// When the last backup was made.
  String lastBackup(Duration age) => switch (this) {
    en => 'The last one was made ${ago(age)}.',
    sl => 'Zadnja je bila narejena ${ago(age)}.',
  };

  /// When a service last did its job.
  String worked(Duration age) => switch (this) {
    en => 'Worked ${ago(age)}',
    sl => 'Delovalo ${ago(age)}',
  };

  /// When a service last did not do its job.
  String failed(Duration age) => switch (this) {
    en => 'Failed ${ago(age)}',
    sl => 'Ni uspelo ${ago(age)}',
  };

  /// How the database is doing.
  String databaseFacts(Duration delay, int bytes) {
    final milliseconds = delay.inMilliseconds < 1
        ? '< 1 ms'
        : '${delay.inMilliseconds} ms';
    final size = _size(bytes);
    return switch (this) {
      en => 'Answers in $milliseconds, and takes up $size',
      sl => 'Odgovori v $milliseconds in zasede $size',
    };
  }

  /// When this was checked, by the clock of the device.
  String checkedAt(String time) => switch (this) {
    en => 'Checked at $time',
    sl => 'Preverjeno ob $time',
  };

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .internalError => broken,
    _ => unknown,
  };

  String _size(int bytes) {
    final megabytes = bytes / 1000000;
    return megabytes < 1000
        ? '${megabytes.ceil()} MB'
        : '${(megabytes / 1000).toStringAsFixed(1).replaceAll('.', this == sl ? ',' : '.')} GB';
  }

  static String _english(int count, _Unit unit) =>
      '$count ${unit.name}${count == 1 ? '' : 's'}';

  static String _pick(int count, (String, String, String, String) forms) =>
      switch (count % 100) {
        1 => forms.$1,
        2 => forms.$2,
        3 || 4 => forms.$3,
        _ => forms.$4,
      };

  /// At least a minute, because nobody cares about seconds here.
  static (int, _Unit) _coarse(Duration time) => switch (time) {
    _ when time.inHours >= 48 => (time.inDays, .day),
    _ when time.inMinutes >= 60 => (time.inHours, .hour),
    _ when time.inMinutes >= 1 => (time.inMinutes, .minute),
    _ => (1, .minute),
  };
}

enum _Unit { minute, hour, day }
