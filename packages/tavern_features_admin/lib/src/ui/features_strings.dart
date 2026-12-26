import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum FeaturesStrings {
  en(
    title: 'Features',
    intro: 'What you turn on or off here changes at once, for guests and staff. Pages that are open may need a moment, or have to be opened again.',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    save: 'Save',
    turnOn: 'Turn on',
    cancel: 'Cancel',
    timeZone: 'Time zone',
    timeZoneHint: 'Such as Europe/London',
    timeZoneHelp: 'Where the venue is. Tavern then knows when it is open, and when something is late.',
    badTimeZone: 'There is no such time zone. Write it like Europe/London, with capital letters.',
    place: 'Latitude and longitude',
    placeHint: 'Such as 51.4779, -0.0015',
    placeHelp: 'In degrees. Many online maps show both numbers when you right-click the venue.',
    badPlace: 'Enter two numbers with decimal points and a comma between them.',
    source: 'Forecast from',
    metNorway: 'MET Norway (worldwide)',
    arso: 'ARSO (Slovenia)',
    badSource: 'This server cannot use that weather service.',
    needsOrdering: 'Needs ordering at the table.',
    needsOrderingOrSongs: 'Needs ordering at the table, or song requests.',
    change: 'Change',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
    names: {
      .onlineOrdering: 'Ordering at the table',
      .takeaway: 'Takeaway',
      .venueCode: 'Venue code',
      .reservations: 'Reservations',
      .songRequests: 'Song requests',
      .itemOptions: 'Choices and extras',
      .events: 'Events and photos',
      .trivia: 'Quiz',
      .weather: 'Weather forecast',
      .lateChecklists: 'Late checklists',
      .happyHour: 'Happy hour',
    },
    descriptions: {
      .onlineOrdering: 'Guests order from their phone, and call the staff. Without it, they can only read the menu.',
      .takeaway: 'Anybody with your address can order and collect, while you are open.',
      .venueCode: 'Guests at a table type a code, so that nobody orders from home. Write the code from Orders on a board first, or nobody can order.',
      .reservations: 'Guests ask for a table on some day, with a name and a phone number. Somebody has to answer them under Reservations. If you turn this off, those that you have stay there.',
      .songRequests:
          'Guests at a table ask for songs. Somebody has to play them.',
      .itemOptions: 'Items on the menu can have choices and paid extras, such as the kind of milk.',
      .events: 'Guests see your events and photo galleries next to the menu.',
      .trivia: 'Tables play a quiz against each other on their phones.',
      .weather: 'Staff see the forecast next to their shifts.',
      .lateChecklists: 'A notification when the time for a checklist is over and something on it is not done. It goes to every device with notifications turned on.',
      .happyHour: 'Things on the menu cost less at the hours that you choose. It changes nothing until you have chosen some.',
    },
  ),
  sl(
    title: 'Funkcije',
    intro: 'Kar tukaj vklopite ali izklopite, se takoj spremeni za goste in osebje. Odprte strani morda potrebujejo trenutek ali pa jih je treba znova odpreti.',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    save: 'Shrani',
    turnOn: 'Vklopi',
    cancel: 'Prekliči',
    timeZone: 'Časovni pas',
    timeZoneHint: 'Na primer Europe/Ljubljana',
    timeZoneHelp:
        'Kje je lokal. Tavern potem ve, kdaj je odprt in kdaj kaj zamuja.',
    badTimeZone: 'Tega časovnega pasu ni. Zapišite ga kot Europe/Ljubljana, z velikimi začetnicami.',
    place: 'Zemljepisna širina in dolžina',
    placeHint: 'Na primer 46.0511, 14.5051',
    placeHelp: 'V stopinjah. Številki pokaže veliko spletnih zemljevidov, če lokal kliknete z desno tipko.',
    badPlace: 'Vnesite dve števili z decimalno piko in vejico med njima.',
    source: 'Vir napovedi',
    metNorway: 'MET Norway (ves svet)',
    arso: 'ARSO (Slovenija)',
    badSource: 'Ta strežnik ne more uporabljati te vremenske službe.',
    needsOrdering: 'Potrebuje naročanje pri mizi.',
    needsOrderingOrSongs: 'Potrebuje naročanje pri mizi ali glasbene želje.',
    change: 'Spremeni',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
    names: {
      .onlineOrdering: 'Naročanje pri mizi',
      .takeaway: 'Za s seboj',
      .venueCode: 'Koda lokala',
      .reservations: 'Rezervacije',
      .songRequests: 'Glasbene želje',
      .itemOptions: 'Izbire in dodatki',
      .events: 'Dogodki in fotografije',
      .trivia: 'Kviz',
      .weather: 'Vremenska napoved',
      .lateChecklists: 'Zamujena opravila',
      .happyHour: 'Srečne urice',
    },
    descriptions: {
      .onlineOrdering: 'Gostje naročajo s telefonom in pokličejo osebje. Brez tega lahko le berejo meni.',
      .takeaway:
          'Vsakdo z vašim naslovom lahko naroči in prevzame, ko ste odprti.',
      .venueCode: 'Gostje pri mizi vpišejo kodo, da nihče ne naroča od doma. Kodo iz razdelka Naročila najprej napišite na tablo, sicer ne more naročiti nihče.',
      .reservations: 'Gostje z imenom in telefonsko številko prosijo za mizo na izbrani dan. Nekdo jim mora odgovoriti v razdelku Rezervacije. Če to izklopite, dosedanje rezervacije ostanejo tam.',
      .songRequests:
          'Gostje pri mizi prosijo za pesmi. Nekdo jih mora predvajati.',
      .itemOptions: 'Artikli na meniju imajo lahko izbire in plačljive dodatke, na primer vrsto mleka.',
      .events: 'Gostje ob meniju vidijo vaše dogodke in galerije fotografij.',
      .trivia: 'Mize na telefonih tekmujejo v kvizu.',
      .weather: 'Osebje ob izmenah vidi napoved.',
      .lateChecklists: 'Obvestilo, ko čas za seznam opravil poteče in na njem kaj še ni opravljeno. Dobijo ga vse naprave z vklopljenimi obvestili.',
      .happyHour: 'Ob urah, ki jih izberete, so stvari na meniju cenejše. Dokler jih ne izberete, se nič ne spremeni.',
    },
  );

  const FeaturesStrings({
    required this.title,
    required this.intro,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.save,
    required this.turnOn,
    required this.cancel,
    required this.timeZone,
    required this.timeZoneHint,
    required this.timeZoneHelp,
    required this.badTimeZone,
    required this.place,
    required this.placeHint,
    required this.placeHelp,
    required this.badPlace,
    required this.source,
    required this.metNorway,
    required this.arso,
    required this.badSource,
    required this.needsOrdering,
    required this.needsOrderingOrSongs,
    required this.change,
    required this.unreachable,
    required this.failed,
    required this.names,
    required this.descriptions,
  });

  final String title;
  final String intro;
  final String loading;
  final String retry;
  final String refresh;
  final String save;
  final String turnOn;
  final String cancel;
  final String timeZone;
  final String timeZoneHint;
  final String timeZoneHelp;
  final String badTimeZone;
  final String place;
  final String placeHint;
  final String placeHelp;
  final String badPlace;
  final String source;
  final String metNorway;
  final String arso;
  final String badSource;
  final String needsOrdering;
  final String needsOrderingOrSongs;
  final String change;
  final String unreachable;
  final String failed;

  /// What each feature is called.
  final Map<TavernFeature, String> names;

  /// What each feature does.
  final Map<TavernFeature, String> descriptions;

  /// The texts in the language of the device, or in English.
  static FeaturesStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// The name of [source].
  String sourceName(WeatherSource source) => switch (source) {
    .metNorway => metNorway,
    .arso => arso,
  };

  /// What has to be turned on before a feature with this [need] can work, or
  /// `null` if it is nothing of that kind.
  String? needs(FeatureNeed? need) => switch (need) {
    .ordering => needsOrdering,
    .orderingOrSongs => needsOrderingOrSongs,
    .timeZone || .weatherPlace || .weatherSource || null => null,
  };

  /// What to tell someone about [error].
  String explain(ApiError error) => switch (error) {
    ApiError(code: .networkError || .serviceUnavailable) => unreachable,
    ApiError(fieldErrors: {'timeZone': _}) => badTimeZone,
    ApiError(fieldErrors: {'weatherPlace': _}) => badPlace,
    ApiError(fieldErrors: {'weatherSource': _}) => badSource,
    _ => failed,
  };
}
