import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// What the app knows about the player's lists.
@immutable
sealed class CardListsState {
  const CardListsState();
}

/// The lists are on their way.
final class CardListsLoading extends CardListsState {
  /// Creates the state.
  const CardListsLoading();
}

/// The lists are there and can change.
final class CardListsReady extends CardListsState {
  /// Creates the state.
  const CardListsReady(
    this.lists, {
    this.isSynced = true,
    this.problem,
    this.moveProblem,
  });

  /// The player's cards.
  final CardLists lists;

  /// Whether nothing waits on this device for the server.
  final bool isSynced;

  /// Why the last change was refused, or `null` if it was not.
  final String? problem;

  /// Why the account did not take the cards that are on the device from before
  /// the sign-in, or `null` if it did.
  final String? moveProblem;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CardListsReady &&
          other.lists == lists &&
          other.isSynced == isSynced &&
          other.problem == problem &&
          other.moveProblem == moveProblem);

  @override
  int get hashCode => Object.hash(lists, isSynced, problem, moveProblem);
}

/// The lists could not be loaded.
final class CardListsFailure extends CardListsState {
  /// Creates the state.
  const CardListsFailure(this.message);

  /// What went wrong, for the player.
  final String message;

  @override
  bool operator ==(Object other) =>
      other is CardListsFailure && other.message == message;

  @override
  int get hashCode => message.hashCode;
}
