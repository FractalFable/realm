import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../reading/scan_job.dart';
import '../reading/start_scan.dart';
import '../repositories/card_print_repository.dart';
import '../scanned_deck.dart';
import 'scan_state.dart';

/// Reads the deck in a picture, and keeps what the player changes in it.
class ScanCubit extends Cubit<ScanState> {
  /// Creates a cubit for decks of [catalog].
  ScanCubit({
    required this.catalog,
    required this._prints,
    required this._startScan,
  }) : super(const ScanWaiting());

  /// The cards that may be in a picture.
  final CardCatalog catalog;
  final CardPrintRepository _prints;
  final StartScan _startScan;

  RunningScan? _scan;
  ui.Image? _picture;

  /// Counts the pictures, because an older one may be done later.
  int _turn = 0;

  static const _noPicture = 'This file is not a picture that can be read here.';

  /// Reads the picture in the file [bytes], which is `null` if the file could
  /// not be read.
  Future<void> read(Uint8List? bytes) async {
    final turn = _forget();
    bool isOver() => isClosed || turn != _turn;
    if (bytes == null) return emit(const ScanWaiting(problem: _noPicture));
    emit(const ScanReading());

    final picture = await openPicture(bytes, longest: DeckReader.longestSide);
    if (isOver()) return picture?.dispose();
    if (picture == null) return emit(const ScanWaiting(problem: _noPicture));
    _picture = picture;
    emit(ScanReading(picture: picture));

    final (rgba, prints) = await (
      pixelsOf(picture),
      _prints.printsOf(catalog),
    ).wait;
    if (isOver()) return;
    if (rgba == null) return _fail(_noPicture);
    final GameRules(:minDeckSize, :maxDeckSize) = catalog.rules;
    final List<ReadCard> cards;
    try {
      final scan = _scan = _startScan(
        ScanJob(
          width: picture.width,
          height: picture.height,
          rgba: rgba,
          cards: ScanJob.cardsAsText(catalog),
          deckSize: minDeckSize == maxDeckSize ? minDeckSize : null,
          prints: prints.valueOrNull,
        ),
      );
      cards = await scan.cards;
    } on Object catch (error, trace) {
      if (isOver()) return;
      addError(error, trace);
      return _fail('Something went wrong while reading this picture.');
    }
    if (isOver()) return;
    _scan = null;
    if (cards.isEmpty) {
      return _fail(switch (prints) {
        Ok(value: _?) =>
          'No cards were found in this picture. Sharp and straight pictures '
              'work best.',
        Ok() =>
          'No cards were found in this picture. With these cards, only lists '
              'with card numbers or names can be read.',
        Err(error: ApiError(code: .unauthorized)) =>
          'No list was found in this picture. Sign in to read pictures of '
              'cards, too.',
        Err() =>
          'No list was found in this picture, and pictures of cards cannot be '
              'read right now, because the server did not send what that takes.',
      });
    }
    emit(ScanReady(picture: picture, deck: ScannedDeck.from(cards, catalog)));
  }

  void _fail(String problem) {
    _forget();
    emit(ScanWaiting(problem: problem));
  }

  /// Leaves the picture, so that the player can choose another one.
  void startOver() {
    _forget();
    emit(const ScanWaiting());
  }

  int _forget() {
    _scan?.stop();
    _scan = null;
    // The next state comes before anything is drawn again.
    _picture?.dispose();
    _picture = null;
    return ++_turn;
  }

  void _change(ScannedDeck Function(ScannedDeck deck) change) {
    if (state case ScanReady(:final picture, :final deck)) {
      emit(ScanReady(picture: picture, deck: change(deck)));
    }
  }

  /// Takes [cardId] as the Leader.
  void setLeader(String cardId) => _change(
    (deck) => deck.withLeader(
      deck.leader?.as(cardId) ??
          ScannedCard(cardId: cardId, copies: 1, area: null),
    ),
  );

  /// Says that the card at [index] is [cardId].
  void setCard(int index, String cardId) =>
      _change((deck) => deck.withCard(index, deck.cards[index].as(cardId)));

  /// Says that the card at [index] is right as it is.
  void confirm(int index) => _change((deck) {
    final card = deck.cards[index];
    return deck.withCard(index, card.as(card.cardId).times(card.copies));
  });

  /// Says how many [copies] there are of the card at [index]. Without any, it
  /// goes away.
  void setCopies(int index, int copies) => _change(
    (deck) => deck.withCard(
      index,
      copies <= 0 ? null : deck.cards[index].times(copies),
    ),
  );

  /// Adds a card that is missing.
  void addCard(String cardId) => _change((deck) {
    final index = deck.cards.indexWhere((card) => card.cardId == cardId);
    return index < 0
        ? deck.plus(ScannedCard(cardId: cardId, copies: 1, area: null))
        : deck.withCard(
            index,
            deck.cards[index].times(deck.cards[index].copies + 1),
          );
  });

  @override
  Future<void> close() {
    _forget();
    return super.close();
  }
}
