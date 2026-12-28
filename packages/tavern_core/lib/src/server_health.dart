/// A service on the internet that the venue's server works with, if the venue
/// wants it.
enum OutsideService {
  /// Takes guests' payments on the website.
  payments,

  /// Makes fiscal receipts.
  till,

  /// Runs the language model of the assistant.
  assistant,

  /// Delivers emails to guests.
  email,

  /// Delivers text messages to guests.
  sms,

  /// Carries notifications to the staff's phones.
  notifications,

  /// Forecasts the weather.
  weather;

  /// Parses an [OutsideService] from its [name].
  static OutsideService fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'service', 'Unknown OutsideService.'));
}

/// Why an [OutsideService] does not work.
enum ServiceProblem {
  /// The service does not accept the venue's key, or it is not a key for one.
  key,

  /// The server cannot decrypt the saved key.
  unreadableKey,

  /// The venue's account has used up its limit, or its money.
  limit,

  /// The service is down, or the server cannot reach it.
  unavailable,

  /// The service refused, or sent something that makes no sense.
  failed;

  /// Parses a [ServiceProblem] from its [name].
  static ServiceProblem fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'problem', 'Unknown ServiceProblem.'));
}

/// Whether the venue should worry about its backups. There is one a day, and
/// two hours are left for making it.
bool isBackupOverdue(DateTime? lastBackupAt, {required DateTime now}) =>
    lastBackupAt == null ||
    now.difference(lastBackupAt) > const Duration(hours: 26);
