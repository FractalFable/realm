import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../activity/staff_changes.dart';

/// What admins have decided in the staff app. The rest is `null` or missing.
typedef SavedFeatures = ({
  Map<TavernFeature, bool> switches,
  String? timeZone,
  WeatherPlace? weatherPlace,
  WeatherSource? weatherSource,
});

/// Stores in Postgres what admins have turned on and off.
class FeatureRepository(final Pool<void> _database) {
  /// Reads everything that admins have decided.
  Future<SavedFeatures> load() => _database.runTx((tx) async {
    final names = TavernFeature.values.asNameMap();
    final switches = await tx.execute(
      'SELECT feature, is_on FROM feature_switches',
    );
    final details = await tx.execute('''
SELECT time_zone, weather_latitude, weather_longitude, weather_source
FROM feature_details''');
    final [timeZone, latitude, longitude, source] =
        details.firstOrNull ?? const [null, null, null, null];
    return (
      switches: {
        for (final [name, isOn] in switches)
          // A newer server may have known more of them.
          ?names[name]: isOn! as bool,
      },
      timeZone: timeZone as String?,
      weatherPlace: latitude == null
          ? null
          : WeatherPlace.tryParse('$latitude,$longitude'),
      weatherSource: WeatherSource.values.asNameMap()[source],
    );
  });

  /// Stores [change]. Details that it does not name stay as they are. The
  /// activity log says that the account [by] did [noted], or nothing if that is
  /// `null`.
  Future<void> save(
    ChangeFeatureRequest change, {
    required (ActivityKind, ActivityChangeDto)? noted,
    required String by,
  }) => _database.runTx((tx) async {
    await tx.execute(
      Sql.named('''
INSERT INTO feature_switches (feature, is_on)
VALUES (@feature:text, @isOn:boolean)
ON CONFLICT (feature) DO UPDATE SET is_on = excluded.is_on'''),
      parameters: {'feature': change.feature.name, 'isOn': change.isOn},
    );
    await tx.execute(
      Sql.named('''
INSERT INTO feature_details AS old
  (time_zone, weather_latitude, weather_longitude, weather_source)
VALUES (@zone:text, @latitude:float8, @longitude:float8, @source:text)
ON CONFLICT (only_row) DO UPDATE SET
  time_zone = coalesce(excluded.time_zone, old.time_zone),
  weather_latitude = coalesce(excluded.weather_latitude, old.weather_latitude),
  weather_longitude =
    coalesce(excluded.weather_longitude, old.weather_longitude),
  weather_source = coalesce(excluded.weather_source, old.weather_source)'''),
      parameters: {
        'zone': change.timeZone,
        'latitude': change.weatherPlace?.latitude,
        'longitude': change.weatherPlace?.longitude,
        'source': change.weatherSource?.name,
      },
    );
    if (noted case (final kind, final what)?) {
      await noteChange(tx, kind, what, by: by);
    }
  });
}
