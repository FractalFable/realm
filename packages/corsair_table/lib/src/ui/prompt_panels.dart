part of 'game_table_screen.dart';

/// The panel for a question of the match that the table itself cannot ask.
mixin _PromptPanels on _CardMoves {
  /// The cards that the first idea of the coach is about.
  Set<String> get _ideaCards;

  /// The cards that the match asks about and that are not on the table. Where
  /// nothing beside the table can show it, also the card that asks.
  Widget? _panel({
    required bool isRoomy,
    required bool isTall,
    required bool isOnCard,
  }) {
    final active = widget.active;
    final catalog = widget.catalog;
    final words = catalog.words;
    final prompt = askedOf(active);
    void submit(GameAction action) =>
        unawaited(context.read<TableCubit>().submitAction(action));
    void submitAtOnce(GameAction action) {
      submit(action);
      _pauseTaps();
    }

    final key = ValueKey('corsair_ask_${active.projectedState.sequence}');
    // The order in which the player takes them for Life counts.
    final isOrdered =
        prompt is SelectFromRevealedPrompt &&
        prompt.toLife &&
        _picksOf(prompt) > 1;
    return switch (prompt) {
      SelectTargetsPrompt(
        :final candidateInstanceIds,
        :final minTargets,
        :final maxTargets,
        :final pendingEffect,
      )
          when !areOnTable(active, candidateInstanceIds) =>
        CardPicker(
          key: key,
          title: targetTitle(prompt, words: words),
          catalog: catalog,
          cards: {
            for (final id in candidateInstanceIds)
              id: cardOfPrompt(active.projectedState, id),
          },
          isMine: (id) => isAbilityOf(active.bottomSeat, id),
          eligible: candidateInstanceIds.toSet(),
          min: minTargets,
          max: maxTargets,
          fits: _fitTogether,
          hasFilters: true,
          ideaCards: _ideaCards,
          pilePlaceOf: (chosen, id) =>
              chosenPlace(active.projectedState, prompt, chosen, id),
          note: switch ([
            ?orderNote(prompt),
            if (togetherLabel(pendingEffect).trim() case final label
                when label.isNotEmpty)
              label,
          ]) {
            [] => null,
            final notes => notes.join(' · '),
          },
          onConfirm: (ids) =>
              submit(SelectTargetsAction(targetInstanceIds: ids)),
          // Where the order counts, the player sees it before it is final.
          onFull:
              !isOrderedBy(prompt) &&
                  _isOneTap(maxTargets > 1 ? .several : .elsewhere)
              ? (ids) =>
                    submitAtOnce(SelectTargetsAction(targetInstanceIds: ids))
              : null,
          isPaused: () => _isPaused,
          skip: minTargets > 0 ? null : const SkipTargetsButton(),
        ),
      SelectFromRevealedPrompt(
        :final revealedCards,
        :final eligibleInstanceIds,
        :final picksLeft,
        :final search,
      ) =>
        CardPicker(
          key: key,
          title: switch (_picksOf(prompt) > 1 ? 'cards' : 'a card') {
            final what when prompt.toLife => 'Take $what to your ${words.life}',
            final what when search?.to == .trash =>
              'Take $what to the ${words.trash}',
            final what => 'Take $what',
          },
          catalog: catalog,
          cards: {for (final card in revealedCards) card.instanceId: card},
          eligible: eligibleInstanceIds.toSet(),
          ideaCards: _ideaCards,
          hasFilters: true,
          min: 1,
          max: _picksOf(prompt),
          fits: (ids) => prompt.fitTogether(ids, catalog),
          note: picksLeft > 1 && !prompt.takesSeveral
              ? 'Up to $picksLeft more'
              : isOrdered
              ? firstOnTop
              : null,
          pilePlaceOf: isOrdered
              ? (chosen, id) => switch (chosen.indexOf(id)) {
                  -1 => null,
                  final index => pilePlace(
                    index,
                    size:
                        chosen.length +
                        active.projectedState.boardOf(prompt.player).lifeCount,
                  ),
                }
              : null,
          confirmLabel: 'Take',
          onConfirm: (ids) => submit(_take(prompt, ids)),
          onFull:
              !isOrdered && _isOneTap(_picksOf(prompt) > 1 ? .several : .search)
              ? (ids) => submitAtOnce(_take(prompt, ids))
              : null,
          isPaused: () => _isPaused,
          skip: Semantics(
            identifier: 'corsair_take_none',
            child: InkButton(
              key: const ValueKey('corsair_take_none'),
              kind: .no,
              onPressed: () => submit(const SelectRevealedCardAction()),
              child: const Text('Take None'),
            ),
          ),
        ),
      final ArrangeCardsPrompt prompt => ArrangeCards(
        key: key,
        prompt: prompt,
        catalog: catalog,
        pileSize: _pileSizeOf(prompt),
        onDone: submit,
      ),
      LifeTriggerPrompt(:final lifeCard) when !isRoomy || !isTall => _question(
        prompt,
        key: key,
        card: catalog.require(lifeCard.cardId),
        isTrigger: true,
      ),
      ConfirmAbilityPrompt(:final all, others: [_, ...], :final canRefuseAny)
          when !isOnCard =>
        CardPicker(
          key: key,
          title: whichFirst,
          catalog: catalog,
          // One card can have several of them.
          cards: {
            for (final (index, trigger) in all.indexed)
              '$index': CardInstance(
                instanceId: '$index',
                cardId: trigger.sourceCardId,
              ),
          },
          captions: {
            for (final (index, trigger) in all.indexed)
              '$index': whichOf(active, all, trigger, words),
          },
          eligible: {for (var i = 0; i < all.length; i++) '$i'},
          min: 1,
          max: 1,
          confirmLabel: 'Activate',
          onConfirm: (ids) => submit(
            ConfirmAbilityAction(use: true, index: int.parse(ids.single)),
          ),
          skip: canRefuseAny ? skipAllButton(context) : null,
        ),
      ConfirmAbilityPrompt(:final trigger, others: []) when !isRoomy =>
        _question(
          prompt,
          key: key,
          card: catalog.require(trigger.sourceCardId),
        ),
      ChooseOptionPrompt(:final sourceInstanceId, :final abilityId, spots: null)
          when !isRoomy =>
        switch (cardOfPrompt(active.projectedState, sourceInstanceId)) {
          final card? => _question(
            prompt,
            key: key,
            card: catalog.require(card.cardId),
            isTrigger: catalog
                .require(card.cardId)
                .abilities
                .any((a) => a.id == abilityId && a.trigger == .lifeTrigger),
          ),
          null => null,
        },
      _ => null,
    };
  }

  /// How many cards the player can take with one answer. If only one is there to
  /// take, it is as if only one was allowed.
  int _picksOf(SelectFromRevealedPrompt prompt) => prompt.takesSeveral
      ? math.max(1, prompt.mostTogether(widget.catalog))
      : 1;

  static GameAction _take(SelectFromRevealedPrompt prompt, List<String> ids) =>
      prompt.takesSeveral && prompt.picksLeft > 1
      ? SelectRevealedCardsAction(chosenInstanceIds: ids)
      : SelectRevealedCardAction(chosenInstanceId: ids.single);

  /// How many cards the pile has that [prompt] is about.
  int _pileSizeOf(ArrangeCardsPrompt prompt) {
    final board = widget.active.projectedState.boardOf(prompt.owner);
    return prompt.life ? board.lifeCount : board.deckCount;
  }

  /// How large the panel is, in the [room] that there is: only as wide as its
  /// cards, and so low that the table stays in sight above a few of them. The
  /// fewer they are, the larger is each.
  Size _panelSize(Size room, double textScale) {
    final prompt = askedOf(widget.active);
    final (count, piles) = switch (prompt) {
      SelectTargetsPrompt(:final candidateInstanceIds) => (
        candidateInstanceIds.length,
        1,
      ),
      SelectFromRevealedPrompt(:final revealedCards) => (
        revealedCards.length,
        1,
      ),
      ConfirmAbilityPrompt(:final all) => (all.length, 1),
      // Each pile has a place at its end. A single card has only buttons.
      final ArrangeCardsPrompt prompt =>
        prompt.cards.length > 1 &&
                ArrangeCards.splits(prompt, pileSize: _pileSizeOf(prompt))
            ? (prompt.cards.length + 1, 2)
            : (prompt.cards.length, 1),
      _ => (0, 0),
    };
    if (count == 0) return room;
    final isOneTap =
        prompt is SelectFromRevealedPrompt &&
            _picksOf(prompt) == 1 &&
            _isOneTap(.search) ||
        prompt is SelectTargetsPrompt &&
            prompt.maxTargets == 1 &&
            _isOneTap(.elsewhere);
    // The title, the text of a card or the words above each, and the buttons.
    final besides =
        102 +
        40 * textScale +
        CardPicker.textHeight(isOneTap: isOneTap) * textScale;
    final inside = room.width - CardPanel.sides;
    final least = room.height * 0.21;
    final most = math.min(
      room.height * (0.21 + 0.02 * (5 - count).clamp(0, 3)),
      (room.height * 0.6 - besides) / BoardCardTile.ratio,
    );
    final wanted = math.max(least, most).clamp(120, 320);
    final columns = math.max(1, (inside + 8) ~/ (wanted + 8));
    final rows = (count / columns).ceil() * piles;
    final low = rows * (wanted * BoardCardTile.ratio + 12) + besides;
    final height = low > room.height * 0.65 ? room.height : low;
    // A question about a single ability has its own width.
    if (prompt case ConfirmAbilityPrompt(others: [])) {
      return Size(room.width, height);
    }
    final width = cardWidthFor(
      count,
      Size(inside, (height - besides) / piles - 12),
    );
    final inRow = math.max(1, math.min(count, (inside + 8) ~/ (width + 8)));
    // Of all ways to have as many rows, the narrowest one is taken.
    final lines = (count / inRow).ceil();
    final perRow = (count / lines).ceil();
    return Size(
      math.min(
        room.width,
        math.max(
          CardPanel.leastWidth * textScale,
          perRow * (width + 8) - 8 + CardPanel.sides,
        ),
      ),
      math.min(
        height,
        lines * piles * (width * BoardCardTile.ratio + 12) + besides,
      ),
    );
  }

  Widget _question(
    PendingPrompt prompt, {
    required Key key,
    required CardDefinition card,
    bool isTrigger = false,
  }) {
    final (title, buttons) = questionOf(
      context,
      widget.active,
      widget.catalog,
      prompt,
    );
    return CardQuestionPanel(
      key: key,
      title: title,
      card: card,
      words: widget.catalog.words,
      isTrigger: isTrigger,
      note: prompt is LifeTriggerPrompt ? card.nameWithId : null,
      actions: buttons,
    );
  }
}
