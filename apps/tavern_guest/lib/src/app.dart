import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_events/tavern_events.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_menu/tavern_menu.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_push_device/tavern_push_device.dart';
import 'package:tavern_reservations/tavern_reservations.dart';
import 'package:tavern_songs/tavern_songs.dart';
import 'package:tavern_trivia/tavern_trivia.dart';
import 'package:tavern_venue/tavern_venue.dart';

/// The code of the table in [address], such as `/t/<code>` from a QR card, or
/// `null` for a guest who did not scan one.
String? tableCodeIn(Uri address) => switch (address.pathSegments) {
  ['t', final code, ...] => code,
  _ => null,
};

/// Whether [address] is the big screen for a quiz, `/quiz`.
bool isQuizBoard(Uri address) => switch (address.pathSegments) {
  ['quiz', ...] => true,
  _ => false,
};

/// The language in [address], such as `/quiz?lang=sl` for a television whose
/// own language is another one, or `null`.
String? languageIn(Uri address) => address.queryParameters['lang'];

/// Root Flutter web shell for Tavern guests, who order from a table QR link or
/// to take away.
class TavernGuestApp extends StatefulWidget {
  /// Creates a [TavernGuestApp] configured from runtime [bootstrap].
  const TavernGuestApp({
    required this.bootstrap,
    required this.venueRepository,
    required this.menuRepository,
    required this.eventRepository,
    required this.triviaRepository,
    required this.orderRepository,
    required this.songRepository,
    required this.reservationRepository,
    required this.reservationTokens,
    required this.orderTokens,
    required this.savedCart,
    required this.savedLanguage,
    required this.pushDevice,
    required this.openPaymentPage,
    required this.tableCode,
    super.key,
    this.showsQuizBoard = false,
    this.languageCode,
    this.brightness,
  });

  /// Runtime venue branding and capability flags.
  final VenueBootstrap bootstrap;

  /// Where the opening hours come from.
  final VenueRepository venueRepository;

  /// Where the menu comes from.
  final MenuRepository menuRepository;

  /// Where events and photos come from, if the venue has any.
  final EventRepository eventRepository;

  /// Where the quiz comes from, if the venue has one now and then.
  final TriviaRepository triviaRepository;

  /// Where orders go, if the venue takes them.
  final GuestOrderRepository orderRepository;

  /// Where song requests go, if the venue takes them.
  final SongRepository songRepository;

  /// Where guests ask for a table, if the venue takes reservations.
  final ReservationRepository reservationRepository;

  /// Remembers the guest's reservations.
  final ReservationTokenStore reservationTokens;

  /// Remembers the guest's orders.
  final OrderTokenStore orderTokens;

  /// Remembers the cart while the guest is away to pay.
  final SavedText savedCart;

  /// Remembers the language that the guest chose.
  final SavedText savedLanguage;

  /// Shows that a takeaway order is ready, also while the app is closed.
  final PushDevice pushDevice;

  /// Leaves the app, so that the guest can pay.
  final void Function(Uri page) openPaymentPage;

  /// The scanned code. Without one, guests can order to take away if the venue
  /// offers that, and else only look at the menu.
  final String? tableCode;

  /// Whether this is a big screen that shows only the quiz.
  final bool showsQuizBoard;

  /// The language to start with, or `null` for the one of the browser.
  final String? languageCode;

  /// Light or dark, or `null` to follow the device.
  final Brightness? brightness;

  @override
  State<TavernGuestApp> createState() => _TavernGuestAppState();
}

class _TavernGuestAppState extends State<TavernGuestApp> {
  late MenuLanguage _language = MenuLanguage.fromCode(
    widget.languageCode ??
        widget.savedLanguage.read() ??
        WidgetsBinding.instance.platformDispatcher.locale.languageCode,
  );

  /// What the app shows. It follows the venue, but not while an order is on its
  /// way, or while the guest asks for a table: a new start would forget what was
  /// typed or sent, and whether it arrived.
  late VenueBootstrap _venue = widget.bootstrap;
  bool _isOrdering = false;
  bool _isReserving = false;

  @override
  void didUpdateWidget(TavernGuestApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    if (!_isOrdering && !_isReserving) {
      _venue = widget.bootstrap;
    }
  }

  /// Tables play, so a guest needs the code of one.
  bool get _canPlay =>
      widget.tableCode != null && _venue.capabilities.triviaEnabled;

  @override
  Widget build(BuildContext context) {
    final VenueBootstrap(:branding, :capabilities) = _venue;
    if (widget.showsQuizBoard && capabilities.triviaEnabled) {
      return BlocProvider(
        create: (_) => TriviaCubit(widget.triviaRepository, code: null),
        child: _frame(
          branding,
          TriviaBoard(venueName: branding.name, languageCode: _language.name),
        ),
      );
    }
    final canOrder =
        capabilities.onlineOrderingEnabled &&
        (widget.tableCode != null || capabilities.takeawayEnabled);
    // Above the navigator, so that every page of an order finds them.
    return MultiBlocProvider(
      // Starts again when an admin turns on or off what these are for. The cart is
      // saved.
      key: ValueKey((
        canOrder,
        _canPlay,
        _canAskForSongs,
        capabilities.eventsEnabled,
        capabilities.paymentsEnabled,
        capabilities.venueCodeEnabled,
      )),
      providers: [
        BlocProvider(
          create: (_) {
            final cubit = OpeningHoursCubit(widget.venueRepository);
            unawaited(cubit.load());
            return cubit;
          },
        ),
        BlocProvider(
          create: (_) {
            final cubit = MenuCubit(widget.menuRepository);
            unawaited(cubit.load());
            return cubit;
          },
        ),
        if (capabilities.eventsEnabled)
          BlocProvider(
            create: (_) {
              final cubit = EventsCubit(widget.eventRepository);
              unawaited(cubit.load());
              return cubit;
            },
          ),
        // Always, because a guest can still have one after the venue has turned
        // them off.
        BlocProvider(
          create: (_) {
            final cubit = MyReservationsCubit(
              widget.reservationRepository,
              widget.reservationTokens,
            );
            unawaited(cubit.refresh());
            return cubit;
          },
        ),
        if (_canPlay)
          BlocProvider(
            create: (_) =>
                TriviaCubit(widget.triviaRepository, code: widget.tableCode)
                  ..start(),
          ),
        if (widget.tableCode case final code? when _canAskForSongs)
          BlocProvider(
            create: (_) {
              final cubit = SongsCubit(
                widget.songRepository,
                tableCode: code,
                needsVenueCode: capabilities.venueCodeEnabled,
              );
              unawaited(cubit.refresh());
              return cubit;
            },
          ),
      ],
      child: canOrder
          ? _Ordering(
              repository: widget.orderRepository,
              tokens: widget.orderTokens,
              savedCart: widget.savedCart,
              pushDevice: widget.pushDevice,
              language: () => GuestLanguage.values.byName(_language.name),
              openPaymentPage: capabilities.paymentsEnabled
                  ? widget.openPaymentPage
                  : null,
              tableCode: widget.tableCode,
              needsVenueCode: capabilities.venueCodeEnabled,
              onBusy: ({required isBusy}) => setState(() {
                _isOrdering = isBusy;
                _follow();
              }),
              child: _app(branding, canOrder: true),
            )
          : _app(branding, canOrder: false),
    );
  }

  bool get _canAskForSongs =>
      _venue.capabilities.songRequestsEnabled && widget.tableCode != null;

  Widget _frame(VenueBranding branding, Widget home) => RealmApp(
    title: branding.name,
    branding: branding,
    brightness: widget.brightness,
    // Screen readers pick the voice by it.
    locale: Locale(_language.name),
    supportedLocales: [
      for (final language in MenuLanguage.values) Locale(language.name),
    ],
    home: home,
  );

  Widget _app(VenueBranding branding, {required bool canOrder}) {
    final languageCode = _language.name;
    return _frame(
      branding,
      RealmPage(
        key: const ValueKey('tavern_guest_scaffold'),
        topBar: RealmTopBar(
          title: VenueTitle(branding: branding),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _LanguageButton(
                language: _language,
                onChanged: (language) {
                  widget.savedLanguage.write(language.name);
                  setState(() => _language = language);
                },
              ),
            ),
          ],
        ),
        child: Column(
          children: [
            Expanded(
              // On a small phone, or one on its side, the menu needs the room of
              // what is above it.
              child: NestedScrollView(
                key: const ValueKey('tavern_guest_scroll'),
                headerSliverBuilder: (_, _) => [
                  SliverToBoxAdapter(
                    child: Column(
                      children: [
                        Builder(
                          builder: (context) {
                            // From before the venue turned them off, also if staff
                            // have declined it: the guest has to see that.
                            final hasReservation = context
                                .select<MyReservationsCubit, bool>(
                                  (cubit) =>
                                      cubit.state.reservations.isNotEmpty,
                                );
                            return Wrap(
                              alignment: .center,
                              children: [
                                OpeningHoursButton(languageCode: languageCode),
                                if (_venue.capabilities.eventsEnabled)
                                  EventsButton(languageCode: languageCode),
                                if (_venue.capabilities.reservationsEnabled ||
                                    hasReservation)
                                  ReservationButton(
                                    takesNew:
                                        _venue.capabilities.reservationsEnabled,
                                    repository: widget.reservationRepository,
                                    tokens: widget.reservationTokens,
                                    languageCode: languageCode,
                                    onOpen: ({required isOpen}) => setState(() {
                                      _isReserving = isOpen;
                                      _follow();
                                    }),
                                  ),
                                if (_canAskForSongs)
                                  SongsButton(languageCode: languageCode),
                              ],
                            );
                          },
                        ),
                        if (_canPlay) TriviaButton(languageCode: languageCode),
                        if (canOrder) ...[
                          TableNotice(languageCode: languageCode),
                          TableCallButtons(languageCode: languageCode),
                          MyOrdersBar(languageCode: languageCode),
                          if (_venue.capabilities.paymentsEnabled)
                            BillBar(languageCode: languageCode),
                        ],
                      ],
                    ),
                  ),
                ],
                body: MenuScreen(
                  language: _language,
                  // Nothing goes from a cart without a word. Whoever orders it
                  // hears why it is gone.
                  canTake: canOrder
                      ? (context, menu) =>
                            context.read<CartCubit>().isSameWith(menu)
                      : null,
                  itemAction: canOrder
                      ? (menu, item) => switch (menu.groupsOf(item)) {
                          [] => QuantityButtons(
                            item: CartItem(item),
                            languageCode: languageCode,
                          ),
                          final groups => OptionsButton(
                            item: item,
                            groups: groups,
                            languageCode: languageCode,
                          ),
                        }
                      : null,
                ),
              ),
            ),
            if (canOrder) CartBar(languageCode: languageCode),
          ],
        ),
      ),
    );
  }
}

/// Provides what ordering needs, and keeps the cart in step with the menu.
/// Needs a [MenuCubit] above it.
class _Ordering extends StatelessWidget {
  const _Ordering({
    required this.repository,
    required this.tokens,
    required this.savedCart,
    required this.pushDevice,
    required this.language,
    required this.openPaymentPage,
    required this.tableCode,
    required this.needsVenueCode,
    required this.onBusy,
    required this.child,
  });

  final GuestOrderRepository repository;
  final OrderTokenStore tokens;
  final SavedText savedCart;
  final PushDevice pushDevice;

  /// The language of the app now.
  final GuestLanguage Function() language;

  /// Or `null` if guests cannot pay online.
  final void Function(Uri page)? openPaymentPage;

  /// Or `null` for a guest who collects the order.
  final String? tableCode;

  /// Whether guests at a table show with a code that they are in the venue.
  final bool needsVenueCode;

  /// Says when an order is on its way, and when the guest knows what became of
  /// it.
  final void Function({required bool isBusy}) onBusy;
  final Widget child;

  @override
  Widget build(BuildContext context) => MultiBlocProvider(
    providers: [
      BlocProvider(
        create: (_) {
          final cubit = switch (tableCode) {
            final code? => TableCubit(repository, code: code),
            null => TableCubit.takeaway(repository),
          };
          unawaited(cubit.load());
          return cubit;
        },
      ),
      BlocProvider(create: (_) => TableCallsCubit(repository)),
      BlocProvider(
        lazy: false,
        create: (_) {
          final cubit = MyOrdersCubit(repository, tokens);
          unawaited(cubit.refresh());
          return cubit;
        },
      ),
      BlocProvider(
        lazy: false,
        create: (context) => OrderNoticesCubit(
          repository,
          tokens,
          pushDevice,
          language: language,
          onTold: () => unawaited(context.read<MyOrdersCubit>().refresh()),
        ),
      ),
      if (openPaymentPage case final open?)
        BlocProvider(
          lazy: false,
          create: (_) {
            final cubit = BillCubit(repository, tokens, open: open);
            unawaited(cubit.refresh());
            return cubit;
          },
        ),
      BlocProvider(
        create: (context) => CartCubit(
          repository,
          tokens,
          onPlaced: context.read<MyOrdersCubit>().add,
          onMenuChanged: () => unawaited(context.read<MenuCubit>().load()),
          needsVenueCode: needsVenueCode,
          saved: savedCart,
        ),
      ),
    ],
    child: MultiBlocListener(
      listeners: [
        BlocListener<MenuCubit, MenuState>(
          listener: (context, state) {
            if (state case MenuReady(:final menu)) {
              context.read<CartCubit>().updateMenu(menu);
            }
          },
        ),
        BlocListener<MyOrdersCubit, List<OrderDto>>(
          listener: (context, orders) =>
              unawaited(context.read<OrderNoticesCubit>().follow(orders)),
        ),
        if (openPaymentPage != null)
          BlocListener<MyOrdersCubit, List<OrderDto>>(
            // Also when nothing is new, because others at the table order too.
            listener: (context, _) =>
                unawaited(context.read<BillCubit>().refresh()),
          ),
        BlocListener<CartCubit, CartState>(
          // The server knows better than what this page still offers.
          listenWhen: (_, state) =>
              state is CartRefused &&
              state.error.fieldErrors.containsKey('takeaway'),
          listener: (context, _) =>
              unawaited(context.read<TableCubit>().load()),
        ),
        BlocListener<CartCubit, CartState>(
          listenWhen: (before, now) => _isBusy(before) != _isBusy(now),
          listener: (_, state) => onBusy(isBusy: _isBusy(state)),
        ),
        BlocListener<TableCubit, TableState>(
          listener: (context, _) {
            if (context.read<TableCubit>().code case final code?) {
              unawaited(context.read<TableCallsCubit>().watch(code));
            }
          },
        ),
      ],
      child: child,
    ),
  );

  static bool _isBusy(CartState state) => switch (state) {
    CartSending() || CartUnsure() => true,
    CartRefused() => true, // The guest still has to read why.
    CartOpen() => false,
  };
}

/// Shows the language, and offers the others. Each is named in itself, so that
/// guests find theirs in a language that they cannot read.
class _LanguageButton extends StatelessWidget {
  const _LanguageButton({required this.language, required this.onChanged});

  final MenuLanguage language;
  final ValueChanged<MenuLanguage> onChanged;

  @override
  Widget build(BuildContext context) {
    final ownName = GuestLanguage.values.byName(language.name).ownName;
    return Semantics(
      identifier: 'tavern_guest_language_button',
      child: Builder(
        // The menu opens next to the button.
        builder: (context) => RealmButton.quiet(
          key: const ValueKey('tavern_guest_language_button'),
          icon: const Icon(RealmIcons.translate),
          child: Text(
            ownName,
            semanticsLabel: '${language.language}: $ownName',
          ),
          onPressed: () => unawaited(_choose(context)),
        ),
      ),
    );
  }

  Future<void> _choose(BuildContext context) async {
    final chosen = await showRealmMenu<String>(
      context: context,
      selected: language.name,
      options: [
        for (final GuestLanguage(:name, :ownName) in GuestLanguage.values)
          RealmOption(
            key: ValueKey('tavern_guest_language_$name'),
            identifier: 'tavern_guest_language_$name',
            value: name,
            // Or a screen reader reads it as if it were in the present one.
            locale: Locale(name),
            child: Text(ownName),
          ),
      ],
    );
    if (chosen != null) {
      onChanged(MenuLanguage.fromCode(chosen.value));
    }
  }
}
