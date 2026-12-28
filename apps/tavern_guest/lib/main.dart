import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:tavern_events/tavern_events.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_menu/tavern_menu.dart';
import 'package:tavern_push_device/tavern_push_device.dart';
import 'package:tavern_reservations/tavern_reservations.dart';
import 'package:tavern_songs/tavern_songs.dart';
import 'package:tavern_trivia/tavern_trivia.dart';
import 'package:tavern_venue/tavern_venue.dart';

import 'src/app.dart';

void main() {
  // The reverse proxy serves this app and the API from one origin.
  final api = ApiClient(
    config: ClientEndpointConfig.resolve(webOrigin: Uri.parse(Uri.base.origin)),
  );
  final venue = ApiVenueRepository(api);
  final reservations = openKeptText('reservations');
  // One for as long as the app is open, because it knows more than it keeps.
  final reservationTokens = ReservationTokenStore(
    read: reservations.read,
    write: reservations.write,
  );
  runApp(
    VenueGate(
      repository: venue,
      builder: (_, bootstrap) => TavernGuestApp(
        bootstrap: bootstrap,
        venueRepository: venue,
        menuRepository: ApiMenuRepository(api),
        eventRepository: ApiEventRepository(api),
        triviaRepository: ApiTriviaRepository(api),
        orderRepository: ApiGuestOrderRepository(api),
        songRepository: ApiSongRepository(api),
        reservationRepository: ApiReservationRepository(api),
        reservationTokens: reservationTokens,
        orderTokens: openOrderTokenStore(),
        savedCart: openSavedText('cart'),
        savedLanguage: openSavedText('language'),
        pushDevice: const BrowserPushDevice(worker: 'push_worker.js'),
        openPaymentPage: openPaymentPage,
        tableCode: tableCodeIn(Uri.base),
        showsQuizBoard: isQuizBoard(Uri.base),
        languageCode: languageIn(Uri.base),
      ),
    ),
  );
}
