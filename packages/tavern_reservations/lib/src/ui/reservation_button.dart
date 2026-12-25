import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/my_reservations_cubit.dart';
import '../cubit/reservation_form_cubit.dart';
import '../repositories/reservation_repository.dart';
import '../storage/reservation_token_store.dart';
import 'reservation_page.dart';
import 'reservation_strings.dart';

/// Opens the page where guests ask for a table, and says how the next
/// reservation is doing. Needs a [MyReservationsCubit] above the app's
/// navigator.
class ReservationButton extends StatelessWidget {
  /// Creates the button in the language [languageCode].
  const ReservationButton({
    required this.repository,
    required this.tokens,
    required this.languageCode,
    this.takesNew = true,
    this.onOpen,
    super.key,
  });

  /// Where wishes go.
  final ReservationRepository repository;

  /// Remembers the guest's reservations.
  final ReservationTokenStore tokens;

  /// Language of the texts, such as `sl`.
  final String languageCode;

  /// Whether guests can ask for a table now. Otherwise they only see, and can
  /// cancel, what they have.
  final bool takesNew;

  /// Says when the page opens and when it is closed again. A new start of the app
  /// in between would lose what the guest has typed.
  final void Function({required bool isOpen})? onOpen;

  @override
  Widget build(BuildContext context) {
    final mine = context.watch<MyReservationsCubit>();
    final strings = ReservationStrings.fromCode(languageCode);
    return Semantics(
      identifier: 'tavern_reservations_button',
      child: TextButton.icon(
        key: const ValueKey('tavern_reservations_button'),
        icon: const Icon(Icons.event_seat_outlined),
        label: Text(switch (mine.state.next?.status) {
          .requested => strings.waitingShort,
          .accepted => strings.acceptedShort,
          _ => takesNew ? strings.open : strings.title,
        }),
        onPressed: () async {
          unawaited(mine.refresh());
          final messenger = ScaffoldMessenger.of(context);
          onOpen?.call(isOpen: true);
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => BlocProvider(
                create: (_) {
                  final cubit = ReservationFormCubit(
                    repository,
                    tokens,
                    onSent: mine.put,
                    onLost: () {
                      if (messenger.mounted) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(strings.lost)),
                        );
                      }
                      unawaited(mine.refresh()); // It may have arrived.
                    },
                  );
                  if (takesNew) {
                    unawaited(cubit.load());
                  }
                  return cubit;
                },
                child: ReservationPage(
                  languageCode: languageCode,
                  takesNew: takesNew,
                ),
              ),
            ),
          );
          onOpen?.call(isOpen: false);
        },
      ),
    );
  }
}
