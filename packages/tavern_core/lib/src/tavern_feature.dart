/// A part of Tavern that not every venue wants. Admins turn these on and off.
enum TavernFeature {
  /// Guests at a table can order, and call the staff.
  onlineOrdering,

  /// Guests can also order without a table, and collect the order.
  takeaway,

  /// Guests at a table have to type a code that they can read in the venue.
  venueCode,

  /// Guests anywhere can ask for a table on some day.
  reservations,

  /// Guests at a table can ask for songs.
  songRequests,

  /// Items on the menu can have choices and paid extras.
  itemOptions,

  /// Guests see events and photo galleries.
  events,

  /// Tables can play a quiz against each other.
  trivia,

  /// Staff see the weather forecast.
  weather,

  /// Staff get a notification when a checklist is late.
  lateChecklists,

  /// Things on the menu cost less at some hours of the week.
  happyHour;

  /// Parses a [TavernFeature] from its [name].
  static TavernFeature fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'feature', 'Unknown TavernFeature.'));
}

/// What a [TavernFeature] still lacks before it can work.
enum FeatureNeed {
  /// [TavernFeature.onlineOrdering] is off.
  ordering,

  /// [TavernFeature.onlineOrdering] and [TavernFeature.songRequests] are off.
  orderingOrSongs,

  /// Nobody has said in which time zone the venue is.
  timeZone,

  /// Nobody has said where on earth the venue is.
  weatherPlace,

  /// The server cannot use the weather service that was picked.
  weatherSource,
}

/// Who makes the weather forecast.
enum WeatherSource {
  /// The Norwegian weather service, for the whole world.
  metNorway,

  /// The Slovenian weather service, for Slovenia.
  arso;

  /// Parses a [WeatherSource] from its [name].
  static WeatherSource fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(
        name,
        'weatherSource',
        'Unknown WeatherSource.',
      ));
}
