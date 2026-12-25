# packages/tavern_weather

- **Purpose**: The weather forecast for the venue, shown to Tavern staff next to each day.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_weather.dart` (`WeatherDayButton`, `WeatherFooter`, `WeatherDay`, `WeatherCubit`, `WeatherRepository`, `ApiWeatherRepository`, `FakeWeatherRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_weather`.
- **Invariants**: Whoever shows the weather also shows `WeatherFooter`, because the license of the data asks for the credit; without a forecast, the screen around it works as usual; the device's time zone counts as the venue's; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
