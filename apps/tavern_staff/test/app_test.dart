import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_activity/tavern_activity.dart';
import 'package:tavern_assistant/tavern_assistant.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_branding/tavern_branding.dart';
import 'package:tavern_cash_reports/tavern_cash_reports.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_events_admin/tavern_events_admin.dart';
import 'package:tavern_features_admin/tavern_features_admin.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';
import 'package:tavern_health/tavern_health.dart';
import 'package:tavern_hours_admin/tavern_hours_admin.dart';
import 'package:tavern_integrations/tavern_integrations.dart';
import 'package:tavern_menu_admin/tavern_menu_admin.dart';
import 'package:tavern_notifications/tavern_notifications.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_order_entry/tavern_order_entry.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_push_device/tavern_push_device.dart';
import 'package:tavern_recipes/tavern_recipes.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';
import 'package:tavern_shifts/tavern_shifts.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';
import 'package:tavern_staff/src/app.dart';
import 'package:tavern_staff/src/bill_closing.dart';
import 'package:tavern_staff/src/muted_sounds.dart';
import 'package:tavern_staff/src/order_board.dart';
import 'package:tavern_staff/src/order_entry.dart';
import 'package:tavern_staff/src/settings.dart';
import 'package:tavern_staff/src/staff_texts.dart';
import 'package:tavern_staff/src/station_display.dart';
import 'package:tavern_staff_admin/tavern_staff_admin.dart';
import 'package:tavern_statistics/tavern_statistics.dart';
import 'package:tavern_stock/tavern_stock.dart';
import 'package:tavern_tables/tavern_tables.dart';
import 'package:tavern_tickets/tavern_tickets.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';
import 'package:tavern_venue_code/tavern_venue_code.dart';
import 'package:tavern_weather/tavern_weather.dart';

final _venue = VenueBootstrap(
  branding: VenueBranding(name: 'Example Venue', primaryColorArgb: 0xFF6B2D5C),
);

FakeAuthRepository _signedIn({bool isAdmin = false}) => FakeAuthRepository(
  session: SessionDto(
    accountId: 'a1',
    email: 'ana@example.com',
    role: isAdmin ? .admin : .member,
    idleMinutes: 30,
  ),
  name: 'Ana',
);

FakeMenuAdminRepository _menu() => FakeMenuAdminRepository(
  MenuDto(
    categories: [
      MenuCategoryDto(
        id: 'drinks',
        name: LocalizedText(const {'en': 'Drinks'}),
        items: [
          MenuItemDto(
            id: 'lager',
            name: LocalizedText(const {'en': 'House lager'}),
            price: Money(minorUnits: 380, currencyCode: 'EUR'),
          ),
        ],
      ),
    ],
  ),
);

const _boss = StaffMemberDto(
  accountId: 'a1',
  displayName: 'Ana',
  email: 'ana@example.com',
  role: .admin,
  status: .active,
);

FakeHealthRepository _health() => FakeHealthRepository(
  ServerHealthDto(
    checkedAt: DateTime.utc(2030),
    startedAt: DateTime.utc(2029, 12),
    databaseDelay: const Duration(milliseconds: 1),
    databaseBytes: 1000000,
    lastBackupAt: DateTime.utc(2029, 12, 31, 20),
    services: const [],
  ),
);

FakeStaffReservationRepository _reservations() =>
    FakeStaffReservationRepository(now: DateTime.utc(2026, 6, 19, 18));

void main() {
  testWidgets('only staff who are signed in see the app', (tester) async {
    final staff = _signedIn();
    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: staff,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ana'), findsOneWidget);
    await tester.tap(find.text('Bills'));
    await tester.tap(find.byKey(const ValueKey('auth_sign_out_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tavern_staff_scaffold')), findsNothing);
    expect(find.text('Example Venue'), findsOneWidget);
    expect(staff.session, isNull);
  });

  testWidgets('sections come and go with the features', (tester) async {
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin);
    final features = FakeFeatureRepository();
    VenueBootstrap served() => _venue.copyWith(
      capabilities: VenueCapabilities(
        songRequestsEnabled: features.features.isOn(.songRequests),
        reservationsEnabled: features.features.isOn(.reservations),
        triviaEnabled: features.features.isOn(.trivia),
        venueCodeEnabled: features.features.isOn(.venueCode),
      ),
    );
    var bootstrap = served();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.binding.setSurfaceSize(const Size(1280, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (_, setState) => TavernStaffApp(
          bootstrap: bootstrap,
          authRepository: auth,
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          reservationRepository: _reservations(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: features,
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () => setState(() => bootstrap = served()),
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Quiz'), findsOneWidget);
    expect(find.text('Songs'), findsNothing);

    await tap(find.text('Settings'));
    await tap(key('tavern_staff_features'));
    await tap(key('tavern_features_admin_songRequests_switch'));
    expect(find.text('Songs'), findsOneWidget);
    // The page is still open, although the app around it has changed.
    await tap(key('tavern_features_admin_trivia_switch'));
    expect(find.text('Quiz'), findsOneWidget); // Only the switch.

    // Another admin turns something on while somebody looks at the orders.
    await tap(find.text('Orders'));
    expect(find.text('7KQ4'), findsNothing);
    expect(find.text('Reservations'), findsNothing);
    features
      ..features = features.features
          .after(const ChangeFeatureRequest(feature: .venueCode, isOn: true))
          .after(
            const ChangeFeatureRequest(
              feature: .reservations,
              isOn: true,
              timeZone: 'UTC',
            ),
          )
      ..changeElsewhere();
    await tester.pumpAndSettle();
    expect(find.text('7KQ4'), findsOneWidget);
    expect(find.text('Reservations'), findsOneWidget);
  });

  testWidgets('an open app follows changes to the branding', (tester) async {
    final auth = _signedIn();
    Future<void> pump(VenueBranding branding) async {
      await tester.pumpWidget(
        TavernStaffApp(
          bootstrap: VenueBootstrap(branding: branding),
          authRepository: auth,
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
        ),
      );
      await tester.pumpAndSettle();
    }

    const logo = ValueKey('tavern_venue_logo');
    await pump(_venue.branding);
    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    final before = RealmStyle.of(tester.element(find.byType(RealmTopBar)))
        .colors;
    expect(find.byKey(logo), findsNothing);

    await pump(
      VenueBranding(
        name: 'Second Venue',
        primaryColorArgb: 0xFF1B5E20,
        logoUrl: Uri.parse('https://example.com/logo.png'),
      ),
    );
    expect(find.text('Second Venue — Staff'), findsOneWidget);
    expect(find.byKey(logo), findsOneWidget);
    final after = RealmStyle.of(tester.element(find.byType(RealmTopBar)))
        .colors;
    expect(after.brand, isNot(before.brand));
    // Still where they were.
    expect(find.byType(BillsScreen), findsOneWidget);
  });

  testWidgets('staff see the code for guests and takeaway among the orders', (
    tester,
  ) async {
    for (final isOn in [true, false]) {
      await tester.pumpWidget(
        TavernStaffApp(
          key: ValueKey(isOn),
          bootstrap: _venue.copyWith(
            capabilities: VenueCapabilities(
              venueCodeEnabled: isOn,
              takeawayEnabled: isOn,
            ),
          ),
          authRepository: _signedIn(),
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
          weatherRepository: FakeWeatherRepository(),
        ),
      );
      await tester.pumpAndSettle();
      for (final text in ['7KQ4', 'Guests can order without a table.']) {
        expect(find.text(text), isOn ? findsOneWidget : findsNothing);
      }
    }
  });

  testWidgets('staff see song requests in a section of their own', (
    tester,
  ) async {
    final songs = FakeSongRequestRepository();
    for (final hasSongs in [true, false]) {
      await tester.pumpWidget(
        TavernStaffApp(
          key: ValueKey(hasSongs),
          bootstrap: _venue.copyWith(
            capabilities: VenueCapabilities(songRequestsEnabled: hasSongs),
          ),
          authRepository: _signedIn(),
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: songs,
          reservationRepository: _reservations(),
          weatherRepository: FakeWeatherRepository(),
        ),
      );
      await tester.pumpAndSettle();
      final section = find.byIcon(RealmIcons.musicNotes);
      final more = find.byIcon(RealmIcons.more);
      if (!hasSongs) {
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(section, findsNothing);
        expect(songs.isListening, isFalse);
        continue;
      }
      songs.arrive(
        SongRequestDto(
          id: 'a',
          song: SongDto(title: 'Example Song'),
          status: .waiting,
          table: const GuestTableDto(name: '12', zone: null),
          requestedAt: DateTime(2026, 6, 17, 20, 15),
        ),
      );
      await tester.pumpAndSettle();
      final badge = find.byKey(const ValueKey('tavern_staff_waiting_more'));
      expect(
        find.descendant(of: badge, matching: find.text('1')),
        findsOneWidget,
      );
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(section);
      await tester.pumpAndSettle();
      expect(find.text('Example Song'), findsOneWidget);
    }
  });

  testWidgets(
    'staff see reservations in a section of their own, and on the floor',
    (tester) async {
      const table = GuestTableDto(name: '12', zone: null);
      final reservations = FakeStaffReservationRepository(
        now: DateTime.utc(2026, 6, 19, 18),
        tables: const [ReservationTableDto(id: 't12', table: table)],
      );
      for (final isOn in [true, false]) {
        await tester.pumpWidget(
          TavernStaffApp(
            key: ValueKey(isOn),
            bootstrap: _venue.copyWith(
              capabilities: VenueCapabilities(reservationsEnabled: isOn),
            ),
            authRepository: _signedIn(),
            staffRepository: FakeStaffRepository(const []),
            menuRepository: _menu(),
            checklistRepository: FakeChecklistRepository(),
            featureRepository: FakeFeatureRepository(),
            brandingRepository: FakeBrandingRepository(_venue.branding),
            hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
            logoPicker: FakeLogoPicker(),
            onBrandingChanged: () {},
            tableRepository: FakeTableRepository(const []),
            orderRepository: FakeOrderBoardRepository(),
            orderEntryRepository: FakeOrderEntryRepository(
              MenuDto(categories: const []),
            ),
            ticketRepository: FakeTicketRepository(),
            cashReportRepository: FakeCashReportRepository(),
            shiftRepository: FakeShiftRepository(),
            recipeRepository: FakeRecipeRepository(),
            assistantRepository: FakeAssistantRepository(),
            integrationRepository: FakeIntegrationRepository(),
            healthRepository: _health(),
            billRepository: FakeBillRepository(
              tables: const [BillTableDto(id: 't12', table: table)],
            ),
            notificationRepository: FakeNotificationRepository(),
            pushDevice: FakePushDevice(),
            statisticsRepository: FakeStatisticsRepository(),
            activityRepository: FakeActivityRepository(),
            eventRepository: FakeEventAdminRepository(),
            photoPicker: FakePhotoPicker(),
            fiscalRepository: FakeFiscalRepository(isOn: false),
            triviaHostRepository: FakeTriviaHostRepository(),
            triviaQuestionRepository: FakeTriviaQuestionRepository(),
            stockRepository: FakeStockRepository(),
            venueCodeRepository: FakeVenueCodeRepository(),
            songRequestRepository: FakeSongRequestRepository(),
            reservationRepository: reservations,
            weatherRepository: FakeWeatherRepository(),
          ),
        );
        await tester.pumpAndSettle();
        final section = find.byIcon(RealmIcons.armchair);
        final more = find.byIcon(RealmIcons.more);
        if (!isOn) {
          // Who has a table still comes.
          await tester.tap(more);
          await tester.pumpAndSettle();
          expect(section, findsOneWidget);
          reservations.reservations.clear();
          reservations.announce(reservationsChangedEvent);
          await tester.tapAt(Offset.zero); // Closes the menu.
          await tester.pumpAndSettle();
          await tester.tap(more);
          await tester.pumpAndSettle();
          expect(section, findsNothing);
          continue;
        }
        reservations.arrive(
          ReservationDto(
            id: 'a',
            at: DateTime.utc(2026, 6, 19, 19, 30),
            guests: 4,
            name: 'Ana Example',
            phone: '+15550100123',
            note: null,
            status: .requested,
            tableId: null,
          ),
        );
        await tester.pumpAndSettle();
        final badge = find.byKey(const ValueKey('tavern_staff_waiting_more'));
        expect(
          find.descendant(of: badge, matching: find.text('1')),
          findsOneWidget,
        );
        await tester.tap(more);
        await tester.pumpAndSettle();
        await tester.tap(section);
        await tester.pumpAndSettle();
        Future<void> tap(String key) async {
          await tester.tap(
            find.byKey(ValueKey('tavern_reservations_admin_$key')),
          );
          await tester.pumpAndSettle();
        }

        await tap('accept_a');
        await tap('table_t12');
        await tap('save_button');
        expect(
          find.descendant(of: badge, matching: find.text('1')),
          findsNothing,
        );
        await tester.tap(find.byIcon(RealmIcons.map));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('tavern_floor_table_t12')));
        await tester.pumpAndSettle();
        expect(
          find.text('Reserved for 19:30: Ana Example, 4 people'),
          findsOneWidget,
        );
        reservations.errors.add(
          ApiError(code: .networkError, message: 'Offline.'),
        );
        reservations.announce(reservationsChangedEvent);
        await tester.pumpAndSettle();
        expect(find.textContaining('may be out of date'), findsOneWidget);
      }
    },
  );

  testWidgets('a kitchen tablet gets notifications again after each sign-in', (
    tester,
  ) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue = '/kitchen';
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );
    final staff = _signedIn();
    final server = FakeNotificationRepository();
    await tester.pumpWidget(
      TavernStaffApp(
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        cashReportRepository: FakeCashReportRepository(),
        bootstrap: _venue,
        authRepository: staff,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: server,
        pushDevice: FakePushDevice(subscription: FakePushDevice.sample),
        fiscalRepository: FakeFiscalRepository(isOn: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(server.device, FakePushDevice.sample);
    await tester.tap(find.byKey(const ValueKey('auth_sign_out_button')));
    await tester.pumpAndSettle();
    server.device = null; // The server forgets it with the session.
    await tester.enterText(
      find.byKey(const ValueKey('auth_email_field')),
      'ana@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('auth_password_field')),
      'kava ob petih',
    );
    staff.session = _signedIn().session;
    await tester.tap(find.byKey(const ValueKey('auth_submit_button')));
    await tester.pumpAndSettle();
    expect(server.device, FakePushDevice.sample);
  });

  testWidgets('an invite for the person who is signed in here registers the '
      'device again', (tester) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue = '/invite/new';
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );
    final staff = _signedIn();
    final server = FakeNotificationRepository();
    await tester.pumpWidget(
      TavernStaffApp(
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        cashReportRepository: FakeCashReportRepository(),
        bootstrap: _venue,
        authRepository: staff,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: server,
        pushDevice: FakePushDevice(subscription: FakePushDevice.sample),
        fiscalRepository: FakeFiscalRepository(isOn: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(server.device, FakePushDevice.sample);
    server.device = null; // The admin's invite has ended the session.
    await tester.enterText(
      find.byKey(const ValueKey('auth_newPassword_field')),
      'kava ob petih',
    );
    await tester.tap(find.byKey(const ValueKey('auth_submit_button')));
    await tester.pumpAndSettle();
    expect(server.device, FakePushDevice.sample);
  });

  for (final (link, call) in [
    ('/setup/abc-_1', 'completeSetup'),
    ('/invite/abc-_1', 'acceptInvite'),
  ]) {
    testWidgets('opens $link, and the app after it', (tester) async {
      final staff = FakeAuthRepository();
      tester.binding.platformDispatcher.defaultRouteNameTestValue = link;
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );
      await tester.pumpWidget(
        TavernStaffApp(
          bootstrap: _venue,
          authRepository: staff,
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
        ),
      );
      await tester.pumpAndSettle();
      final email = find.byKey(const ValueKey('auth_email_field'));
      if (call == 'completeSetup') {
        await tester.enterText(email, 'ana@example.com');
      }
      await tester.enterText(
        find.byKey(const ValueKey('auth_newPassword_field')),
        'kava ob petih',
      );
      staff.session = _signedIn().session;
      await tester.tap(find.byKey(const ValueKey('auth_submit_button')));
      await tester.pumpAndSettle();
      final (method, request) = staff.calls[1]; // After looking for a session.
      expect(method, call);
      expect(request['token'], 'abc-_1');
      expect(find.text('Example Venue — Staff'), findsOneWidget);
    });
  }

  Future<void> openAt(
    WidgetTester tester,
    String address,
    FakeAuthRepository staff,
  ) async {
    final dispatcher = tester.binding.platformDispatcher
      ..defaultRouteNameTestValue = address;
    addTearDown(dispatcher.clearDefaultRouteNameTestValue);
    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: staff,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('admins manage accounts after confirming the password', (
    tester,
  ) async {
    final auth = _signedIn();
    final staff = FakeStaffRepository(const [_boss]);
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: staff,
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    expect(find.text('Staff'), findsNothing); // Not for everyone.
    await tap(find.text('More'));

    auth.session = auth.session!.copyWith(role: .admin);
    final context = tester.element(key('tavern_staff_scaffold'));
    await context.read<SessionCubit>().refresh();
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Staff'));
    await tester.enterText(key('auth_password_field'), 'kava ob petih');
    await tap(key('auth_submit_button'));
    expect(find.text('Ana · You · Admin'), findsOneWidget);

    await tap(key('tavern_staff_admin_menu_a1'));
    await tap(key('tavern_staff_admin_rename'));
    await tester.enterText(key('tavern_staff_admin_name_field'), 'Ana N.');
    auth.name = 'Ana N.';
    await tap(key('tavern_staff_admin_save_button'));
    final name = tester.widget<Text>(key('auth_signed_in_name'));
    expect(name.data, 'Ana N.');

    // The server no longer counts the password.
    auth.session = auth.session!.copyWith(isElevated: false);
    staff.errors.add(ApiError(code: .forbidden, message: 'Confirm.'));
    await tap(key('tavern_staff_admin_add_button'));
    await tester.enterText(key('tavern_staff_admin_name_field'), 'Bor');
    await tester.enterText(
      key('tavern_staff_admin_email_field'),
      'bor@example.com',
    );
    await tap(key('tavern_staff_admin_save_button'));
    expect(key('tavern_staff_admin_add_dialog'), findsNothing);
    expect(key('auth_password_field'), findsOneWidget);

    // Someone else has taken the role away.
    auth.session = auth.session!.copyWith(role: .member);
    await context.read<SessionCubit>().refresh();
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    expect(find.text('Staff'), findsNothing);
    expect(find.text('Settings'), findsWidgets);
  });

  testWidgets('everyone marks items as sold out, and admins edit the menu', (
    tester,
  ) async {
    final auth = _signedIn();
    final menu = _menu();
    Finder key(String name) => find.byKey(ValueKey('tavern_menu_admin_$name'));
    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: menu,
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(key('available_lager'));
    await tester.pumpAndSettle();
    expect(menu.menu.categories.single.items.single.isAvailable, isFalse);
    expect(key('item_menu_lager'), findsNothing);

    // The server refuses something, because the role has changed.
    auth.session = auth.session!.copyWith(role: .admin);
    menu.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tester.tap(key('available_lager'));
    await tester.pumpAndSettle();
    expect(key('item_menu_lager'), findsOneWidget);
  });

  testWidgets('admins add tables, and leave when the role is gone', (
    tester,
  ) async {
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin);
    final tables = FakeTableRepository(const []);
    Finder key(String name) => find.byKey(ValueKey('tavern_tables_$name'));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: tables,
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Tables'));
    await tap(key('add_button'));
    await tester.enterText(key('name_field'), '12');
    await tap(key('save_button'));
    expect(tables.tables.single.name, '12');
    expect(find.text('12'), findsOneWidget);

    auth.session = auth.session!.copyWith(role: .member);
    tables.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tap(key('add_button'));
    await tester.enterText(key('name_field'), '13');
    await tap(key('save_button'));
    expect(key('edit_dialog'), findsNothing);
    expect(find.text('Tables'), findsNothing);
  });

  testWidgets('everyone counts their cash', (tester) async {
    final takings = TakingsDto(
      people: [
        PersonTakingsDto(
          accountId: 'a1',
          displayName: 'Ana',
          payments: 1,
          cash: Money(minorUnits: 380, currencyCode: 'EUR'),
          card: Money(minorUnits: 0, currencyCode: 'EUR'),
        ),
      ],
      firstAt: DateTime(2030),
      lastAt: DateTime(2030),
      lastPaymentId: 1,
    );
    final reports = FakeCashReportRepository(
      open: OpenTakingsDto(own: takings, everyone: takings),
    );
    await tester.pumpWidget(
      TavernStaffApp(
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        billRepository: FakeBillRepository(),
        bootstrap: _venue,
        authRepository: _signedIn(),
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        cashReportRepository: reports,
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        fiscalRepository: FakeFiscalRepository(isOn: false),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash up'));
    await tester.pumpAndSettle();
    Finder key(String name) => find.byKey(ValueKey('tavern_cash_$name'));
    await tester.ensureVisible(key('count_button'));
    await tester.pumpAndSettle();
    await tester.tap(key('count_button'));
    await tester.pumpAndSettle();
    await tester.enterText(key('float_field'), '100');
    await tester.enterText(key('counted_field'), '103.80');
    await tester.tap(key('save_button'));
    await tester.pumpAndSettle();
    expect(find.text('Cash report 1'), findsOneWidget);
    expect(reports.reports.single.difference.minorUnits, 0);
  });

  testWidgets('everyone sees the shifts, and admins plan them', (tester) async {
    final auth = _signedIn();
    final shifts = FakeShiftRepository(
      people: const [
        ShiftPersonDto(accountId: 'a1', displayName: 'Ana', isActive: true),
      ],
    );
    Finder key(String name) => find.byKey(ValueKey('tavern_shifts_$name'));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: shifts,
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Shifts'));
    expect(key('week'), findsOneWidget);
    expect(key('add_button'), findsNothing);

    // The server refuses something, because the role has changed.
    auth.session = auth.session!.copyWith(role: .admin);
    shifts.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tap(key('refresh_button'));
    await tap(key('add_button'));
    await tap(key('person_field'));
    await tap(find.text('Ana').last);
    await tester.enterText(key('starts_field'), '8');
    await tester.enterText(key('ends_field'), '16');
    await tap(key('save_button'));
    expect(shifts.shifts.single.accountId, 'a1');
    expect(find.text('Ana (you)'), findsOneWidget);
  });

  testWidgets('a badge says how many checklists wait', (tester) async {
    final songs = FakeSongRequestRepository();
    // Open all day, so that it is due whenever the test runs.
    final checklists = FakeChecklistRepository(
      checklists: [
        ChecklistDto(
          id: 'a',
          name: 'Opening',
          tasks: const ['Lights'],
          schedule: ChecklistSchedule(
            days: Weekday.values.toSet(),
            hours: .parse(opens: '00:00', closes: '00:00'),
            everyMinutes: null,
          ),
          changedAt: DateTime(2026),
        ),
      ],
    );
    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue.copyWith(
          capabilities: const VenueCapabilities(songRequestsEnabled: true),
        ),
        authRepository: _signedIn(),
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: checklists,
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        reservationRepository: _reservations(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: songs,
        weatherRepository: FakeWeatherRepository(),
      ),
    );
    await tester.pumpAndSettle();
    final more = find.byKey(const ValueKey('tavern_staff_waiting_more'));
    Finder count(String text) =>
        find.descendant(of: more, matching: find.text(text));
    expect(count('1'), findsOneWidget);
    songs.arrive(
      SongRequestDto(
        id: 'a',
        song: SongDto(title: 'Example Song'),
        status: .waiting,
        table: const GuestTableDto(name: '12', zone: null),
        requestedAt: DateTime(2026, 6, 17, 20, 15),
      ),
    );
    await tester.pumpAndSettle();
    expect(count('2'), findsOneWidget);
    await tester.tap(find.byIcon(RealmIcons.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Checklists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lights'));
    await tester.pumpAndSettle();
    expect(checklists.ticks.single.task, 'Lights');
    expect(count('1'), findsOneWidget);
  });

  testWidgets('everyone reads the recipes, and admins write them', (
    tester,
  ) async {
    final auth = _signedIn();
    final recipes = FakeRecipeRepository();
    Finder key(String name) => find.byKey(ValueKey('tavern_recipes_$name'));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: recipes,
        checklistRepository: FakeChecklistRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Recipes'));
    expect(find.text('There are no recipes yet.'), findsOneWidget);
    expect(key('add_button'), findsNothing);

    // The server refuses something, because the role has changed.
    auth.session = auth.session!.copyWith(role: .admin);
    recipes.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tap(key('refresh_button'));
    await tap(key('add_button'));
    await tester.enterText(key('name_field'), 'Shandy');
    await tester.enterText(key('ingredients_field'), 'lager');
    await tap(key('save_button'));
    expect(recipes.recipes.single.name, 'Shandy');
    expect(find.text('Shandy'), findsOneWidget);
  });

  testWidgets('keeps the talk with the assistant until people sign out', (
    tester,
  ) async {
    final assistant = FakeAssistantRepository();
    final auth = _signedIn();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> show({required bool hasAssistant}) async {
      await tester.pumpWidget(
        TavernStaffApp(
          key: ValueKey(hasAssistant),
          bootstrap: VenueBootstrap(
            branding: _venue.branding,
            capabilities: VenueCapabilities(aiAssistantEnabled: hasAssistant),
          ),
          authRepository: auth,
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: assistant,
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> openAssistant() async {
      await tap(find.text('More'));
      await tap(find.text('Assistant'));
    }

    Future<void> ask() async {
      await tester.ensureVisible(key('tavern_assistant_example_0'));
      await tester.pumpAndSettle();
      await tap(key('tavern_assistant_example_0'));
      expect(find.text('OK.'), findsOneWidget);
    }

    await show(hasAssistant: false);
    await tap(find.text('More'));
    expect(find.text('Assistant'), findsNothing);

    await show(hasAssistant: true);
    await openAssistant();
    // Only admins can ask what was sold.
    expect(find.text('What sold best yesterday?'), findsNothing);
    await ask();
    await tap(find.text('Orders').last);
    expect(find.text('OK.'), findsNothing);
    await tap(key('tavern_staff_open_bar'));
    await tap(key('tavern_staff_back_button'));
    await openAssistant();
    expect(find.text('OK.'), findsOneWidget);

    // The same person signs in again.
    final session = auth.session;
    await tap(find.text('Sign out'));
    auth.session = session;
    await tester.enterText(key('auth_email_field'), 'ana@example.com');
    await tester.enterText(key('auth_password_field'), 'kava ob petih');
    await tap(key('auth_submit_button'));
    await openAssistant();
    expect(find.text('OK.'), findsNothing);
    await ask();

    // Somebody else signs in, without a sign-out in between.
    auth.session = const SessionDto(
      accountId: 'a2',
      email: 'bor@example.com',
      role: .member,
      idleMinutes: 30,
    );
    final sessions = tester
        .element(key('tavern_staff_scaffold'))
        .read<SessionCubit>();
    await sessions.enter(auth.session!);
    await tester.pumpAndSettle();
    await openAssistant();
    expect(find.text('OK.'), findsNothing);
    expect(key('tavern_assistant_example_0'), findsOneWidget);
  });

  testWidgets('admins manage API keys in the settings', (tester) async {
    final auth = _signedIn();
    final integrations = FakeIntegrationRepository();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: integrations,
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Settings'));
    expect(key('tavern_staff_api_keys'), findsNothing); // Not for everyone.

    auth.session = auth.session!.copyWith(role: .admin);
    final context = tester.element(key('tavern_staff_scaffold'));
    await context.read<SessionCubit>().refresh();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(key('tavern_staff_hours'), 100);
    await tester.ensureVisible(key('tavern_staff_hours'));
    await tester.pumpAndSettle();
    await tap(key('tavern_staff_hours'));
    expect(find.text('Normal week'), findsOneWidget);
    await tap(key('tavern_staff_settings_back'));
    await tester.scrollUntilVisible(key('tavern_staff_api_keys'), 100);
    await tester.ensureVisible(key('tavern_staff_api_keys'));
    await tester.pumpAndSettle();
    await tap(key('tavern_staff_api_keys'));
    await tester.enterText(key('auth_password_field'), 'kava ob petih');
    await tap(key('auth_submit_button'));
    await tap(key('tavern_integrations_edit_aiLlm'));
    await tester.enterText(key('tavern_integrations_model_field'), 'example');
    await tester.enterText(key('tavern_integrations_api_key_field'), 'new-key');
    await tap(key('tavern_integrations_confirm_button'));
    expect(integrations.lastKey, 'anthropic:example:new-key');

    // The server no longer counts the password.
    auth.session = auth.session!.copyWith(isElevated: false);
    integrations.errors.add(ApiError(code: .forbidden, message: 'Confirm.'));
    await tap(key('tavern_integrations_delete_aiLlm'));
    await tap(key('tavern_integrations_confirm_button'));
    expect(key('auth_password_field'), findsOneWidget);

    await tap(key('tavern_staff_settings_back'));
    await tester.scrollUntilVisible(key('tavern_staff_api_keys'), 100);
    expect(key('tavern_staff_api_keys'), findsOneWidget);
    await tester.scrollUntilVisible(key('tavern_staff_health'), 100);
    await tester.ensureVisible(key('tavern_staff_health'));
    await tester.pumpAndSettle();
    await tap(key('tavern_staff_health'));
    expect(find.text('No known problems.'), findsOneWidget);
  });

  testWidgets(
    'leads staff to receipts that need them, and admins to the till',
    (tester) async {
      final auth = _signedIn();
      final fiscal = FakeFiscalRepository(isOn: false);
      Finder key(String name) => find.byKey(ValueKey(name));
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        TavernStaffApp(
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
          bootstrap: _venue,
          authRepository: auth,
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          cashReportRepository: FakeCashReportRepository(),
          fiscalRepository: fiscal,
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
        ),
      );
      await tester.pumpAndSettle();
      await tap(find.text('More'));
      expect(find.text('Receipts'), findsNothing); // Nobody uses a till here.
      await tap(find.text('Cash up'));
      expect(key('tavern_staff_fiscal_notice'), findsNothing);

      // The till was on once, and a receipt from then has to be cancelled.
      fiscal
        ..corrections = [
          FiscalCorrectionDto(
            id: 1,
            kind: .undo,
            billId: 'b0',
            tableName: 'Terrace 4',
            amount: Money(minorUnits: 1250, currencyCode: 'EUR'),
            createdAt: DateTime(2026, 12, 24, 18),
          ),
        ]
        ..sayChanged();
      await tester.pumpAndSettle();
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester.getSemantics(key('tavern_staff_fiscal_notice')),
        isSemantics(
          label: 'Fiscal receipts that need you: 1',
          isLiveRegion: true,
          isButton: true,
        ),
      );
      semantics.dispose();
      await tap(key('tavern_staff_fiscal_notice'));
      await tester.ensureVisible(key('tavern_fiscal_corrected_1'));
      await tester.pumpAndSettle();
      await tap(key('tavern_fiscal_corrected_1'));
      await tap(key('tavern_fiscal_confirm'));
      expect(fiscal.corrections, isEmpty);
      // The section stays until they leave it.
      expect(find.text('Orders'), findsOneWidget);
      await tap(find.text('Orders'));
      expect(find.text('Receipts'), findsNothing);
      await tap(find.text('More'));
      expect(find.text('Receipts'), findsNothing);
      await tap(find.text('More'));
      expect(key('tavern_staff_fiscal_notice'), findsNothing);

      fiscal
        ..isOn = true
        ..all = [
          FiscalReceiptDto(
            billId: 'b1',
            version: 1,
            tableName: 'Terrace 4',
            total: Money(minorUnits: 1250, currencyCode: 'EUR'),
            closedAt: DateTime(2026, 12, 24, 18),
            status: .stopped,
            problem: .refused,
          ),
        ]
        ..sayChanged();
      await tester.pumpAndSettle();
      await tap(key('tavern_staff_fiscal_notice'));
      expect(key('tavern_staff_fiscal_notice'), findsNothing);
      await tap(key('tavern_fiscal_retry_b1'));
      expect(fiscal.retries.single.billId, 'b1');
      await tap(find.text('Orders'));
      expect(key('tavern_staff_fiscal_notice'), findsNothing);
      await tap(find.text('More'));
      await tap(find.text('Receipts'));
      expect(key('tavern_fiscal_retry_b1'), findsNothing);

      auth.session = auth.session!.copyWith(role: .admin, isElevated: true);
      final context = tester.element(key('tavern_staff_scaffold'));
      await context.read<SessionCubit>().refresh();
      await tester.pumpAndSettle();
      await tap(find.text('More'));
      await tap(find.text('Settings'));
      await tester.scrollUntilVisible(key('tavern_staff_till'), 100);
      await tester.ensureVisible(key('tavern_staff_till'));
      await tester.pumpAndSettle();
      await tap(key('tavern_staff_till'));
      await tester.scrollUntilVisible(key('tavern_fiscal_on'), 100);
      expect(key('tavern_fiscal_on'), findsOneWidget);

      // The server no longer counts the password.
      auth.session = auth.session!.copyWith(isElevated: false);
      await context.read<SessionCubit>().refresh();
      await tester.pumpAndSettle();
      expect(key('auth_password_field'), findsOneWidget);
      await tap(key('tavern_staff_settings_back'));
      await tester.scrollUntilVisible(key('tavern_staff_till'), 100);
      expect(key('tavern_staff_till'), findsOneWidget);
    },
  );

  testWidgets('an own change counts, also after leaving the section', (
    tester,
  ) async {
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin, isElevated: true);
    final staff = FakeStaffRepository(const [_boss], idleMinutes: 60);
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: staff,
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    final sessions = tester
        .element(key('tavern_staff_scaffold'))
        .read<SessionCubit>();
    SignedIn state() => sessions.state as SignedIn;
    await tap(find.text('More'));
    await tap(find.text('Staff'));

    auth.session = auth.session!.copyWith(idleMinutes: 5);
    await tap(key('tavern_staff_admin_idle_menu'));
    await tap(find.text('5 min').last);
    expect(state().session.idleMinutes, 5);

    // The answer comes when the section is gone.
    final late = Completer<void>();
    staff.delay = late.future;
    await tap(key('tavern_staff_admin_menu_a1'));
    await tap(key('tavern_staff_admin_rename'));
    await tester.enterText(key('tavern_staff_admin_name_field'), 'Ana N.');
    auth.name = 'Ana N.';
    await tap(key('tavern_staff_admin_save_button'));
    await tap(find.text('Orders'));
    late.complete();
    await tester.pumpAndSettle();
    expect(state().name, 'Ana N.');
    expect(state().session.idleMinutes, 5);
  });

  OrderDto order(int number) => OrderDto(
    id: 'o$number',
    number: number,
    table: const GuestTableDto(name: '12', zone: null),
    status: .placed,
    placedAt: DateTime.now(),
    lines: [
      OrderLineDto(
        name: LocalizedText(const {'en': 'House lager'}),
        quantity: 1,
        unitPrice: Money(minorUnits: 380, currencyCode: 'EUR'),
      ),
    ],
    note: null,
    total: Money(minorUnits: 380, currencyCode: 'EUR'),
  );

  testWidgets(
    'orders stay in reach on a small phone with everything turned on',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final orders = FakeOrderBoardRepository(
        [order(1)],
        [
          for (final kind in TableCallKind.values)
            TableCallDto(
              id: kind.name,
              kind: kind,
              table: order(1).table,
              calledAt: DateTime.now(),
            ),
        ],
      );
      addTearDown(orders.close);
      await tester.pumpWidget(
        TavernStaffApp(
          bootstrap: _venue.copyWith(
            capabilities: const VenueCapabilities(
              venueCodeEnabled: true,
              takeawayEnabled: true,
            ),
          ),
          authRepository: _signedIn(),
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: orders,
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
        ),
      );
      for (final size in const [Size(360, 560), Size(932, 430)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        final next = find.byKey(const ValueKey('tavern_board_next_1'));
        await tester.scrollUntilVisible(
          next,
          100,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('tavern_board_list')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(next);
        await tester.pumpAndSettle();
        expect(next.hitTestable(), findsOneWidget);
      }
      // On its side, the phone keeps most of its height for the section.
      final list = find.byKey(const ValueKey('tavern_board_list'));
      expect(tester.getSize(list).height, greaterThan(300));
      expect(
        find.byKey(const ValueKey('auth_sign_out_button')).hitTestable(),
        findsOneWidget,
      );
      final last = find.text('Settings');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(list, findsNothing);
      // Turning the phone does not start the section again.
      final section = tester.element(find.byType(SettingsSection));
      tester.view.physicalSize = const Size(430, 932);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tavern_staff_nav_bar')), findsOne);
      expect(tester.element(find.byType(SettingsSection)), same(section));
    },
  );

  testWidgets('a waiter takes an order at a table, or asks where it goes', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final orders = FakeOrderBoardRepository();
    addTearDown(orders.close);
    const table = BillTableDto(
      id: 't12',
      table: GuestTableDto(name: '12', zone: null),
    );
    final entry = FakeOrderEntryRepository(
      await _menu().fetch().then((r) => r.valueOrNull!),
    );
    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: _signedIn(),
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: orders,
        orderEntryRepository: entry,
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(tables: [table]),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> send() async {
      await tap(key('tavern_entry_item_lager'));
      await tap(key('tavern_entry_order_button'));
      await tap(key('tavern_entry_send_button'));
      expect(key('tavern_entry_order'), findsNothing);
    }

    await tap(key('tavern_entry_open_button'));
    await tap(key('tavern_entry_table_field'));
    await tap(find.text('Table 12').last);
    await send();
    expect(find.textContaining('order 1 is in'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // Until that is gone.
    await tap(find.text('Floor'));
    await tap(key('tavern_floor_table_t12'));
    await tap(key('tavern_entry_open_button'));
    await send();
    expect(entry.sent.map((request) => request.tableId), ['t12', 't12']);
  });

  testWidgets('new orders and calls show up in every section, until sign-out', (
    tester,
  ) async {
    final orders = FakeOrderBoardRepository([order(1)]);
    addTearDown(orders.close);
    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: _signedIn(),
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: orders,
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Table 12'), findsOneWidget);
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    orders
      ..orders = [order(1), order(2)]
      ..calls = [
        TableCallDto(
          id: 'c1',
          kind: .waiter,
          table: order(1).table,
          calledAt: DateTime.now(),
        ),
      ]
      ..sayChanged();
    await tester.pumpAndSettle();
    final badge = find.byKey(const ValueKey('tavern_staff_new_orders'));
    expect(
      find.descendant(of: badge, matching: find.text('3')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('auth_sign_out_button')));
    await tester.pumpAndSettle();
    expect(orders.isListening, isFalse);
  });

  testWidgets('a payment without an answer is not forgotten in between', (
    tester,
  ) async {
    const table = BillTableDto(
      id: 't1',
      table: GuestTableDto(name: '12', zone: null),
    );
    final total = order(1).total;
    final bills = FakeBillRepository(
      tables: const [table],
      bills: [
        BillDto(
          id: 'b1',
          table: table,
          openedAt: DateTime.now(),
          orders: [order(1)],
          payments: const [],
          total: total,
          due: total,
        ),
      ],
    );
    addTearDown(bills.close);
    await tester.pumpWidget(
      TavernStaffApp(
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        bootstrap: _venue,
        authRepository: _signedIn(),
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        billRepository: bills,
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String id) async {
      await tester.tap(find.byKey(ValueKey('tavern_bills_$id')));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    await tap('open_12');
    await tap('cash_button');
    bills.errors.add(ApiError(code: .networkError, message: 'Lost.'));
    await tap('confirm_button');
    await tap('close_button');
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    await tap('open_12');
    await tap('pay_again_button');
    expect(bills.sent.map((payment) => payment.key).toSet(), hasLength(1));
    expect(bills.recorded, hasLength(1));
  });

  testWidgets('rings for a new order while the sound is on', (tester) async {
    final orders = FakeOrderBoardRepository();
    addTearDown(orders.close);
    var rings = 0;
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        home: RealmPage(
          child: MultiRepositoryProvider(
            providers: [
              RepositoryProvider<OrderBoardRepository>.value(value: orders),
              RepositoryProvider<BillRepository>(
                create: (_) => FakeBillRepository(),
              ),
              RepositoryProvider<OrderEntryRepository>(
                create: (_) =>
                    FakeOrderEntryRepository(MenuDto(categories: const [])),
              ),
            ],
            child: MultiBlocProvider(
              providers: [
                BlocProvider(create: (_) => SessionCubit(_signedIn())),
                BlocProvider(create: (_) => MutedSounds()),
              ],
              child: OrderListener(
                onRing: () => rings++,
                child: const BillKeeper(
                  child: OrderEntryKeeper(child: OrderBoardSection()),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> arrive(int number) async {
      orders
        ..orders = [...orders.orders, order(number)]
        ..sayChanged();
      await tester.pumpAndSettle();
    }

    final sound = find.byKey(const ValueKey('tavern_board_sound_button'));
    await arrive(1);
    expect(rings, 1);
    await tester.tap(sound);
    await tester.pumpAndSettle();
    await arrive(2);
    expect(rings, 1);
    await tester.tap(sound); // It rings once to show how it sounds.
    await tester.pumpAndSettle();
    await arrive(3);
    expect(rings, 3);
  });

  TicketDto ticket(int number, PrepStation station, {bool hasRecipe = false}) =>
      TicketDto(
        orderId: 'o$number',
        number: number,
        station: station,
        table: const GuestTableDto(name: '12', zone: null),
        placedAt: DateTime.now(),
        lines: [
          TicketLineDto(
            itemId: 'soup',
            name: LocalizedText(const {'en': 'Soup'}),
            quantity: 1,
            hasRecipe: hasRecipe,
          ),
        ],
        note: null,
      );

  testWidgets('the orders lead to the display of the kitchen, and back', (
    tester,
  ) async {
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(String name) async {
      await tester.tap(key(name));
      await tester.pumpAndSettle();
    }

    final auth = _signedIn();
    final tickets = FakeTicketRepository([
      ticket(1, .bar),
      ticket(2, .kitchen),
    ]);
    addTearDown(tickets.close);
    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: tickets,
        billRepository: FakeBillRepository(),
        cashReportRepository: FakeCashReportRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
      ),
    );
    await tester.pumpAndSettle();
    await tap('tavern_staff_open_kitchen');
    expect(find.text('Kitchen (1)'), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    await tap('tavern_tickets_done_2');
    expect(tickets.tickets.single.number, 1);
    await tap('tavern_staff_back_button');
    expect(key('tavern_staff_scaffold'), findsOneWidget);
    expect(tickets.isListening, isFalse);

    // A sound that is off stays off, each on its own.
    final isOff = find.byIcon(RealmIcons.bellSlash);
    await tap('tavern_board_sound_button');
    await tap('tavern_staff_open_kitchen');
    expect(isOff, findsNothing);
    await tap('tavern_tickets_sound_button');
    await tap('tavern_staff_back_button');
    expect(isOff, findsOneWidget);
    await tap('tavern_board_sound_button');
    await tap('tavern_staff_open_kitchen');
    expect(isOff, findsOneWidget);
    await tap('tavern_staff_back_button');
    expect(isOff, findsNothing);

    // The session ends while the display is open.
    await tap('tavern_staff_open_bar');
    auth.session = null;
    tickets.errors.add(ApiError(code: .unauthorized, message: 'Who?'));
    await tap('tavern_tickets_done_1');
    expect(key('auth_email_field'), findsOneWidget);
    expect(tickets.isListening, isFalse);
  });

  testWidgets('the kitchen reads a recipe from an order', (tester) async {
    final auth = _signedIn();
    final tickets = FakeTicketRepository([
      ticket(2, .kitchen, hasRecipe: true),
    ]);
    addTearDown(tickets.close);
    final recipes = FakeRecipeRepository(
      recipes: [
        RecipeDto(
          id: 'r1',
          name: 'Tomato soup',
          itemId: 'soup',
          makes: null,
          ingredients: const ['1 onion'],
          steps: const [],
        ),
      ],
    );
    final sessions = SessionCubit(auth);
    await sessions.load();
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        home: MultiRepositoryProvider(
          providers: [
            RepositoryProvider<TicketRepository>.value(value: tickets),
            RepositoryProvider<RecipeRepository>.value(value: recipes),
          ],
          child: MultiBlocProvider(
            providers: [
              BlocProvider(create: (_) => sessions),
              BlocProvider(create: (_) => MutedSounds()),
            ],
            child: const StationDisplay(
              venueName: 'Example Venue',
              station: .kitchen,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final line = find.byKey(const ValueKey('tavern_tickets_recipe_2_0'));
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.text('Tomato soup'), findsOneWidget);
    expect(find.text('1 onion'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tavern_recipes_close_button')));
    await tester.pumpAndSettle();

    // The session ends while the display is open.
    auth.session = null;
    recipes.errors.add(ApiError(code: .unauthorized, message: 'Who?'));
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(sessions.state, isA<SignedOut>());
  });

  testWidgets('a display has an address, but only for staff', (tester) async {
    await openAt(tester, '/bar', FakeAuthRepository());
    expect(find.byKey(const ValueKey('auth_email_field')), findsOneWidget);
  });

  testWidgets('a display rings for its own orders while the sound is on', (
    tester,
  ) async {
    final tickets = FakeTicketRepository();
    addTearDown(tickets.close);
    var rings = 0;
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        home: RepositoryProvider<TicketRepository>.value(
          value: tickets,
          child: MultiBlocProvider(
            providers: [
              BlocProvider(create: (_) => SessionCubit(_signedIn())),
              BlocProvider(create: (_) => MutedSounds()),
            ],
            child: StationDisplay(
              venueName: 'Example Venue',
              station: .bar,
              onRing: () => rings++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> arrive(int number, PrepStation station) async {
      tickets
        ..tickets = [...tickets.tickets, ticket(number, station)]
        ..sayChanged();
      await tester.pumpAndSettle();
    }

    final sound = find.byKey(const ValueKey('tavern_tickets_sound_button'));
    await arrive(1, .bar);
    await arrive(2, .kitchen);
    expect(rings, 1);
    await tester.tap(sound);
    await tester.pumpAndSettle();
    await arrive(3, .bar);
    expect(rings, 1);
    await tester.tap(sound); // It rings once to show how it sounds.
    await tester.pumpAndSettle();
    await arrive(4, .bar);
    expect(rings, 3);
  });

  testWidgets('a second link in the same tab starts anew', (tester) async {
    final staff = FakeAuthRepository();
    staff.errors['acceptInvite'] = [
      ApiError(code: .notFound, message: 'This link has ended.'),
    ];
    await openAt(tester, '/invite/old', staff);
    final password = find.byKey(const ValueKey('auth_newPassword_field'));
    await tester.enterText(password, 'kava ob petih');
    await tester.tap(find.byKey(const ValueKey('auth_submit_button')));
    await tester.pumpAndSettle();
    final error = find.byKey(const ValueKey('auth_error'));
    expect(error, findsOneWidget);
    await tester.binding.handlePushRoute('/invite/new');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(password, findsOneWidget);
    expect(find.text('kava ob petih'), findsNothing);
  });

  for (final address in ['/nope', '/invite', '/invite/a/b']) {
    testWidgets('$address opens the app', (tester) async {
      await openAt(tester, address, _signedIn());
      expect(find.text('Example Venue — Staff'), findsOneWidget);
    });
  }

  testWidgets('renders light and dark themes with two VenueBranding seeds', (
    tester,
  ) async {
    final first = VenueBootstrap(
      branding: VenueBranding(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
      ),
      capabilities: const VenueCapabilities(aiAssistantEnabled: true),
    );
    final second = VenueBootstrap(
      branding: VenueBranding(
        name: 'Second Venue',
        primaryColorArgb: 0xFF1B5E20,
      ),
    );

    await tester.pumpWidget(
      TavernStaffApp(
        key: const ValueKey(1),
        bootstrap: first,
        authRepository: _signedIn(),
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        brightness: .light,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tavern_staff_scaffold')), findsOneWidget);
    expect(find.text('Example Venue — Staff'), findsOneWidget);
    final lightStyle = RealmStyle.of(
      tester.element(find.byKey(const ValueKey('tavern_staff_scaffold'))),
    );
    expect(lightStyle.brightness, Brightness.light);

    await tester.pumpWidget(
      TavernStaffApp(
        key: const ValueKey(2),
        bootstrap: second,
        authRepository: _signedIn(),
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        brightness: .dark,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Venue — Staff'), findsOneWidget);
    final darkStyle = RealmStyle.of(
      tester.element(find.byKey(const ValueKey('tavern_staff_scaffold'))),
    );
    expect(darkStyle.brightness, Brightness.dark);
    expect(darkStyle.colors.brand, isNot(equals(lightStyle.colors.brand)));
  });

  testWidgets('everyone sees the stock, and only admins add to it', (
    tester,
  ) async {
    Finder key(String name) => find.byKey(ValueKey(name));
    for (final isAdmin in [false, true]) {
      final auth = _signedIn();
      if (isAdmin) {
        auth.session = auth.session!.copyWith(role: .admin);
      }
      final stock = FakeStockRepository();
      addTearDown(() => unawaited(stock.close()));
      await tester.pumpWidget(
        TavernStaffApp(
          key: ValueKey(isAdmin),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          cashReportRepository: FakeCashReportRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          bootstrap: _venue,
          authRepository: auth,
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          stockRepository: stock,
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(RealmIcons.more));
      await tester.pumpAndSettle();
      await tester.tap(key('tavern_staff_more_stock'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing is counted yet'), findsOneWidget);
      expect(
        key('tavern_stock_add_button'),
        isAdmin ? findsOneWidget : findsNothing,
      );
      expect(stock.isListening, isTrue);
    }
  });

  testWidgets('admins see the statistics until the role is gone', (
    tester,
  ) async {
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin);
    final statistics = FakeStatisticsRepository();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        fiscalRepository: FakeFiscalRepository(isOn: false),
        cashReportRepository: FakeCashReportRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        statisticsRepository: statistics,
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Statistics'));
    expect(find.text('Nothing was sold in this time.'), findsOneWidget);

    auth.session = auth.session!.copyWith(role: .member);
    statistics.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tap(key('tavern_statistics_refresh_button'));
    expect(key('tavern_statistics_period'), findsNothing);
    // They start again with the orders.
    final bar = tester.widget<RealmNavBar>(find.byType(RealmNavBar));
    expect(bar.selected, 0);
  });

  testWidgets('admins see the activity until the role is gone', (tester) async {
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin);
    final activity = FakeActivityRepository();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        fiscalRepository: FakeFiscalRepository(isOn: false),
        cashReportRepository: FakeCashReportRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: activity,
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Activity'));
    expect(key('tavern_activity_empty'), findsOneWidget);

    auth.session = auth.session!.copyWith(role: .member);
    activity.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tap(key('tavern_activity_refresh_button'));
    expect(key('tavern_activity_person_field'), findsNothing);
    // They start again with the orders.
    final bar = tester.widget<RealmNavBar>(find.byType(RealmNavBar));
    expect(bar.selected, 0);
  });

  testWidgets('everyone can host a quiz, and admins write questions', (
    tester,
  ) async {
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin);
    final questions = FakeTriviaQuestionRepository();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        fiscalRepository: FakeFiscalRepository(isOn: false),
        cashReportRepository: FakeCashReportRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        bootstrap: VenueBootstrap(
          branding: _venue.branding,
          capabilities: const VenueCapabilities(triviaEnabled: true),
        ),
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        assistantRepository: FakeAssistantRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: questions,
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Quiz'));
    await tap(key('tavern_trivia_host_questions_button'));
    expect(key('tavern_trivia_host_add_button'), findsOneWidget);

    // Someone who is no longer an admin can still host.
    auth.session = auth.session!.copyWith(role: .member);
    questions.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tap(key('tavern_trivia_host_back_button'));
    expect(key('tavern_trivia_host_questions_button'), findsNothing);
    expect(find.text('Pub quiz'), findsOneWidget);
  });

  testWidgets('admins publish events until the role is gone', (tester) async {
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin);
    final events = FakeEventAdminRepository();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        fiscalRepository: FakeFiscalRepository(isOn: false),
        cashReportRepository: FakeCashReportRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        bootstrap: VenueBootstrap(
          branding: _venue.branding,
          capabilities: const VenueCapabilities(eventsEnabled: true),
        ),
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        assistantRepository: FakeAssistantRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: events,
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('More'));
    await tap(find.text('Events'));
    expect(key('tavern_events_admin_add_button'), findsOneWidget);

    auth.session = auth.session!.copyWith(role: .member);
    events.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tap(key('tavern_events_admin_refresh_button'));
    expect(key('tavern_events_admin_add_button'), findsNothing);
    // They start again with the orders.
    final bar = tester.widget<RealmNavBar>(find.byType(RealmNavBar));
    expect(bar.selected, 0);
  });

  testWidgets('no events and no quiz if the venue has none', (tester) async {
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin);
    await tester.pumpWidget(
      TavernStaffApp(
        fiscalRepository: FakeFiscalRepository(isOn: false),
        cashReportRepository: FakeCashReportRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        assistantRepository: FakeAssistantRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Statistics'), findsOneWidget);
    expect(find.text('Events'), findsNothing);
    expect(find.text('Quiz'), findsNothing);
  });

  testWidgets('every waiter sees on the floor who calls and who has a bill', (
    tester,
  ) async {
    const table = BillTableDto(
      id: 't1',
      table: GuestTableDto(name: '12', zone: null),
      spot: TableSpot(x: 1, y: 1),
    );
    final due = Money(minorUnits: 760, currencyCode: 'EUR');
    final orders = FakeOrderBoardRepository(const [], [
      TableCallDto(
        id: 'c1',
        kind: .waiter,
        table: table.table,
        calledAt: DateTime(2030),
      ),
    ]);
    final bills = FakeBillRepository(
      tables: const [table],
      bills: [
        BillDto(
          id: 'b1',
          table: table,
          openedAt: DateTime(2030),
          orders: const [],
          payments: const [],
          total: due,
          due: due,
        ),
      ],
    );
    Future<void> tap(String name) async {
      await tester.tap(find.byKey(ValueKey('tavern_floor_$name')));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: _signedIn(),
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: orders,
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: bills,
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Floor'));
    await tester.pumpAndSettle();
    await tap('table_t1');
    await tap('done_waiter');
    expect(orders.calls, isEmpty);
    expect(find.byKey(const ValueKey('tavern_floor_calling')), findsNothing);
    await tap('open_bill_button');
    expect(
      find.byKey(const ValueKey('tavern_bills_move_button')),
      findsOneWidget,
    );
  });

  testWidgets('phones keep what does not fit behind a button', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final auth = _signedIn();
    auth.session = auth.session!.copyWith(role: .admin);
    Finder key(String name) => find.byKey(ValueKey(name));
    int shown() =>
        tester.widget<RealmNavBar>(key('tavern_staff_nav_bar')).selected;
    await tester.pumpWidget(
      TavernStaffApp(
        bootstrap: _venue,
        authRepository: auth,
        staffRepository: FakeStaffRepository(const []),
        menuRepository: _menu(),
        tableRepository: FakeTableRepository(const []),
        orderRepository: FakeOrderBoardRepository(),
        orderEntryRepository: FakeOrderEntryRepository(
          MenuDto(categories: const []),
        ),
        ticketRepository: FakeTicketRepository(),
        cashReportRepository: FakeCashReportRepository(),
        shiftRepository: FakeShiftRepository(),
        weatherRepository: FakeWeatherRepository(),
        recipeRepository: FakeRecipeRepository(),
        checklistRepository: FakeChecklistRepository(),
        assistantRepository: FakeAssistantRepository(),
        integrationRepository: FakeIntegrationRepository(),
        healthRepository: _health(),
        brandingRepository: FakeBrandingRepository(_venue.branding),
        featureRepository: FakeFeatureRepository(),
        hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
        logoPicker: FakeLogoPicker(),
        onBrandingChanged: () {},
        billRepository: FakeBillRepository(),
        notificationRepository: FakeNotificationRepository(),
        pushDevice: FakePushDevice(),
        statisticsRepository: FakeStatisticsRepository(),
        activityRepository: FakeActivityRepository(),
        eventRepository: FakeEventAdminRepository(),
        photoPicker: FakePhotoPicker(),
        triviaHostRepository: FakeTriviaHostRepository(),
        triviaQuestionRepository: FakeTriviaQuestionRepository(),
        fiscalRepository: FakeFiscalRepository(isOn: false),
        stockRepository: FakeStockRepository(),
        venueCodeRepository: FakeVenueCodeRepository(),
        songRequestRepository: FakeSongRequestRepository(),
        reservationRepository: _reservations(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tables'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(shown(), 0); // Only a choice in the menu changes the section.
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(key('tavern_staff_more_tables'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(key('tavern_staff_more_tables'));
    await tester.pumpAndSettle();
    expect(shown(), 4);
    expect(key('tavern_staff_more_tables'), findsNothing);
    expect(key('tavern_tables_add_button'), findsOneWidget);
    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    expect(shown(), 2);

    // Another section closes the menu, and so does the end of the session.
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(key('tavern_staff_more_tables'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    auth.session = null;
    await tester
        .element(key('tavern_staff_scaffold'))
        .read<SessionCubit>()
        .refresh();
    await tester.pumpAndSettle();
    expect(key('tavern_staff_more_tables'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the shifts show the weather, if the venue wants it', (
    tester,
  ) async {
    final now = DateTime.now();
    Future<void> openShifts({required bool hasWeather}) async {
      await tester.pumpWidget(
        TavernStaffApp(
          key: UniqueKey(),
          bootstrap: _venue.copyWith(
            capabilities: VenueCapabilities(weatherEnabled: hasWeather),
          ),
          authRepository: _signedIn(),
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository([
            WeatherPeriodDto(
              startsAt: DateTime(now.year, now.month, now.day, 18),
              hours: 6,
              kind: .snow,
              temperature: -3,
              precipitation: 0,
              windSpeed: 2,
            ),
          ]),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shifts'));
      await tester.pumpAndSettle();
    }

    await openShifts(hasWeather: true);
    expect(
      find.byKey(
        ValueKey('tavern_weather_day_${now.weekday}'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    await openShifts(hasWeather: false);
    expect(find.textContaining('Weather', skipOffstage: false), findsNothing);
    expect(find.byType(ShiftsScreen), findsOneWidget);
  });

  testWidgets('speaks one language, and tells screen readers which', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1280, 1600));
    for (final (browser, app, labels) in const [
      (Locale('sl', 'SI'), Locale('sl'), ['Naročila', 'Zaslon za šank']),
      (Locale('de', 'AT'), Locale('en'), ['Orders', 'Bar display']),
    ]) {
      tester.platformDispatcher
        ..localesTestValue = [browser, const Locale('sl')]
        ..localeTestValue = browser;
      await tester.pumpWidget(
        TavernStaffApp(
          key: UniqueKey(),
          bootstrap: _venue,
          authRepository: _signedIn(isAdmin: true),
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          reservationRepository: _reservations(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          featureRepository: FakeFeatureRepository(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          brightness: .light,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.platformDispatcher.applicationLocale, app);
      expect(
        tester.widget<Title>(find.byType(Title)).title,
        endsWith(app.languageCode == 'sl' ? ' — Osebje' : ' — Staff'),
      );
      for (final label in labels) {
        expect(find.text(label), findsWidgets);
      }
      if (app.languageCode == 'sl') {
        final rail = tester.widget<RealmNavRail>(
          find.byKey(const ValueKey('tavern_staff_rail')),
        );
        for (final destination in rail.destinations) {
          expect(slovenianTexts.values, contains(destination.label));
        }
        await tester.tap(find.text('Nastavitve'));
        await tester.pumpAndSettle();
        expect(find.text('Nastavitve'), findsNWidgets(2));
        expect(find.text('Funkcije'), findsOneWidget);
        expect(find.textContaining(' — Osebje'), findsOneWidget);
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpAndSettle();
        expect(find.text('Naročila'), findsOneWidget);
        await tester.tap(find.text('Več'));
        await tester.pumpAndSettle();
        expect(find.text('Zaloga'), findsOneWidget);
        await tester.binding.setSurfaceSize(const Size(1280, 1600));
      }
    }

    // The browser gets another language while the app is open.
    tester.platformDispatcher
      ..localeTestValue = const Locale('sl')
      ..localesTestValue = const [Locale('sl')];
    await tester.pumpAndSettle();
    expect(find.text('Naročila'), findsWidgets);
  });

  testWidgets('adapts between compact and expanded viewports and meets a11y', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        TavernStaffApp(
          bootstrap: _venue,
          authRepository: _signedIn(),
          staffRepository: FakeStaffRepository(const []),
          menuRepository: _menu(),
          tableRepository: FakeTableRepository(const []),
          orderRepository: FakeOrderBoardRepository(),
          orderEntryRepository: FakeOrderEntryRepository(
            MenuDto(categories: const []),
          ),
          ticketRepository: FakeTicketRepository(),
          cashReportRepository: FakeCashReportRepository(),
          shiftRepository: FakeShiftRepository(),
          weatherRepository: FakeWeatherRepository(),
          recipeRepository: FakeRecipeRepository(),
          checklistRepository: FakeChecklistRepository(),
          assistantRepository: FakeAssistantRepository(),
          integrationRepository: FakeIntegrationRepository(),
          healthRepository: _health(),
          brandingRepository: FakeBrandingRepository(_venue.branding),
          featureRepository: FakeFeatureRepository(),
          hoursRepository: FakeHoursAdminRepository(OpeningHoursDto()),
          logoPicker: FakeLogoPicker(),
          onBrandingChanged: () {},
          billRepository: FakeBillRepository(),
          notificationRepository: FakeNotificationRepository(),
          pushDevice: FakePushDevice(),
          statisticsRepository: FakeStatisticsRepository(),
          activityRepository: FakeActivityRepository(),
          eventRepository: FakeEventAdminRepository(),
          photoPicker: FakePhotoPicker(),
          triviaHostRepository: FakeTriviaHostRepository(),
          triviaQuestionRepository: FakeTriviaQuestionRepository(),
          fiscalRepository: FakeFiscalRepository(isOn: false),
          stockRepository: FakeStockRepository(),
          venueCodeRepository: FakeVenueCodeRepository(),
          songRequestRepository: FakeSongRequestRepository(),
          reservationRepository: _reservations(),
          brightness: .light,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('tavern_staff_nav_bar')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('tavern_staff_rail')), findsNothing);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tavern_staff_rail')), findsOneWidget);
      expect(find.byKey(const ValueKey('tavern_staff_nav_bar')), findsNothing);

      await tester.tap(find.text('Bills'));
      await tester.pumpAndSettle();
      expect(find.text('Bills'), findsAtLeastNWidgets(2));
    } finally {
      await tester.binding.setSurfaceSize(null);
      semantics.dispose();
    }
  });
}
