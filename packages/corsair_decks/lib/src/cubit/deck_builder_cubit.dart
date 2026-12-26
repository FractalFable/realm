import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../deck_share_code.dart';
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
      final issues = _validate(
        deck.name,
        deck.leaderId,
        deck.mainDeck,
        formatId: ready.selectedFormatId,
      );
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
      final issues = _validate(
        draft.name,
        draft.leaderId,
        draft.mainDeck,
        formatId: ready.selectedFormatId,
      );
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

  /// Duplicates the active draft into a new unsaved deck named `"<Name> (Copy)"`.
  void cloneCurrentDeck() {
    if (state case final DeckBuilderReady ready) {
      final baseName = ready.draftName.trim().isEmpty
          ? 'Deck'
          : ready.draftName.trim();
      final copyName = '$baseName (Copy)';
      final entries = List<DeckEntry>.of(ready.entries);
      final issues = _validate(
        copyName,
        ready.leaderId,
        entries,
        formatId: ready.selectedFormatId,
      );
      emit(
        ready.copyWith(
          activeDeckId: () => null,
          draftName: copyName,
          entries: entries,
          validationIssues: issues,
          statusMessage: () => 'Cloned "$baseName" as an unsaved copy.',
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
      final issues = _validate(
        ready.draftName,
        card.id,
        ready.entries,
        formatId: ready.selectedFormatId,
      );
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

      final maxAllowed = catalog.maxCopiesFor(
        card.baseCardId,
        format: ready.selectedFormat(catalog),
      );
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

      final issues = _validate(
        ready.draftName,
        ready.leaderId,
        nextEntries,
        formatId: ready.selectedFormatId,
      );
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
      final issues = _validate(
        ready.draftName,
        ready.leaderId,
        nextEntries,
        formatId: ready.selectedFormatId,
      );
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

  /// Updates the card pool source pack filter (`null` shows all packs).
  void setPackFilter(String? packId) {
    if (state case final DeckBuilderReady r when r.packFilter != packId) {
      emit(r.copyWith(packFilter: () => packId, statusMessage: () => null));
    }
  }

  /// Updates the card pool keyword filter (`null` shows all cards).
  void setKeywordFilter(CardKeyword? keyword) {
    if (state case final DeckBuilderReady r when r.keywordFilter != keyword) {
      emit(r.copyWith(keywordFilter: () => keyword, statusMessage: () => null));
    }
  }

  /// Selects a [GameFormat] by [formatId] (`null` for all packs) and
  /// re-validates the active draft.
  void setFormat(String? formatId) {
    if (state case final DeckBuilderReady ready) {
      final resolved = formatId == null ? null : catalog.formatById(formatId);
      if (formatId != null && resolved == null) {
        emit(
          ready.copyWith(statusMessage: () => 'Unknown format "$formatId".'),
        );
        return;
      }
      if (ready.selectedFormatId == resolved?.id) {
        return;
      }
      final issues = _validate(
        ready.draftName,
        ready.leaderId,
        ready.entries,
        formatId: resolved?.id,
      );
      emit(
        ready.copyWith(
          selectedFormatId: () => resolved?.id,
          validationIssues: issues,
          statusMessage: () => null,
        ),
      );
    }
  }

  /// Parses `<count>x<cardId>` text or a versioned `CSR1.` share code,
  /// updating the active draft when a Leader is found.
  DeckParseResult importFromText(String text) {
    final current = state;
    final currentName = switch (current) {
      DeckBuilderReady(:final draftName) when draftName.trim().isNotEmpty =>
        draftName,
      _ => 'Imported Deck',
    };
    final formatId = current is DeckBuilderReady
        ? current.selectedFormatId
        : null;

    var resolvedText = text;
    if (looksLikeDeckShareCode(text)) {
      try {
        resolvedText = decodeDeckShareCode(text);
      } on FormatException catch (error) {
        final issue = DeckValidationIssue(
          code: .syntaxError,
          message: error.message,
        );
        if (current is DeckBuilderReady) {
          emit(current.copyWith(statusMessage: () => error.message));
        }
        return DeckParseResult(issues: [issue]);
      }
    }

    final parsedResult = parseDeckListText(
      resolvedText,
      catalog: catalog,
      name: currentName,
    );
    final result = parsedResult.deck != null && formatId != null
        ? DeckParseResult(
            deck: parsedResult.deck,
            issues: [
              for (final issue in parsedResult.issues)
                if (issue.code == .syntaxError ||
                    issue.code == .nonPositiveCount ||
                    issue.code == .multipleLeaders ||
                    (issue.code == .unknownCard &&
                        issue.cardId != parsedResult.deck!.leaderId &&
                        !parsedResult.deck!.mainDeck.any(
                          (e) => e.cardId == issue.cardId,
                        )))
                  issue,
              ...validateDeck(
                parsedResult.deck!,
                catalog,
                format: catalog.formatById(formatId),
              ),
            ],
          )
        : parsedResult;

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

  /// Encodes the active draft as a versioned `CSR1.` share code.
  String exportShareCode() => switch (state) {
    final DeckBuilderReady ready => encodeDeckShareCode(ready.toDeckList()),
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
        final issues = _validate(
          saved.name,
          saved.leaderId,
          saved.mainDeck,
          formatId: latest.selectedFormatId,
        );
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

  /// Saves [deck] as a new one and leaves the deck that is being edited alone.
  ///
  /// Returns what went wrong, or `null` once it is saved.
  Future<String?> addDeck(DeckList deck) async {
    final result = await _repository.saveDeck(
      SaveDeckRequest(
        name: deck.name,
        leaderId: deck.leaderId,
        mainDeck: deck.mainDeck,
      ),
    );
    return result.fold<String?>(
      onOk: (saved) {
        if (!isClosed) {
          if (state case final DeckBuilderReady ready
              when !ready.decks.any((d) => d.id == saved.id)) {
            emit(ready.copyWith(decks: [...ready.decks, saved]));
          }
        }
        return null;
      },
      onErr: (error) => error.message,
    );
  }

  /// Deletes the active saved deck (or discards an unsaved draft).
  Future<bool> deleteActiveDeck() async {
    final current = state;
    if (current is! DeckBuilderReady || current.isSaving) {
      return false;
    }
    final id = current.activeDeckId;
    final name = current.activeSavedDeck?.name ?? current.draftName;
    if (id == null) {
      emit(
        _readyFromDecks(
          current.decks,
          statusMessage: 'Discarded unsaved draft.',
          searchQuery: current.searchQuery,
          typeFilter: current.typeFilter,
          packFilter: current.packFilter,
          keywordFilter: current.keywordFilter,
          selectedFormatId: current.selectedFormatId,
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
            statusMessage: 'Deleted "$name".',
            searchQuery: latest.searchQuery,
            typeFilter: latest.typeFilter,
            packFilter: latest.packFilter,
            keywordFilter: latest.keywordFilter,
            selectedFormatId: latest.selectedFormatId,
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
    String? packFilter,
    CardKeyword? keywordFilter,
    String? selectedFormatId,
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
        formatId: selectedFormatId,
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
        packFilter: packFilter,
        keywordFilter: keywordFilter,
        selectedFormatId: selectedFormatId,
        statusMessage: statusMessage,
      );
    }

    final fallback = _newDraftForColor(.red);
    final issues = _validate(
      fallback.name,
      fallback.leaderId,
      fallback.mainDeck,
      formatId: selectedFormatId,
    );
    return DeckBuilderReady(
      decks: const [],
      draftName: fallback.name,
      leaderId: fallback.leaderId,
      entries: fallback.mainDeck,
      validationIssues: issues,
      searchQuery: searchQuery,
      typeFilter: typeFilter,
      packFilter: packFilter,
      keywordFilter: keywordFilter,
      selectedFormatId: selectedFormatId,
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
    List<DeckEntry> entries, {
    String? formatId,
  }) => validateDeck(
    DeckList(name: name, leaderId: leaderId, mainDeck: entries),
    catalog,
    format: formatId == null ? null : catalog.formatById(formatId),
  );
}

String _capitalize(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
