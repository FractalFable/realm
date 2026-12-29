import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../card_text.dart';
import '../repositories/card_list_repository.dart';
import 'card_lists_state.dart';

/// Holds the cards that the player owns, wants, and plans to buy.
class CardListsCubit extends Cubit<CardListsState> {
  /// Creates the cubit. Call [load] next.
  ///
  /// [resumeSession] signs the player in again if that needs no password. The
  /// app can have started without a connection.
  CardListsCubit(this._repository, {this.resumeSession})
    : super(const CardListsLoading());

  final CardListRepository _repository;

  /// Called before a refresh while changes wait for the server.
  final Future<void> Function()? resumeSession;

  /// Goes up with each [load], so that answers from before are dropped.
  int _loads = 0;

  /// Loads the lists. Call it again when somebody signs in or out: what is
  /// shown goes away at once, because it can be somebody else's.
  Future<void> load() async {
    final load = ++_loads;
    if (state is! CardListsLoading) {
      emit(const CardListsLoading());
    }
    final result = await _repository.load();
    if (isClosed || load != _loads) {
      return;
    }
    emit(switch (result) {
      Ok(:final value) => _ready(value),
      Err(:final error) => CardListsFailure(error.message),
    });
  }

  /// Gets what other devices have changed, and sends what waits here. Unlike
  /// after [load], the lists stay in sight meanwhile.
  Future<void> refresh() async {
    final ready = state;
    if (ready is! CardListsReady) {
      return ready is CardListsFailure ? await load() : null;
    }
    final loads = _loads;
    if (!ready.isSynced) {
      await resumeSession?.call();
    }
    final result = await _repository.load();
    if (isClosed || loads != _loads) {
      return;
    }
    emit(switch (result) {
      Ok(:final value) => _ready(value),
      Err(:final error) => CardListsReady(
        switch (state) {
          CardListsReady(:final lists) => lists,
          CardListsLoading() || CardListsFailure() => ready.lists,
        },
        isSynced: false,
        problem: error.message,
      ),
    });
  }

  /// Makes the counts of [cardId] higher, or lower where a number is negative.
  ///
  /// It takes steps and not new counts, because a second tap can come before the
  /// screen shows the first.
  Future<void> step(
    String cardId, {
    int owned = 0,
    int wanted = 0,
    int toBuy = 0,
  }) => _change((lists) {
    final counts = lists[cardId];
    return {
      cardId: counts.copyWith(
        owned: counts.owned + owned,
        wanted: counts.wanted + wanted,
        toBuy: counts.toBuy + toBuy,
      ),
    };
  });

  /// Moves up to [copies] of a wanted card to the buy list.
  Future<void> moveToBuyList(String cardId, int copies) => _change((lists) {
    final counts = lists[cardId];
    final moved = copies.clamp(0, counts.wanted);
    return {
      cardId: counts.copyWith(
        wanted: counts.wanted - moved,
        toBuy: counts.toBuy + moved,
      ),
    };
  });

  /// The player got up to [copies] of a card from the buy list.
  Future<void> gotFromBuyList(String cardId, int copies) => _change((lists) {
    final counts = lists[cardId];
    final got = copies.clamp(0, counts.toBuy);
    return {
      cardId: counts.copyWith(
        toBuy: counts.toBuy - got,
        owned: counts.owned + got,
      ),
    };
  });

  /// The player got up to [copies] of a card from the want list.
  Future<void> gotFromWantList(String cardId, int copies) => _change((lists) {
    final counts = lists[cardId];
    final got = copies.clamp(0, counts.wanted);
    return {
      cardId: counts.copyWith(
        wanted: counts.wanted - got,
        owned: counts.owned + got,
      ),
    };
  });

  /// Puts what [deck] is missing on the buy list, or on the want list.
  Future<void> addMissing(DeckList deck, {bool onWantList = false}) => _change(
    (lists) => addMissingToList(
      missingFromDeck(deck, lists),
      lists,
      onWantList: onWantList,
    ),
  );

  /// The player owns [copies] of cards, by card ID, on top of what is on the
  /// list, or, if [replaces], instead of that.
  Future<void> enterOwned(Map<String, int> copies, {required bool replaces}) =>
      _change((lists) => ownedCounts(lists, copies, replaces: replaces));

  /// Takes every card off the buy list.
  Future<void> clearBuyList() => _change(
    (lists) => {
      for (final MapEntry(:key, :value) in lists.counts.entries)
        if (value.toBuy > 0) key: value.copyWith(toBuy: 0),
    },
  );

  /// Takes every card off the want list.
  Future<void> clearWantList() => _change(
    (lists) => {
      for (final MapEntry(:key, :value) in lists.counts.entries)
        if (value.wanted > 0) key: value.copyWith(wanted: 0),
    },
  );

  static CardListsReady _ready(CardListsCopy copy, {String? problem}) =>
      CardListsReady(
        copy.lists,
        isSynced: copy.isSynced,
        problem: problem,
        moveProblem: copy.moveProblem,
      );

  Future<void> _change(
    Map<String, CardCounts> Function(CardLists lists) counts,
  ) async {
    final ready = state;
    if (ready is! CardListsReady) {
      return;
    }
    final changed = counts(ready.lists);
    final steps = [
      for (final MapEntry(:key, :value) in changed.entries)
        if (CardStep.between(key, ready.lists[key], value) case final step
            when !step.isEmpty)
          step,
    ];
    if (steps.isEmpty) {
      return;
    }
    final load = _loads;
    // Shown at once, so that quick taps count from what they see.
    emit(
      CardListsReady(
        ready.lists.withCounts(changed),
        isSynced: ready.isSynced,
        moveProblem: ready.moveProblem,
      ),
    );
    final result = await _repository.change(steps);
    if (isClosed || load != _loads) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        final now = state;
        emit(
          _ready(value, problem: now is CardListsReady ? now.problem : null),
        );
      case Err(:final error):
        // Back to what is really there.
        final latest = await _repository.load();
        if (isClosed || load != _loads) {
          return;
        }
        emit(switch (latest) {
          Ok(:final value) => _ready(value, problem: error.message),
          Err(:final error) => CardListsFailure(error.message),
        });
    }
  }
}
