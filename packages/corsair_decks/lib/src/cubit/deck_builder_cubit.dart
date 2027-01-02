import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../deck_share_code.dart';
import '../new_deck_choices.dart';
import '../repositories/deck_repository.dart';
import 'deck_builder_state.dart';

/// Manages deck selection, editing, live legality validation, text decklist
/// import/export, and persistence for the Corsair deck builder.
class DeckBuilderCubit extends Cubit<DeckBuilderState> {
  /// Creates a cubit backed by [_repository] and validated against [catalog].
  ///
  /// The first [load] keeps the unsaved changes of [openDeck], for example from
  /// a cubit with other cards.
  DeckBuilderCubit({
    required this._repository,
    required this.catalog,
    DeckBuilderReady? openDeck,
  }) : _beforeLoad = openDeck,
       super(const DeckBuilderLoading());

  final DeckRepository _repository;

  /// Active catalog used for card lookup and legality checks.
  final CardCatalog catalog;

  int _latestLoad = 0;

  /// What was open before the decks were loaded again, until they are there.
  DeckBuilderReady? _beforeLoad;

  /// Goes up when the decks of one player give way to those of the next. What
  /// was asked for the one before then no longer counts.
  int _player = 0;

  /// How many decks were opened so far.
  int _openings = 0;

  /// The save or delete that is going on.
  Future<bool>? _change;

  Future<bool> _track(Future<bool> change) {
    if (_change != null) {
      return change; // It was refused, because another one is going on.
    }
    late final Future<bool> tracked;
    tracked = change.whenComplete(() {
      // The next player can have started another one.
      if (identical(_change, tracked)) {
        _change = null;
      }
    });
    return _change = tracked;
  }

  /// Shows [next], or keeps it until the decks are loaded.
  void _update(DeckBuilderReady next) {
    if (state is DeckBuilderReady) {
      emit(next);
    } else {
      _beforeLoad = next;
    }
  }

  /// The deck that is open, also while the saved ones load or cannot be loaded.
  DeckBuilderReady? get openDeck => switch (state) {
    final DeckBuilderReady ready => ready,
    _ => _beforeLoad,
  };

  /// Whether the open deck has changes that are saved nowhere. A new deck that
  /// nobody has touched yet does not count.
  bool get hasWorkToLose => switch (openDeck) {
    final open? => _hasWork(open),
    null => false,
  };

  bool _hasWork(DeckBuilderReady open) =>
      open.hasUnsavedChanges &&
      !(open.activeDeckId == null &&
          newDeckChoices(catalog)
              .map(_newDraftFrom)
              .followedBy([_emptyDraftFor(open.leaderId)])
              .any(
                (fresh) =>
                    fresh.name == open.draftName &&
                    open.hasSameCards(fresh.leaderId, fresh.mainDeck),
              ));

  /// Loads saved decks from the repository and activates the first deck (or a
  /// fresh draft when no saved decks exist).
  ///
  /// Unsaved changes stay open unless [keepsChanges] is off, as it has to be
  /// when the next player must not see them.
  Future<void> load({bool keepsChanges = true}) async {
    final thisLoad = ++_latestLoad;
    final previousId = openDeck?.activeDeckId;
    _beforeLoad = keepsChanges ? openDeck : null;
    emit(const DeckBuilderLoading());
    if (!keepsChanges) {
      _player++;
      _change = null;
    } else if (_change case final change?) {
      // Its result belongs to the open deck, and to the list.
      await change;
      if (isClosed || thisLoad != _latestLoad) {
        return;
      }
    }
    final result = await _repository.listDecks();
    if (isClosed || thisLoad != _latestLoad) {
      return;
    }
    switch (result) {
      case Ok(value: final decks):
        final open = _beforeLoad;
        _beforeLoad = null;
        final ready = _readyFromDecks(
          decks,
          preferredDeckId: open?.activeDeckId ?? previousId,
        );
        emit(
          open != null && _hasWork(open) ? _withChanges(ready, open) : ready,
        );
      case Err(:final error):
        emit(DeckBuilderFailure(error.message));
    }
  }

  /// [ready] with the changes of [open], as a new deck if its saved one is not
  /// there any more.
  DeckBuilderReady _withChanges(
    DeckBuilderReady ready,
    DeckBuilderReady open,
  ) => ready.copyWith(
    activeDeckId: () => ready.decks.any((deck) => deck.id == open.activeDeckId)
        ? open.activeDeckId
        : null,
    draftName: open.draftName,
    leaderId: open.leaderId,
    entries: open.entries,
    validationIssues: _validate(open.draftName, open.leaderId, open.entries),
    statusMessage: () => open.statusMessage,
  );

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
          opening: ++_openings,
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

  /// Starts a new unsaved deck with the cards of [starter], one of the
  /// [newDeckChoices].
  void createNewDeck(StarterDeck starter) => _startDraft(
    _newDraftFrom(starter),
    switch (CardColor.values.asNameMap()[starter.id]) {
      final color? => 'Started new ${color.name} deck.',
      null => 'Started new deck from "${starter.deck.name}".',
    },
  );

  /// Starts a new unsaved deck with no cards for the Leader [leaderId].
  void createEmptyDeck(String leaderId) {
    final draft = _emptyDraftFor(leaderId);
    _startDraft(draft, 'Started an empty deck for ${draft.name}.');
  }

  /// Starts a new unsaved deck with the cards of [deck], which comes from
  /// elsewhere and need not be legal.
  void openCopiedDeck(DeckList deck) =>
      _startDraft(deck, 'Started a new deck with the cards from the picture.');

  void _startDraft(DeckList draft, String message) {
    if (state case final DeckBuilderReady ready) {
      final issues = _validate(
        draft.name,
        draft.leaderId,
        draft.mainDeck,
        formatId: ready.selectedFormatId,
      );
      emit(
        ready.copyWith(
          opening: ++_openings,
          activeDeckId: () => null,
          draftName: draft.name,
          leaderId: draft.leaderId,
          entries: draft.mainDeck,
          validationIssues: issues,
          statusMessage: () => message,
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
          opening: ++_openings,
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
                '${catalog.words.leader} "$normalized" is not in the active catalog.',
          ),
        );
        return;
      }
      if (card.type != .leader) {
        emit(
          ready.copyWith(
            statusMessage: () =>
                '${card.nameWithId} cannot be the ${catalog.words.leader}.',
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

  /// Adds [copies] of [cardId] to the main deck, or as many of them as are
  /// still allowed, enforcing Leader color match and max-copies-per-baseCardId
  /// limits with user-facing feedback.
  void addCard(String cardId, {int copies = 1}) {
    assert(copies > 0, 'Use removeCard to take cards out.');
    // Or the same refusal again would be no change, and nobody would see it.
    if (state case final DeckBuilderReady ready
        when ready.statusMessage != null) {
      emit(ready.copyWith(statusMessage: () => null));
    }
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
            statusMessage: () =>
                '${catalog.words.leader} cards cannot be added to main deck.',
          ),
        );
        return;
      }
      final leader = catalog[ready.leaderId];
      if (leader != null &&
          leader.type == .leader &&
          !catalog.allowsColors(card, leader)) {
        emit(
          ready.copyWith(
            statusMessage: () =>
                '${card.nameWithId} does not match the color of '
                '${leader.nameWithId}.',
          ),
        );
        return;
      }

      if (leader != null && !leader.allowsInDeck(card)) {
        emit(
          ready.copyWith(
            statusMessage: () =>
                '${leader.nameWithId} does not allow ${card.nameWithId} in its '
                'deck.',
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

      final added = math.min(copies, maxAllowed - currentBaseCopies);
      final nextEntries = List<DeckEntry>.of(ready.entries);
      final existingIndex = nextEntries.indexWhere((e) => e.cardId == card.id);
      if (existingIndex >= 0) {
        final existing = nextEntries[existingIndex];
        nextEntries[existingIndex] = DeckEntry(
          cardId: existing.cardId,
          count: existing.count + added,
        );
      } else {
        nextEntries.add(DeckEntry(cardId: card.id, count: added));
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

  /// Updates the card pool attribute filter (`null` shows all cards).
  void setAttributeFilter(CardAttribute? attribute) {
    if (state case final DeckBuilderReady r
        when r.attributeFilter != attribute) {
      emit(
        r.copyWith(attributeFilter: () => attribute, statusMessage: () => null),
      );
    }
  }

  /// Selects a [GameFormat] by [formatId] (`null` for all packs) and
  /// re-validates the active draft.
  void setFormat(String? formatId) {
    if (state case final DeckBuilderReady ready) {
      final resolved = formatId == null
          ? null
          : catalog.formatById(formatId, now: DateTime.now());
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

  /// Whether [importFromText] would replace cards that are saved nowhere.
  bool importLosesWork(String text) => switch ((state, _parse(text).deck)) {
    (final DeckBuilderReady ready, final parsed?) =>
      _hasWork(ready) && !ready.hasSameCards(parsed.leaderId, parsed.mainDeck),
    _ => false,
  };

  DeckParseResult _parse(String text) {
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
        return DeckParseResult(issues: [issue]);
      }
    }

    final parsedResult = parseDeckListText(
      resolvedText,
      catalog: catalog,
      name: currentName,
    );
    return parsedResult.deck != null && formatId != null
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
                format: catalog.formatById(formatId, now: DateTime.now()),
              ),
            ],
          )
        : parsedResult;
  }

  /// Parses `<count>x<cardId>` text or a versioned `CSR1.` share code,
  /// updating the active draft when a Leader is found.
  DeckParseResult importFromText(String text) {
    final result = _parse(text);
    if (state case final DeckBuilderReady ready) {
      if (result.deck case final parsed?) {
        final message = result.isValid
            ? 'Imported legal deck '
                  '(${parsed.mainDeckCount}/${catalog.rules.deckSizeLabel}).'
            : 'Imported deck with ${result.issues.length} issue(s).';
        emit(
          ready.copyWith(
            leaderId: parsed.leaderId,
            opening: ++_openings,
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
  Future<bool> saveActiveDeck() => _track(_save());

  Future<bool> _save() async {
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

    final player = _player;
    emit(current.copyWith(isSaving: true, statusMessage: () => null));
    final result = await _repository.saveDeck(
      SaveDeckRequest(
        id: current.activeDeckId,
        name: trimmedName,
        leaderId: current.leaderId,
        mainDeck: current.entries,
      ),
    );
    if (isClosed || player != _player) {
      return false;
    }
    final latest = openDeck ?? current;
    return result.fold<bool>(
      onOk: (saved) {
        final updatedDecks = List<SavedDeckDto>.of(latest.decks);
        final index = updatedDecks.indexWhere((d) => d.id == saved.id);
        if (index >= 0) {
          updatedDecks[index] = saved;
        } else {
          updatedDecks.add(saved);
        }
        if (latest.activeDeckId != current.activeDeckId) {
          _update(latest.copyWith(decks: updatedDecks, isSaving: false));
          return true;
        }
        // What the player changed while this was saved is not saved yet.
        final isSame =
            latest.draftName == current.draftName &&
            latest.hasSameCards(current.leaderId, current.entries);
        final next = isSame
            ? latest.copyWith(
                draftName: saved.name,
                leaderId: saved.leaderId,
                entries: saved.mainDeck,
                validationIssues: _validate(
                  saved.name,
                  saved.leaderId,
                  saved.mainDeck,
                  formatId: latest.selectedFormatId,
                ),
              )
            : latest;
        _update(
          next.copyWith(
            decks: updatedDecks,
            activeDeckId: () => saved.id,
            isSaving: false,
            statusMessage: () => 'Saved "${saved.name}".',
          ),
        );
        return true;
      },
      onErr: (error) {
        _update(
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
    final player = _player;
    final result = await _repository.saveDeck(
      SaveDeckRequest(
        name: deck.name,
        leaderId: deck.leaderId,
        mainDeck: deck.mainDeck,
      ),
    );
    return result.fold<String?>(
      onOk: (saved) {
        if (!isClosed && player == _player) {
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
  Future<bool> deleteActiveDeck() => _track(_delete());

  Future<bool> _delete() async {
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
          attributeFilter: current.attributeFilter,
          selectedFormatId: current.selectedFormatId,
        ),
      );
      return true;
    }

    final player = _player;
    emit(current.copyWith(isSaving: true, statusMessage: () => null));
    final result = await _repository.deleteDeck(id);
    if (isClosed || player != _player) {
      return false;
    }
    final latest = openDeck ?? current;
    return result.fold<bool>(
      onOk: (_) {
        final remaining = [
          for (final deck in latest.decks)
            if (deck.id != id) deck,
        ];
        _update(
          _readyFromDecks(
            remaining,
            statusMessage: 'Deleted "$name".',
            searchQuery: latest.searchQuery,
            typeFilter: latest.typeFilter,
            packFilter: latest.packFilter,
            keywordFilter: latest.keywordFilter,
            attributeFilter: latest.attributeFilter,
            selectedFormatId: latest.selectedFormatId,
          ),
        );
        return true;
      },
      onErr: (error) {
        _update(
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
    CardAttribute? attributeFilter,
    String? selectedFormatId,
  }) {
    // Decks from when the server had other cards stay in the list, but do not
    // open by themselves.
    final selected =
        decks
            .where(
              (deck) =>
                  deck.id == preferredDeckId && catalog[deck.leaderId] != null,
            )
            .firstOrNull ??
        decks.where((d) => catalog.hasCards(d.toDeckList())).firstOrNull;
    if (selected != null) {
      final issues = _validate(
        selected.name,
        selected.leaderId,
        selected.mainDeck,
        formatId: selectedFormatId,
      );
      return DeckBuilderReady(
        opening: ++_openings,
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
        attributeFilter: attributeFilter,
        selectedFormatId: selectedFormatId,
        statusMessage: statusMessage,
      );
    }

    final fallback = _newDraftFrom(newDeckChoices(catalog).first);
    final issues = _validate(
      fallback.name,
      fallback.leaderId,
      fallback.mainDeck,
      formatId: selectedFormatId,
    );
    return DeckBuilderReady(
      opening: ++_openings,
      decks: decks,
      draftName: fallback.name,
      leaderId: fallback.leaderId,
      entries: fallback.mainDeck,
      validationIssues: issues,
      searchQuery: searchQuery,
      typeFilter: typeFilter,
      packFilter: packFilter,
      keywordFilter: keywordFilter,
      attributeFilter: attributeFilter,
      selectedFormatId: selectedFormatId,
      statusMessage: statusMessage,
    );
  }

  static DeckList _newDraftFrom(StarterDeck starter) => DeckList(
    name: 'New ${starter.deck.name}',
    leaderId: starter.deck.leaderId,
    mainDeck: starter.deck.mainDeck,
  );

  DeckList _emptyDraftFor(String leaderId) => DeckList(
    name: catalog[leaderId]?.nameWithId ?? leaderId,
    leaderId: leaderId,
    mainDeck: const [],
  );

  List<DeckValidationIssue> _validate(
    String name,
    String leaderId,
    List<DeckEntry> entries, {
    String? formatId,
  }) => validateDeck(
    DeckList(name: name, leaderId: leaderId, mainDeck: entries),
    catalog,
    format: formatId == null
        ? null
        : catalog.formatById(formatId, now: DateTime.now()),
  );
}
