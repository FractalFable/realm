import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:tavern_activity/tavern_activity.dart';
import 'package:tavern_assistant/tavern_assistant.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_branding/tavern_branding.dart';
import 'package:tavern_cash_reports/tavern_cash_reports.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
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
import 'package:tavern_push_device/tavern_push_device.dart';
import 'package:tavern_recipes/tavern_recipes.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';
import 'package:tavern_shifts/tavern_shifts.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';
import 'package:tavern_staff_admin/tavern_staff_admin.dart';
import 'package:tavern_statistics/tavern_statistics.dart';
import 'package:tavern_stock/tavern_stock.dart';
import 'package:tavern_tables/tavern_tables.dart';
import 'package:tavern_tickets/tavern_tickets.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';
import 'package:tavern_venue/tavern_venue.dart';
import 'package:tavern_venue_code/tavern_venue_code.dart';
import 'package:tavern_weather/tavern_weather.dart';

import 'src/app.dart';

void main() {
  // The reverse proxy serves this app and the API from one origin.
  final api = ApiClient(
    config: ClientEndpointConfig.resolve(webOrigin: Uri.parse(Uri.base.origin)),
  );
  runApp(
    VenueGate(
      repository: ApiVenueRepository(api),
      builder: (context, bootstrap) => TavernStaffApp(
        bootstrap: bootstrap,
        authRepository: tavernAuthRepository(api),
        staffRepository: ApiStaffRepository(api),
        menuRepository: ApiMenuAdminRepository(api),
        tableRepository: ApiTableRepository(api),
        orderRepository: ApiOrderBoardRepository(api),
        orderEntryRepository: ApiOrderEntryRepository(api),
        ticketRepository: ApiTicketRepository(api),
        shiftRepository: ApiShiftRepository(api),
        weatherRepository: ApiWeatherRepository(api),
        recipeRepository: ApiRecipeRepository(api),
        checklistRepository: ApiChecklistRepository(api),
        statisticsRepository: ApiStatisticsRepository(api),
        activityRepository: ApiActivityRepository(api),
        stockRepository: ApiStockRepository(api),
        songRequestRepository: ApiSongRequestRepository(api),
        reservationRepository: ApiStaffReservationRepository(api),
        venueCodeRepository: ApiVenueCodeRepository(api),
        assistantRepository: ApiAssistantRepository(api),
        integrationRepository: ApiIntegrationRepository(api),
        healthRepository: ApiHealthRepository(api),
        brandingRepository: ApiBrandingRepository(api),
        featureRepository: ApiFeatureRepository(api),
        hoursRepository: ApiHoursAdminRepository(api),
        logoPicker: const BrowserLogoPicker(),
        onBrandingChanged: () =>
            unawaited(context.read<VenueCubit>().refresh()),
        billRepository: ApiBillRepository(api),
        cashReportRepository: ApiCashReportRepository(api),
        notificationRepository: ApiNotificationRepository(api),
        pushDevice: const BrowserPushDevice(worker: 'push_worker.js'),
        fiscalRepository: ApiFiscalRepository(api),
        eventRepository: ApiEventAdminRepository(api),
        photoPicker: const BrowserPhotoPicker(),
        triviaHostRepository: ApiTriviaHostRepository(api),
        triviaQuestionRepository: ApiTriviaQuestionRepository(api),
      ),
    ),
  );
}
