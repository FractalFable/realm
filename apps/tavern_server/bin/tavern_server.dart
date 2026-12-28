import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:postgres/postgres.dart' show PgException;
import 'package:realm_core/realm_core.dart'
    show IntegrationProvider, parseHttpUri;
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart';
import 'package:tavern_core/tavern_core.dart'
    show TavernFeature, VenueCapabilities, WeatherPlace, WeatherSource;
import 'package:tavern_protocol/tavern_protocol.dart' show FeaturesDto;
import 'package:tavern_server/tavern_server.dart';

const _usage = '''
Usage:
  tavern_server                      Starts the server.
  tavern_server import-menu <file>   Replaces the whole menu with a JSON file.
  tavern_server import-venue <file>  Replaces the venue's name, branding and
                                     opening hours with a JSON file.
  tavern_server reset-admin          Signs every admin out, takes their
                                     passwords, and prints a link to set up a
                                     new one.''';

Future<void> main(List<String> args) async {
  try {
    await switch (args) {
      [] => _serve(),
      ['import-menu', final file] => _importMenu(File(file)),
      ['import-venue', final file] => _importVenue(File(file)),
      ['reset-admin'] => _resetAdmin(),
      _ => throw const FormatException(_usage),
    };
  } on FormatException catch (e) {
    _fail(e.message);
    // Realm's startup checks report a bad setup this way.
    // ignore: avoid_catching_errors
  } on StateError catch (e) {
    _fail(e.message);
  } on PgException catch (e) {
    _fail('Database error: ${e.message}');
  } on TimeoutException {
    _fail('The database did not answer in time.');
  } on IOException catch (e) {
    // Names the address or port, never the database URL. TLS errors have line
    // breaks in them.
    _fail('$e'.replaceAll(RegExp(r'\s+'), ' '));
  }
}

/// The variable [name], or `null` if it is unset or blank, as Docker Compose
/// passes on a variable that nobody filled in.
String? _setting(String name) {
  final value = Platform.environment[name]?.trim() ?? '';
  return value.isEmpty ? null : value;
}

/// Reads a setting that is `true` or `false`. A typing mistake must not turn
/// something on or off unnoticed.
bool _readSwitch(String name, {required bool ifUnset}) => switch (_setting(
  name,
)) {
  null => ifUnset,
  'true' => true,
  'false' => false,
  final other => throw StateError('$name must be true or false, not "$other".'),
};

int _readPort() {
  final text = _setting('PORT') ?? '8080';
  final port = int.tryParse(text);
  if (port == null || port < 0 || port > 65535) {
    throw StateError('PORT must be a number from 0 to 65535, not "$text".');
  }
  return port;
}

void _fail(String message) {
  stderr.writeln(message);
  exitCode = 1;
}

/// Tavern's database, or `null` if none is configured.
Future<TavernDatabase?> _openDatabase({Uri? publicUrl}) => TavernDatabase.open(
  Platform.environment,
  // The same place next to `bin/` in this repository and in a container.
  defaultMigrations: Directory.fromUri(
    Platform.script.resolve('../migrations/'),
  ),
  // Only right in this repository. A container sets AUTH_MIGRATIONS_DIR.
  defaultAuthMigrations: Directory.fromUri(
    Platform.script.resolve('../../../packages/realm_auth/migrations/'),
  ),
  publicUrl: publicUrl,
);

/// Runs [command] on the database, which has to be configured.
Future<void> _withDatabase(
  Future<void> Function(TavernDatabase database) command,
) async {
  final database = await _openDatabase();
  if (database == null) {
    throw StateError('Set DATABASE_URL or DATABASE_URL_FILE for this command.');
  }
  try {
    await command(database);
  } finally {
    await database.close();
  }
}

Future<void> _importMenu(File file) async {
  final menu = readMenuFile(file);
  await _withDatabase((database) => database.menu.replace(menu));
  final items = menu.categories.expand((category) => category.items);
  stdout.writeln(
    'Imported ${menu.categories.length} categories, ${items.length} items.',
  );
}

Future<void> _importVenue(File file) async {
  final venue = readVenueFile(file);
  await _withDatabase((database) => database.venue.replace(venue));
  stdout.writeln('Imported the details of ${venue.branding.name}.');
}

Future<void> _resetAdmin() async {
  // Before anyone is signed out.
  final publicUrl = _readPublicUrl();
  await _withDatabase((database) async {
    final token = await database.auth.resetAdmins();
    stdout.writeln(
      'Every admin is signed out, and their passwords no longer work.\n'
      '${_setupHint(token, publicUrl)}',
    );
  });
}

/// Where people reach this server, or `null` if the operator has not said.
Uri? _readPublicUrl() {
  final text = _setting('PUBLIC_URL');
  if (text == null) {
    return null;
  }
  try {
    final url = parseHttpUri(
      text,
      'PUBLIC_URL',
      allowFragment: false,
      allowQuery: false,
    );
    // The apps and their cookies need the root of the address.
    if (url.path.isEmpty || url.path == '/') {
      return url;
    }
    // Realm's validation reports a bad value this way.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    // Explained below.
  }
  throw StateError(
    'PUBLIC_URL must be the address of this server without a path, such as '
    'https://example.com, not "$text".',
  );
}

/// Something on this computer that plays an outside service in tests. Never
/// anywhere else, because it decides which bills are paid, or gets to know guests.
Uri? _readStandIn(String name) {
  final text = _setting(name);
  if (text == null) {
    return null;
  }
  final url = Uri.tryParse(text);
  if (url != null && url.isScheme('http') && url.host == '127.0.0.1') {
    return url;
  }
  throw StateError('$name is only for tests on 127.0.0.1.');
}

/// The variables that turn each optional feature on or off, and whether it is on
/// without one.
const _switches = {
  TavernFeature.onlineOrdering: ('ONLINE_ORDERING', true),
  TavernFeature.itemOptions: ('ITEM_OPTIONS', true),
  TavernFeature.events: ('EVENTS', true),
  TavernFeature.trivia: ('TRIVIA', true),
  // Off by default, because guests can order only once the code is on display.
  TavernFeature.venueCode: ('VENUE_CODE', false),
  // Off by default, because then anybody on the internet can order.
  TavernFeature.takeaway: ('TAKEAWAY', false),
  // Off by default, because somebody has to answer the guests.
  TavernFeature.reservations: ('RESERVATIONS', false),
  // Off by default, because somebody has to play the songs.
  TavernFeature.songRequests: ('SONG_REQUESTS', false),
  // On by default, but it does nothing before somebody sets the time zone.
  TavernFeature.lateChecklists: ('LATE_CHECKLISTS', true),
  // The same, and it also needs an admin to say when.
  TavernFeature.happyHour: ('HAPPY_HOUR', true),
};

/// Which optional features the venue starts with, and what is wrong with the
/// settings for them. Once an admin has decided about one in the staff app, its
/// settings no longer count, so their problems must not stop the server then.
({FeaturesDto features, Map<TavernFeature, String> problems}) _readFeatures({
  required bool hasPublicUrl,
}) {
  final problems = <TavernFeature, String>{};
  T? read<T>(TavernFeature feature, T? Function() setting) {
    try {
      return setting();
      // The settings report a bad value this way.
      // ignore: avoid_catching_errors
    } on StateError catch (e) {
      problems[feature] = e.message;
      return null;
    }
  }

  final timeZone = _setting('TIME_ZONE');
  final wanted = {
    for (final MapEntry(key: feature, value: (name, ifUnset))
        in _switches.entries)
      if (read(feature, () => _readSwitch(name, ifUnset: ifUnset)) ?? false)
        feature,
  };
  if (wanted.contains(TavernFeature.takeaway) && timeZone == null) {
    problems[.takeaway] =
        'TAKEAWAY needs TIME_ZONE too, such as Europe/London, so that guests '
        'cannot order while the venue is closed.';
  }
  if (wanted.contains(TavernFeature.reservations) && timeZone == null) {
    problems[.reservations] =
        'RESERVATIONS needs TIME_ZONE too, such as Europe/London, so that guests '
        'cannot reserve a table while the venue is closed.';
  }
  final source = read(
    .weather,
    () => _readWeatherSource(hasPublicUrl: hasPublicUrl),
  );
  if (_setting('WEATHER_LOCATION') == null) {
    problems.remove(TavernFeature.weather); // Nobody has asked for it yet.
  }
  final place = read(.weather, _readWeatherPlace);
  return (
    features: FeaturesDto(
      wanted: {...wanted, if (place != null) .weather},
      timeZone: timeZone,
      weatherPlace: place,
      weatherSource: source ?? (hasPublicUrl ? .metNorway : .arso),
      usableWeatherSources: {if (hasPublicUrl) .metNorway, .arso},
    ),
    problems: problems,
  );
}

WeatherPlace? _readWeatherPlace() {
  final text = _setting('WEATHER_LOCATION');
  return text == null
      ? null
      : WeatherPlace.tryParse(text) ??
            (throw StateError(
              'WEATHER_LOCATION must be a latitude and a longitude in degrees, '
              'such as 51.4779,-0.0015, not "$text".',
            ));
}

WeatherSource _readWeatherSource({required bool hasPublicUrl}) =>
    switch (_setting('WEATHER_SOURCE')) {
      null || 'met-norway' when hasPublicUrl => .metNorway,
      null || 'met-norway' => throw StateError(
        'WEATHER_LOCATION needs PUBLIC_URL too, because MET Norway wants to '
        'know who asks.',
      ),
      'arso' => .arso,
      final source => throw StateError(
        'WEATHER_SOURCE must be met-norway or arso, not "$source".',
      ),
    };

String _decidedHint(Set<TavernFeature> features) {
  final names = {
    for (final feature in features)
      ...switch (feature) {
        .weather => ['WEATHER_LOCATION', 'WEATHER_SOURCE'],
        .takeaway => ['TAKEAWAY', 'TIME_ZONE'],
        .reservations => ['RESERVATIONS', 'TIME_ZONE'],
        .lateChecklists => ['LATE_CHECKLISTS', 'TIME_ZONE'],
        .happyHour => ['HAPPY_HOUR', 'TIME_ZONE'],
        _ => [?_switches[feature]?.$1],
      },
  }; // Two of them can need the same one.
  return 'Admins have decided about these in the staff app, so the settings of '
      'this server no longer count for them: ${names.join(', ')}.';
}

/// Deletes the guests' names and phone numbers when nobody needs them any more.
Future<void> _forgetGuests(ReservationService? reservations) async {
  try {
    await reservations?.forgetOld();
  } on Object catch (e) {
    // The database may be back in a minute.
    stderr.writeln('Could not delete old reservations: ${e.runtimeType}');
  }
}

/// Tells staff about checklists that are late, if the venue wants that.
Future<void> _tellLate(TavernDatabase database, FeatureService features) async {
  try {
    await database.tellLateChecklists(features);
  } on Object catch (e) {
    // The database may be back in a minute.
    stderr.writeln('Could not look for late checklists: ${e.runtimeType}');
  }
}

const _weatherHint =
    'There is no forecast: admins have chosen MET Norway in the staff app, which '
    'needs PUBLIC_URL, because it wants to know who asks.';

const _venueHint =
    'No venue details yet, so guests see a placeholder. Admins can add them in '
    'the staff app, or import them with `tavern_server import-venue <file>`.';

String _unreadableHint(List<IntegrationProvider> providers) =>
    'The saved API keys for ${providers.map((p) => p.name).join(', ')} cannot be '
    'read. Set REALM_MASTER_KEY to the master key that they were saved with, '
    'or enter them again in the staff app.';

/// The token is behind the `#`, which browsers never send to a server.
String _setupHint(String token, Uri? publicUrl) {
  final path = '/staff/#/setup/$token';
  return publicUrl == null
      ? 'To create the admin account, open this path at the address of this '
            'server within an hour: $path'
      : 'To create the admin account, open this link within an hour: '
            '${publicUrl.resolve(path)}';
}

Future<void> _serve() async {
  // Check every setting before the database is migrated. Only the settings of
  // the optional features, which admins may have replaced, and listening on the
  // address can still fail after that. This is
  // accepted: migrations only add things, so an older server keeps working and
  // the next start carries on.
  final menuFile = _setting('TAVERN_MENU_FILE');
  final venueFile = _setting('TAVERN_VENUE_FILE');
  if (readSecret(Platform.environment, 'DATABASE_URL') != null) {
    for (final (name, file, command) in [
      ('TAVERN_MENU_FILE', menuFile, 'import-menu'),
      ('TAVERN_VENUE_FILE', venueFile, 'import-venue'),
    ]) {
      if (file != null) {
        throw StateError(
          'Set either a database or $name, not both. To load the file into the '
          'database, run `tavern_server $command <file>`.',
        );
      }
    }
  }
  final port = _readPort();
  final publicUrl = _readPublicUrl();
  final host = _setting('HOST') ?? '127.0.0.1';
  final address =
      (await InternetAddress.lookup(host)).firstOrNull ??
      InternetAddress.loopbackIPv4;
  final venue = venueFile == null ? null : readVenueFile(File(venueFile));
  final besteronStandIn = _readStandIn('BESTERON_STAND_IN');
  final messagesStandIn = _readStandIn('MESSAGES_STAND_IN');
  final (features: defaults, :problems) = _readFeatures(
    hasPublicUrl: publicUrl != null,
  );
  final weatherClient = http.Client();

  final database = await _openDatabase(publicUrl: publicUrl);
  if (database == null) {
    if (problems.values.firstOrNull case final problem?) {
      throw StateError(problem);
    }
    if (defaults.wanted.contains(TavernFeature.reservations)) {
      throw StateError(
        'RESERVATIONS needs a database: set DATABASE_URL or DATABASE_URL_FILE.',
      );
    }
    stdout.writeln('No DATABASE_URL set: running without a database.');
  }
  ReservationService? reservations;
  try {
    // From now on it counts how long the server has been running.
    final health = database?.health;
    final needsVenue =
        (await database?.venue.load())?.branding ==
        InMemoryVenueRepository.placeholder.branding;
    final onlinePayments = database?.onlinePayments(
      besteronStandIn: besteronStandIn,
    );
    final features = await database?.features(
      defaults,
      problems: problems,
      openWeather: (place, source) => switch (source) {
        .arso => Arso(weatherClient, place: place),
        .metNorway => MetNorway(
          weatherClient,
          place: place,
          publicUrl: publicUrl!, // Without it, this source is not usable.
        ),
      },
    );
    // Also while they are off: what guests reserved before that has to go too.
    reservations = features == null
        ? null
        : database?.reservationsBy(
            database.clockOf(features),
            messagesStandIn: messagesStandIn,
          );
    final app = createTavernServerApp(
      venue: database?.venue ?? InMemoryVenueRepository(venue),
      menu:
          database?.menu ??
          (menuFile == null
              ? null
              : InMemoryMenuRepository(readMenuFile(File(menuFile)))),
      staff: database?.staff,
      menuEditing: database?.menuEditing,
      happyHours: features == null ? null : database?.happyHoursOf(features),
      tables: database?.tables,
      orders: database?.orders,
      tickets: database?.tickets,
      bills: database?.bills,
      cashReports: database?.cashReports,
      shifts: database?.shifts,
      recipes: database?.recipes,
      checklists: database?.checklists,
      branding: database?.branding,
      openingHours: database?.openingHours,
      events: database?.eventPublishing,
      trivia: database?.trivia,
      statistics: database?.statistics,
      activity: database?.activity,
      tillStatistics: database?.tillStatistics,
      stock: database?.stock,
      integrations: database?.integrations,
      fiscal: database?.fiscal,
      calls: database?.calls,
      onlinePayments: onlinePayments,
      assistant: database?.assistant,
      weather: () => features?.weather,
      health: health,
      live: database?.live,
      push: database?.push,
      orderNotices: database?.orderNotices,
      venueCode: database?.venueCode,
      takeaway: features == null
          ? null
          : database?.takeawayBy(database.clockOf(features)),
      songs: database?.songs,
      reservations: reservations,
      features: features,
      // Without a database there is nowhere to keep anything.
      capabilities: () =>
          features?.capabilities ??
          VenueCapabilities(itemOptionsEnabled: defaults.isOn(.itemOptions)),
      trustProxy: _setting('TRUST_PROXY') == 'true',
    );
    final unreadableKeys =
        await database?.integrations.useNewestMasterKey() ?? const [];
    // Now, so that the operator can remove an older master key after this.
    await database?.push.key();
    final setupToken = await database?.auth.newSetupToken();
    await _forgetGuests(reservations);
    database?.fiscalWorker.start();
    database?.tillSalesWorker.start();
    await _serveUntilStopped(
      app,
      address,
      port,
      everyMinute: () async {
        await features?.catchUp();
        await [
          ?onlinePayments?.checkUnpaid(),
          _forgetGuests(reservations),
          ?reservations?.sendMessages(),
          if (features != null) _tellLate(database!, features),
        ].wait;
      },
      hints: [
        if (needsVenue) _venueHint,
        if (unreadableKeys.isNotEmpty) _unreadableHint(unreadableKeys),
        if (features != null && features.decided.isNotEmpty)
          _decidedHint(features.decided),
        if (features?.now case final now?
            when now.wanted.contains(TavernFeature.weather) &&
                now.needOf(.weather) == .weatherSource)
          _weatherHint,
        if (setupToken != null) _setupHint(setupToken, publicUrl),
      ],
    );
  } finally {
    // First, so that the till's answer to a sale is not lost.
    await database?.fiscalWorker.stop();
    await database?.tillSalesWorker.stop();
    await reservations?.close();
    weatherClient.close();
    // Open connections would keep the program running after a failed start.
    await database?.close();
  }
}

Future<void> _serveUntilStopped(
  RelicApp app,
  InternetAddress address,
  int port, {
  required List<String> hints,
  required Future<void> Function() everyMinute,
}) async {
  final server = await app.serve(
    address: address,
    port: port,
    // By default only 128 can connect at once, and a phone that finds no room
    // waits for a second.
    backlog: 1024,
  );
  stdout.writeln(
    'tavern_server listening on ${address.address}:${server.port}',
  );
  hints.forEach(stdout.writeln);

  final shutdown = Completer<void>();
  final subs = <StreamSubscription<ProcessSignal>>[
    ProcessSignal.sigint.watch().listen((_) {
      if (!shutdown.isCompleted) {
        shutdown.complete();
      }
    }),
    if (!Platform.isWindows)
      ProcessSignal.sigterm.watch().listen((_) {
        if (!shutdown.isCompleted) {
          shutdown.complete();
        }
      }),
  ];

  final timer = Timer.periodic(
    const Duration(minutes: 1),
    (_) => unawaited(everyMinute()),
  );
  await shutdown.future;
  timer.cancel();
  for (final sub in subs) {
    await sub.cancel();
  }
  await app.close();
}
