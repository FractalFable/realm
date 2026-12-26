import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// When the tests happen, in the time of the device.
final now = DateTime(2026, 12, 30, 21, 15);

final offline = ApiError(code: .networkError, message: 'Offline.');
final refused = ApiError(code: .forbidden, message: 'No.');

const people = [
  ActivityPersonDto(accountId: 'a1', name: 'Ana'),
  ActivityPersonDto(accountId: 'a2', name: 'Bor'),
];

Money eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

const _table = GuestTableDto(name: '12', zone: 'Terrace');

/// One of each kind, and a few variants, the newest first.
List<ActivityDto> sampleEntries() {
  final lager = LocalizedText(const {'en': 'Lager', 'sl': 'Pivo'});
  var minutes = 0;
  ActivityDto add(
    ActivityKind kind, {
    String? by = 'Ana',
    GuestTableDto? table = _table,
    int? orderNumber,
    Money? amount,
    int? percentOff,
    int? quantity,
    LocalizedText? item,
    PaymentMethod? method,
    String? reason,
    String? stockName,
    StockLevel? stockChange,
    bool isPoured = false,
    IntegrationProvider? provider,
    ActivityChangeDto? change,
  }) => ActivityDto(
    id: 'entry:${minutes += 97}',
    kind: kind,
    at: now.subtract(Duration(minutes: minutes)),
    by: by,
    table: table,
    orderNumber: orderNumber,
    amount: amount,
    percentOff: percentOff,
    quantity: quantity,
    item: item,
    method: method,
    reason: reason,
    stockName: stockName,
    stockChange: stockChange,
    isPoured: isPoured,
    provider: provider,
    change: change,
  );
  return [
    add(.discount, amount: eur(-440), percentOff: 20, quantity: 5),
    add(
      .discount,
      amount: eur(76),
      percentOff: 0,
      quantity: 2,
      item: lager,
      by: 'Bor',
    ),
    add(
      .itemRemoved,
      amount: eur(-380),
      quantity: 1,
      item: lager,
      orderNumber: 41,
    ),
    add(
      .orderCancelled,
      amount: eur(-1250),
      orderNumber: 40,
      table: const GuestTableDto(name: 'Eva', zone: null, isTakeaway: true),
    ),
    add(.paymentUndone, amount: eur(-1250), method: .card, by: 'Bor'),
    add(.refund, amount: eur(-500), method: .cash, reason: 'Cold soup'),
    add(.excessReturned, amount: eur(-900), by: null),
    add(.receiptByHand, amount: eur(2200)),
    add(.receiptCorrected, amount: eur(500)),
    for (final (kind, level, isPoured) in <(ActivityKind, StockLevel, bool)>[
      (.stockCounted, const StockLevel(inStock: -1, openMl: -4500), true),
      (.stockCounted, const StockLevel(inStock: 0), true),
      (.stockOpened, const StockLevel(inStock: -1, openMl: 50000), true),
      (.stockReceived, const StockLevel(inStock: 24), false),
    ])
      add(
        kind,
        table: null,
        stockName: isPoured ? 'Lager keg' : 'Cola bottles',
        stockChange: level,
        isPoured: isPoured,
      ),
    add(.keySaved, table: null, provider: .payments, by: 'Bor'),
    add(.keyDeleted, table: null, provider: .aiLlm, by: 'Bor'),
    for (final (kind, change) in _changes(lager))
      add(kind, table: null, change: change),
  ];
}

List<(ActivityKind, ActivityChangeDto)> _changes(LocalizedText lager) {
  final milk = LocalizedText(const {'en': 'Milk', 'sl': 'Mleko'});
  final drinks = LocalizedText(const {'en': 'Drinks', 'sl': 'Pijače'});
  HappyHourDto happyHour({Set<String>? categories}) => HappyHourDto(
    id: 'h1',
    days: const {.monday, .friday},
    hours: .parse(opens: '17:00', closes: '19:00'),
    percentOff: 50,
    categoryIds: categories,
  );
  return [
    (.menuItemAdded, ActivityChangeDto(item: lager, price: eur(380))),
    (
      .menuItemChanged,
      ActivityChangeDto(
        item: lager,
        oldItem: LocalizedText(const {'en': 'Pale lager', 'sl': 'Pivo'}),
        price: eur(400),
        oldPrice: eur(380),
        parts: const {
          .name,
          .description,
          .price,
          .category,
          .allergens,
          .choices,
        },
      ),
    ),
    (.menuItemDeleted, ActivityChangeDto(item: lager)),
    (.menuCategoryAdded, ActivityChangeDto(item: drinks)),
    (
      .menuCategoryChanged,
      ActivityChangeDto(item: drinks, parts: const {.station}),
    ),
    (.menuCategoryDeleted, ActivityChangeDto(item: drinks)),
    (.optionGroupAdded, ActivityChangeDto(item: milk)),
    (
      .optionGroupChanged,
      ActivityChangeDto(item: milk, parts: const {.range, .options}),
    ),
    (.optionGroupDeleted, ActivityChangeDto(item: milk)),
    (.soldOut, ActivityChangeDto(item: lager)),
    (.availableAgain, ActivityChangeDto(item: lager)),
    (
      .menuImported,
      ActivityChangeDto(counts: (added: 0, changed: 3, removed: 1)),
    ),
    (.happyHourAdded, ActivityChangeDto(happyHour: happyHour())),
    (
      .happyHourChanged,
      ActivityChangeDto(happyHour: happyHour(categories: const {'c1'})),
    ),
    (.happyHourDeleted, ActivityChangeDto(happyHour: happyHour())),
    (
      .featureOn,
      ActivityChangeDto(feature: .takeaway, parts: const {.timeZone}),
    ),
    (.featureOff, ActivityChangeDto(feature: .trivia)),
    (
      .featureChanged,
      ActivityChangeDto(
        feature: .weather,
        parts: const {.weatherPlace, .weatherSource},
      ),
    ),
    (
      .brandingChanged,
      ActivityChangeDto(
        name: 'Example Venue',
        oldName: 'Example Bar',
        parts: const {.name, .color, .tagline},
      ),
    ),
    (
      .brandingChanged, // The first time, so it had no name before.
      ActivityChangeDto(name: 'Example Bar', parts: const {.name, .color}),
    ),
    (.logoChanged, ActivityChangeDto()),
    (.logoDeleted, ActivityChangeDto()),
    (.weeklyHoursChanged, ActivityChangeDto()),
    (
      .specialDaysChanged,
      ActivityChangeDto(
        days: [
          for (var day = 24; day <= 30; day++) DateTime.utc(2026, 12, day),
        ],
      ),
    ),
    (.tableAdded, ActivityChangeDto(table: _table)),
    (
      .tableChanged,
      ActivityChangeDto(
        table: _table,
        oldTable: const GuestTableDto(name: '7', zone: null),
      ),
    ),
    (.tableDeleted, ActivityChangeDto(table: _table)),
    (.tableCodeRenewed, ActivityChangeDto(table: _table)),
    (.floorPlanChanged, ActivityChangeDto()),
    (.venueCodeRenewed, ActivityChangeDto()),
    (.tillChanged, ActivityChangeDto()),
    (.staffAdded, ActivityChangeDto(name: 'Cene', role: .member)),
    (.staffRenamed, ActivityChangeDto(name: 'Cene K.', oldName: 'Cene')),
    (.staffRoleChanged, ActivityChangeDto(name: 'Cene K.', role: .admin)),
    (.staffDisabled, ActivityChangeDto(name: 'Cene K.')),
    (.staffEnabled, ActivityChangeDto(name: 'Cene K.')),
    (.staffInvitedAgain, ActivityChangeDto(name: 'Cene K.')),
    (.idleLimitChanged, ActivityChangeDto(minutes: 60)),
  ];
}
