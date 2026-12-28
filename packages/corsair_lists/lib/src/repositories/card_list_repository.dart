import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart' as protocol;
import 'package:corsair_protocol/corsair_protocol.dart'
    show ChangeCardListsRequest;
import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// The lists of a player, and whether the server has them like this.
///
/// [moveProblem] says why the account did not take the cards that are on the
/// device from before the sign-in.
@immutable
class const CardListsCopy(
  final CardLists lists, {
  final bool isSynced = true,
  final String? moveProblem,
}) {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CardListsCopy &&
          other.lists == lists &&
          other.isSynced == isSynced &&
          other.moveProblem == moveProblem);

  @override
  int get hashCode => Object.hash(lists, isSynced, moveProblem);
}

/// Where the cards are that a player owns, wants, and plans to buy.
abstract interface class CardListRepository {
  /// The lists as they are now.
  Future<ApiResult<CardListsCopy>> load();

  /// Makes all [steps], at most one for each card, and returns the lists after
  /// that.
  Future<ApiResult<CardListsCopy>> change(List<CardStep> steps);

  /// Adds those cards of [lists] that are on no list yet, and returns how many
  /// that were. The others keep their numbers. Fails if nobody can say which
  /// cards the account has.
  Future<ApiResult<int>> addMissing(CardLists lists);
}

/// The steps that give [here] the cards of [lists] that it does not have.
/// Leaves out what no list can take.
List<CardStep> missingSteps(CardLists here, CardLists lists) => [
  for (final MapEntry(key: id, value: counts) in lists.counts.entries)
    if (!here.counts.containsKey(id) &&
        counts.isValid &&
        checkListedCardId(id) == null)
      CardStep.between(id, const CardCounts(), counts),
];

/// The lists in the account of the signed-in player.
abstract interface class RemoteCardLists {
  /// The lists as they are now.
  Future<ApiResult<CardLists>> load();

  /// Makes the steps of [request], but only once for each of its ids.
  Future<ApiResult<CardLists>> change(ChangeCardListsRequest request);
}

/// Calls the endpoints of the Corsair server.
final class const ApiCardLists(final ApiClient _api)
    implements RemoteCardLists {
  @override
  Future<ApiResult<CardLists>> load() async => (await _api.call(
    protocol.getCardLists,
    const EmptyPayload(),
  )).map((answer) => answer.lists);

  @override
  Future<ApiResult<CardLists>> change(ChangeCardListsRequest request) async =>
      (await _api.call(
        protocol.changeCardLists,
        request,
      )).map((answer) => answer.lists);
}

/// Behaves like the server, in memory. For tests and previews.
final class FakeCardLists implements RemoteCardLists {
  /// Starts with [lists].
  FakeCardLists([CardLists? lists]) : lists = lists ?? CardLists();

  /// What is kept.
  CardLists lists;

  /// Answers every call instead, if it is there.
  ApiError? error;

  /// Whether a change arrives although [error] is the answer.
  bool losesAnswers = false;

  /// Waited for before each answer.
  Future<void>? delay;

  /// What was sent, also if it was refused.
  final List<ChangeCardListsRequest> sent = [];

  final Set<String> _made = {};

  @override
  Future<ApiResult<CardLists>> change(ChangeCardListsRequest request) async {
    sent.add(request);
    if ((error == null || losesAnswers) && _made.add(request.id)) {
      lists = lists.plus(request.steps);
    }
    return await _answer();
  }

  @override
  Future<ApiResult<CardLists>> load() => _answer();

  Future<ApiResult<CardLists>> _answer() async {
    final result = switch (error) {
      final error? => Err<CardLists, ApiError>(error),
      null => Ok<CardLists, ApiError>(lists),
    };
    await delay;
    return result;
  }
}

/// A [CardListRepository] for tests and previews, with [remote] behind it.
final class FakeCardListRepository implements CardListRepository {
  /// Starts with [lists].
  FakeCardListRepository([CardLists? lists]) : remote = FakeCardLists(lists);

  /// Keeps the lists, and can be made to fail.
  final FakeCardLists remote;

  @override
  Future<ApiResult<CardListsCopy>> load() async =>
      (await remote.load()).map(CardListsCopy.new);

  @override
  Future<ApiResult<CardListsCopy>> change(List<CardStep> steps) async =>
      (await remote.change(
        ChangeCardListsRequest(id: '${remote.sent.length}', steps: steps),
      )).map(CardListsCopy.new);

  @override
  Future<ApiResult<int>> addMissing(CardLists lists) async {
    final steps = missingSteps(remote.lists, lists);
    return (await change(steps)).map((_) => steps.length);
  }
}
