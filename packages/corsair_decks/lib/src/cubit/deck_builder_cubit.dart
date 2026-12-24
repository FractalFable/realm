import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../repositories/deck_repository.dart';
import 'deck_builder_state.dart';

/// Manages deck selection, editing, live legality validation, text decklist
/// import/export, and persistence for the Corsair deck builder.
class DeckBuilderCubit extends Cubit<DeckBuilderState> {
  /// Creates a cubit backed by [_repository] and validated against [catalog].
  DeckBuilderCubit({required this._repository, required this.catalog})
    : super(const DeckBuilderLoading());

  final DeckRepository _repository;

  /// Active catalog used for card lookup and legality checks.
  final CardCatalog catalog;

  int _latestLoad = 0;

  /// Loads saved decks from the repository and activates the first deck (or a
  /// fresh draft when no saved decks exist).
  Future<void> load() async {
    final thisLoad = ++_latestLoad;
    final previousId = switch (state) {
      DeckBuilderReady(:final activeDeckId) => activeDeckId,
      _ => null,
    };
    emit(const DeckBuilderLoading());
    final result = await _repository.listDecks();
    if (isClosed || thisLoad != _latestLoad) {
      return;
    }
    emit(
      result.fold(
        onOk: (decks) => _readyFromDecks(decks, preferredDeckId: previousId),
        onErr: (error) => DeckBuilderFailure(error.message),
      ),
    );
  }

  /// Switches the active draft to [deck] and validates it against [catalog].
  void selectDeck(SavedDeckDto deck) {
    if (state case final DeckBuilderReady ready) {
      final issues = _validate(deck.name, deck.leaderId, deck.mainDeck);
      emit(
        ready.copyWith(
          activeDeckId: () => deck.id,
          draftName: deck.name,
          leaderId: deck.leaderId,
          entries: deck.mainDeck,
          validationIssues: issues,
          statusMessage: () => null,
        ),
      );
    }
  }

  /// Starts a new unsaved deck seeded from [starterColor]'s built-in starter
  /// deck (falling back to the first matching Leader in [catalog] if the
  /// starter cards are not in the active catalog).
  void createNewDeck(CardColor starterColor) {
    if (state case final DeckBuilderReady ready) {
      final draft = _newDraftForColor(starterColor);
      final issues = _validate(draft.name, draft.leaderId, draft.mainDeck);
      emit(
        ready.copyWith(
          activeDeckId: () => null,
          draftName: draft.name,
          leaderId: draft.leaderId,
          entries: draft.mainDeck,
          validationIssues: issues,
          statusMessage: () => 'Started new ${starterColor.name} deck.',
        ),
      );
    }
  }

  /// Changes the active Leader to [leaderId] and re-validates the main deck.
  void setLeader(String leaderId) {
    if (state case final DeckBuilderReady ready) {
      final normalized = leaderId.trim().toUpperCase();
      final card = catalog[normalized];
      if (card == null) {
        emit(
          ready.copyWith(
            statusMessage: () =>
                'Leader "$normalized" is not in the active catalog.',
          ),
        );
        return;
      }
      if (card.type != .leader) {
        emit(
          ready.copyWith(
            statusMessage: () => '"${card.name}" is not a Leader card.',
          ),
        );
        return;
      }
      final issues = _validate(ready.draftName, card.id, ready.entries);
      emit(
        ready.copyWith(
          leaderId: card.id,
          validationIssues: issues,
          statusMessage: () => null,
        ),
      );
    }
  }

  /// Updates the active draft's display [name].
  void setDeckName(String name) {
    if (state case final DeckBuilderReady ready) {
      if (ready.draftName == name) {
        return;
      }
      emit(ready.copyWith(draftName: name, statusMessage: () => null));
    }
  }

  /// Adds one copy of [cardId] to the main deck, enforcing Leader color match
  /// and max-copies-per-baseCardId limits with user-facing feedback.
  void addCard(String cardId) {
    if (state case final DeckBuilderReady ready) {
      final normalized = cardId.trim().toUpperCase();
      final card = catalog[normalized];
      if (card == null) {
        emit(
          ready.copyWith(
            statusMessage: () =>
                'Card "$normalized" is not in the active catalog.',
          ),
        );
        return;
      }
      if (card.type == .leader) {
        emit(
          ready.copyWith(
            statusMessage: () => 'Leader cards cannot be added to main deck.',
          ),
        );
        return;
      }
      final leader = catalog[ready.leaderId];
      if (leader != null &&
          leader.type == .leader &&
          !card.colors.every(leader.colors.contains)) {
        emit(
          ready.copyWith(
            statusMessage: () =>
                "${card.name} does not match ${leader.name}'s color.",
          ),
        );
        return;
      }

      final maxAllowed = catalog.maxCopiesFor(card.baseCardId);
      if (maxAllowed == 0) {
        emit(
          ready.copyWith(
            statusMessage: () => '${card.name} (${card.baseCardId}) is banned.',
          ),
        );
        return;
      }
      final currentBaseCopies = ready.countOfBaseId(card.baseCardId);
      if (currentBaseCopies >= maxAllowed) {
        emit(
          ready.copyWith(
            statusMessage: () =>
                'Max $maxAllowed copies of ${card.name} '
                '(${card.baseCardId}) allowed.',
          ),
        );
        return;
      }

      final nextEntries = List<DeckEntry>.of(ready.entries);
      final existingIndex = nextEntries.indexWhere((e) => e.cardId == card.id);
      if (existingIndex >= 0) {
        final existing = nextEntries[existingIndex];
        nextEntries[existingIndex] = DeckEntry(
          cardId: existing.cardId,
          count: existing.count + 1,
        );
      } else {
        nextEntries.add(DeckEntry(cardId: card.id, count: 1));
      }

      final issues = _validate(ready.draftName, ready.leaderId, nextEntries);
      emit(
        ready.copyWith(
          entries: nextEntries,
          validationIssues: issues,
          statusMessage: () => null,
        ),
      );
    }
  }

  /// Removes one copy of [cardId] from the main deck, deleting the row when
  /// its count reaches zero.
  void removeCard(String cardId) {
    if (state case final DeckBuilderReady ready) {
      final normalized = cardId.trim().toUpperCase();
      final existingIndex = ready.entries.indexWhere(
        (e) => e.cardId == normalized,
      );
      if (existingIndex < 0) {
        return;
      }
      final nextEntries = List<DeckEntry>.of(ready.entries);
      final existing = nextEntries[existingIndex];
      if (existing.count <= 1) {
        nextEntries.removeAt(existingIndex);
      } else {
        nextEntries[existingIndex] = DeckEntry(
          cardId: existing.cardId,
          count: existing.count - 1,
        );
      }
      final issues = _validate(ready.draftName, ready.leaderId, nextEntries);
      emit(
        ready.copyWith(
          entries: nextEntries,
          validationIssues: issues,
          statusMessage: () => null,
        ),
      );
    }
  }

  /// Updates the card pool search query.
  void setSearchQuery(String query) {
    if (state case final DeckBuilderReady ready) {
      if (ready.searchQuery == query) {
        return;
      }
      emit(ready.copyWith(searchQuery: query, statusMessage: () => null));
    }
  }

  /// Updates the card pool type filter (`null` shows all non-leader types).
  void setTypeFilter(CardType? type) {
    if (state case final DeckBuilderReady ready) {
      if (ready.typeFilter == type) {
        return;
      }
      emit(ready.copyWith(typeFilter: () => type, statusMessage: () => null));
    }
  }

  /// Parses standard `<count>x<cardId>` text decklist [text] via
  /// [parseDeckListText], updating the active draft when a Leader is found.
  DeckParseResult importFromText(String text) {
    final currentName = switch (state) {
      DeckBuilderReady(:final draftName) when draftName.trim().isNotEmpty =>
        draftName,
      _ => 'Imported Deck',
    };
    final result = parseDeckListText(text, catalog: catalog, name: currentName);
    if (state case final DeckBuilderReady ready) {
      if (result.deck case final parsed?) {
        final message = result.isValid
            ? 'Imported legal deck '
                  '(${parsed.mainDeckCount}/$mainDeckRequiredSize).'
            : 'Imported deck with ${result.issues.length} issue(s).';
        emit(
          ready.copyWith(
            leaderId: parsed.leaderId,
            entries: parsed.mainDeck,
            validationIssues: result.issues,
            statusMessage: () => message,
          ),
        );
      } else {
        final firstIssue = result.issues.isEmpty
            ? 'Could not import deck text.'
            : result.issues.first.message;
        emit(ready.copyWith(statusMessage: () => firstIssue));
      }
    }
    return result;
  }

  /// Formats the active draft into canonical `<count>x<cardId>` text via
  /// [formatDeckListText].
  String exportToText() => switch (state) {
    final DeckBuilderReady ready => formatDeckListText(ready.toDeckList()),
    _ => '',
  };

  /// Persists the active draft through the repository.
  Future<bool> saveActiveDeck() async {
    final current = state;
    if (current is! DeckBuilderReady || current.isSaving) {
      return false;
    }
    final trimmedName = current.draftName.trim();
    if (trimmedName.isEmpty) {
      emit(
        current.copyWith(statusMessage: () => 'Deck name must not be empty.'),
      );
      return false;
    }

    emit(current.copyWith(isSaving: true, statusMessage: () => null));
    final result = await _repository.saveDeck(
      SaveDeckRequest(
        id: current.activeDeckId,
        name: trimmedName,
        leaderId: current.leaderId,
        mainDeck: current.entries,
      ),
    );
    if (isClosed) {
      return false;
    }
    final latest = state is DeckBuilderReady
        ? state as DeckBuilderReady
        : current;
    return result.fold<bool>(
      onOk: (saved) {
        final updatedDecks = List<SavedDeckDto>.of(latest.decks);
        final index = updatedDecks.indexWhere((d) => d.id == saved.id);
        if (index >= 0) {
          updatedDecks[index] = saved;
        } else {
          updatedDecks.add(saved);
        }
        final issues = _validate(saved.name, saved.leaderId, saved.mainDeck);
        emit(
          latest.copyWith(
            decks: updatedDecks,
            activeDeckId: () => saved.id,
            draftName: saved.name,
            leaderId: saved.leaderId,
            entries: saved.mainDeck,
            validationIssues: issues,
            isSaving: false,
            statusMessage: () => 'Saved "${saved.name}".',
          ),
        );
        return true;
      },
      onErr: (error) {
        emit(
          latest.copyWith(
            isSaving: false,
            statusMessage: () => 'Save failed: ${error.message}',
          ),
        );
        return false;
      },
    );
  }

  /// Deletes the active saved deck (or discards an unsaved draft).
  Future<bool> deleteActiveDeck() async {
    final current = state;
    if (current is! DeckBuilderReady || current.isSaving) {
      return false;
    }
    final id = current.activeDeckId;
    if (id == null) {
      emit(
        _readyFromDecks(
          current.decks,
          statusMessage: 'Discarded unsaved draft.',
          searchQuery: current.searchQuery,
          typeFilter: current.typeFilter,
        ),
      );
      return true;
    }

    emit(current.copyWith(isSaving: true, statusMessage: () => null));
    final result = await _repository.deleteDeck(id);
    if (isClosed) {
      return false;
    }
    final latest = state is DeckBuilderReady
        ? state as DeckBuilderReady
        : current;
    return result.fold<bool>(
      onOk: (_) {
        final remaining = [
          for (final deck in latest.decks)
            if (deck.id != id) deck,
        ];
        emit(
          _readyFromDecks(
            remaining,
            statusMessage: 'Deleted "${current.draftName}".',
            searchQuery: latest.searchQuery,
            typeFilter: latest.typeFilter,
          ),
        );
        return true;
      },
      onErr: (error) {
        emit(
          latest.copyWith(
            isSaving: false,
            statusMessage: () => 'Delete failed: ${error.message}',
          ),
        );
        return false;
      },
    );
  }

  DeckBuilderReady _readyFromDecks(
    List<SavedDeckDto> decks, {
    String? preferredDeckId,
    String? statusMessage,
    String searchQuery = '',
    CardType? typeFilter,
  }) {
    if (decks.isNotEmpty) {
      var selected = decks.first;
      if (preferredDeckId != null) {
        for (final deck in decks) {
          if (deck.id == preferredDeckId) {
            selected = deck;
            break;
          }
        }
      }
      final issues = _validate(
        selected.name,
        selected.leaderId,
        selected.mainDeck,
      );
      return DeckBuilderReady(
        decks: decks,
        activeDeckId: selected.id,
        draftName: selected.name,
        leaderId: selected.leaderId,
        entries: selected.mainDeck,
        validationIssues: issues,
        searchQuery: searchQuery,
        typeFilter: typeFilter,
        statusMessage: statusMessage,
      );
    }

    final fallback = _newDraftForColor(.red);
    final issues = _validate(
      fallback.name,
      fallback.leaderId,
      fallback.mainDeck,
    );
    return DeckBuilderReady(
      decks: const [],
      draftName: fallback.name,
      leaderId: fallback.leaderId,
      entries: fallback.mainDeck,
      validationIssues: issues,
      searchQuery: searchQuery,
      typeFilter: typeFilter,
      statusMessage: statusMessage,
    );
  }

  DeckList _newDraftForColor(CardColor color) {
    final starter = buildStarterDeck(color);
    if (catalog[starter.leaderId] != null) {
      return DeckList(
        name: 'New ${starter.name}',
        leaderId: starter.leaderId,
        mainDeck: starter.mainDeck,
      );
    }
    CardDefinition? matchingLeader;
    CardDefinition? anyLeader;
    for (final card in catalog.manifest.cards) {
      if (card.type == .leader) {
        anyLeader ??= card;
        if (card.colors.contains(color)) {
          matchingLeader = card;
          break;
        }
      }
    }
    final leader = matchingLeader ?? anyLeader;
    return DeckList(
      name: 'New ${_capitalize(color.name)} Deck',
      leaderId: leader?.id ?? starter.leaderId,
      mainDeck: const [],
    );
  }

  List<DeckValidationIssue> _validate(
    String name,
    String leaderId,
    List<DeckEntry> entries,
  ) => validateDeck(
    DeckList(name: name, leaderId: leaderId, mainDeck: entries),
    catalog,
  );
}

String _capitalize(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
