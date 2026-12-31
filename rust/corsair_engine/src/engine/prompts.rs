//! `engine/prompts.dart`: the answers of a player to what the match asks.

use super::*;

impl Engine<'_> {
    pub(super) fn apply_prompt_action(&self, state: &GameState, actor: Seat, action: &Action) -> EngineResult {
        let prompt = state.prompt.as_ref().expect("a prompt");
        if prompt.player() != actor {
            return refuse(RuleErrorCode::NotYourTurn, "Waiting on the other player to answer a prompt.");
        }
        match (prompt, action) {
            (Prompt::ChooseTurnOrder { .. }, Action::ChooseTurnOrder { go_first }) => {
                Ok(self.start_with(state.clone(), if *go_first { actor } else { actor.opponent() }))
            }
            (Prompt::Mulligan { .. }, Action::Mulligan { keep_hand }) => Ok(self.resolve_mulligan(state.clone(), actor, *keep_hand)),
            (Prompt::LifeTrigger { life_card, effect_of, .. }, Action::ResolveLifeTrigger { activate }) => {
                Ok(self.resolve_life_trigger(state.clone(), actor, life_card, *activate, *effect_of))
            }
            (Prompt::SelectTargets { .. }, Action::SelectTargets { targets }) => self.resolve_select_targets(state, targets),
            (Prompt::ConfirmAbility { trigger, others }, Action::ConfirmAbility { use_it, index, all }) => {
                let can_refuse = others.is_empty() || trigger.optional;
                let can_refuse_any = can_refuse || others.iter().any(|t| t.optional);
                let fits = if *use_it {
                    !all && match index {
                        None => can_refuse,
                        Some(index) => *index >= 0 && *index <= others.len() as i64,
                    }
                } else {
                    index.is_none() && if *all { can_refuse_any } else { can_refuse }
                };
                if !fits {
                    return must_answer();
                }
                Ok(self.resolve_confirm(state.clone(), if *use_it { Some(index.unwrap_or(0) as usize) } else { None }, *all))
            }
            (Prompt::ChooseOption { controller, source, ability_id, options, remaining_effects, labels, target_id, .. }, Action::ChooseOption { index })
                if *index >= 0 && (*index as usize) < options.len() =>
            {
                let mut effects = options[*index as usize].clone();
                effects.extend(remaining_effects.iter().cloned());
                let mut next = state.clone();
                next.unseen().sequence += 1;
                next.unseen().prompt = None;
                next = self.log(next, |_| {
                    let card = target_id.and_then(|id| self.find_card(state, id));
                    let for_card = card.map_or(String::new(), |(_, card)| format!(" for {}", self.catalog.card(card.card).name_with_id));
                    Entry {
                        // It can name a card that the other player does not see.
                        hidden: Some(format!("{} chose \"{}\"{for_card}.", up(actor), labels[*index as usize])),
                        hidden_for: Some(actor),
                        ..Entry::new(actor, "optionChosen", "ability", String::new())
                    }
                });
                Ok(self.execute_effect_queue(next, *controller, *source, ability_id, effects))
            }
            (Prompt::ArrangeCards { .. }, Action::ArrangeCards { top, bottom }) => self.resolve_arrange(state, top, bottom),
            (Prompt::SelectFromRevealed { .. }, Action::SelectRevealed { chosen }) => self.resolve_select_revealed(state, actor, *chosen),
            _ => must_answer(),
        }
    }

    fn resolve_confirm(&self, mut state: GameState, index: Option<usize>, all: bool) -> GameState {
        state.unseen().sequence += 1;
        let Some(Prompt::ConfirmAbility { trigger, others }) = state.unseen().prompt.take() else { unreachable!() };
        // Where the others are in the queue. They were taken from it in
        // order, and equal ones are skipped or not together.
        let mut places = Vec::new();
        let mut from = 0;
        for other in &others {
            let at = from + state.pending_triggers[from..].iter().position(|t| t == other).expect("a waiting ability of the prompt");
            places.push(at);
            from = at + 1;
        }
        let mut next = state;
        if let Some(index) = index {
            if index == 0 {
                return self.resolve_trigger(next, trigger, false);
            }
            let used = next.unseen().pending_triggers.remove(places[index - 1]);
            next.unseen().pending_triggers.insert(0, trigger);
            return self.resolve_trigger(next, used, false);
        }
        let can_refuse = others.is_empty() || trigger.optional;
        let mut refused = Vec::new();
        if can_refuse {
            refused.push(trigger.clone());
        }
        if all {
            for (other, at) in others.iter().zip(&places).rev() {
                if other.optional {
                    refused.insert(usize::from(can_refuse), next.unseen().pending_triggers.remove(*at));
                }
            }
        }
        if !can_refuse {
            next.unseen().pending_triggers.insert(0, trigger);
        }
        refused.iter().fold(next, |next, trigger| self.declined(next, trigger))
    }

    pub(super) fn start_with(&self, mut state: GameState, first: Seat) -> GameState {
        state.unseen().sequence += 1;
        state.first_player = first;
        state.active_player = first;
        state.unseen().phase = TurnPhase::Mulligan;
        state.unseen().prompt = None;
        let decider = state.log.first().and_then(|entry| entry.actor);
        state = self.log(state, |_| Entry::new(decider, "turnOrderChosen", "matchLifecycle", format!("{} will go first.", up(first))));
        let leaders = vec![state.boards[0].leader.id, state.boards[1].leader.id];
        let next = self.react_here(state, AbilityTrigger::OnGameStart, leaders, |_| {});
        if next.pending_triggers.is_empty() {
            self.deal_hands(next)
        } else {
            next
        }
    }

    pub(super) fn deal_hands(&self, state: GameState) -> GameState {
        let first = state.first_player;
        let rules = self.rules();
        let mut next = self.draw_cards(state, first, rules.opening_hand, false);
        next = self.draw_cards(next, first.opponent(), rules.opening_hand + rules.extra_cards_for_second, false);
        if rules.can_mulligan {
            next.unseen().prompt = Some(Prompt::Mulligan { player: first });
            next
        } else {
            self.deal_life_and_start(next)
        }
    }

    fn resolve_mulligan(&self, mut next: GameState, actor: Seat, keep_hand: bool) -> GameState {
        next.unseen().sequence += 1;
        let old_hand = next.board(actor).hand.clone();
        if !keep_hand {
            let mut rng = Rng { state: next.rng_state };
            let board = next.board_mut(actor);
            let count = board.hand.len();
            let mut combined = std::mem::take(&mut board.deck);
            combined.append(&mut board.hand);
            rng.shuffle(&mut combined);
            board.deck = combined.split_off(count).into();
            board.hand = combined;
            board.shown_in_hand.clear();
            next.unseen().rng_state = rng.state;
        }
        next = self.log(next, |next| {
            let hand = &next.board(actor).hand;
            Entry {
                hidden: Some(if keep_hand {
                    format!("{} kept the opening hand: {}.", up(actor), self.names_of(hand))
                } else {
                    format!("{} put back {}, and drew {}.", up(actor), self.names_of(&old_hand), self.names_of(hand))
                }),
                hidden_for: Some(actor),
                explained: hand.iter().chain(old_hand.iter()).map(|card| card.id).collect(),
                ..Entry::new(
                    actor,
                    "mulligan",
                    "matchLifecycle",
                    format!("{} {} opening hand.", up(actor), if keep_hand { "kept the" } else { "drew a new" }),
                )
            }
        });
        if actor == next.first_player {
            next.unseen().prompt = Some(Prompt::Mulligan { player: actor.opponent() });
            return next;
        }
        next.unseen().prompt = None;
        self.deal_life_and_start(next)
    }

    fn deal_life_and_start(&self, state: GameState) -> GameState {
        let first = state.first_player;
        let mut next = self.deal_initial_life(state, first);
        next = self.deal_initial_life(next, first.opponent());
        self.start_turn(next, first, 1)
    }

    fn resolve_life_trigger(&self, mut next: GameState, defender: Seat, life_card: &Card, activate: bool, effect_of: Option<Seat>) -> GameState {
        next.unseen().sequence += 1;
        next.unseen().prompt = None;
        if !activate {
            let to = self.hand_from_life(&next, defender, life_card);
            put(next.board_mut(defender), life_card.clone(), to, false);
            next = self.log(next, |_| Entry {
                hidden: (to == CardDestination::Hand)
                    .then(|| format!("{} added {} from {} to hand.", up(defender), self.catalog.card(life_card.card).name_with_id, self.rules().life_word)),
                hidden_for: Some(defender),
                explained: if to == CardDestination::Hand { vec![life_card.id] } else { Vec::new() },
                ..Entry::new(
                    defender,
                    "lifeAddedToHand",
                    "life",
                    format!("{} added the {} card to {}.", up(defender), self.rules().life_word, self.name_of(to)),
                )
            });
            return if to == CardDestination::Hand { self.react_to_life_in_hand(next, defender, effect_of) } else { next };
        }
        // The card goes to the trash, and what its trigger says happens.
        next.board_mut(defender).trash.push(face_down(life_card));
        next = self.log(next, |_| Entry {
            source: Some(life_card.id),
            revealed: vec![life_card.card],
            explained: vec![life_card.id],
            ..Entry::new(
                defender,
                "lifeTriggerActivated",
                "ability",
                format!("{} used the [{}] of {}.", up(defender), self.rules().trigger_word, self.catalog.card(life_card.card).name_with_id),
            )
        });
        let mut triggers = self.collect_card_triggers(&next, defender, life_card, AbilityTrigger::LifeTrigger, None);
        triggers.iter_mut().for_each(|t| t.is_next = true);
        if !self.catalog.uses_trigger(AbilityTrigger::OnLifeTriggerUsed) {
            triggers.append(&mut next.unseen().pending_triggers);
            next.unseen().pending_triggers = triggers.into();
            return next;
        }
        // It comes before what reacts to the damage.
        let seen = next.clone();
        triggers.append(&mut next.unseen().pending_triggers);
        next.unseen().pending_triggers = triggers.into();
        self.react(next, AbilityTrigger::OnLifeTriggerUsed, &Happening::new(&seen, vec![life_card.id]))
    }

    fn resolve_select_targets(&self, state: &GameState, chosen: &[Iid]) -> EngineResult {
        let Some(Prompt::SelectTargets { controller, source, ability_id, candidates, min_targets, max_targets, pending_effect: effect, remaining_effects, .. }) =
            &state.prompt
        else {
            unreachable!()
        };
        let (controller, source) = (*controller, *source);
        let count = chosen.len() as i64;
        if unique(chosen.iter().copied()).len() != chosen.len()
            || count < *min_targets
            || count > *max_targets
            || !chosen.iter().all(|id| candidates.contains(id))
            || match effect {
                // This is about who makes room.
                Step::PlayCard { chosen_id: Some(_), .. } => false,
                _ => effect.targeted().is_some_and(|aim| !state.fit_together(aim.target, chosen, self.catalog)),
            }
        {
            return refuse(RuleErrorCode::InvalidTarget, "Selected targets do not match prompt constraints.");
        }
        let to_play: Vec<Step> = match effect {
            Step::PlayCard { aim, rested, chosen_id: None, then } => chosen
                .iter()
                .flat_map(|id| {
                    let mut steps = vec![Step::PlayCard { aim: Aim::new(aim.target.clone(), 0, 1), rested: *rested, chosen_id: Some(*id), then: Vec::new() }];
                    steps.extend(self.with_chosen(state, then, &[*id]));
                    steps
                })
                .collect(),
            Step::WithTarget { effects, .. } => self.with_chosen(state, effects, chosen),
            Step::PayOrMore { cost, .. } => vec![cost.paid_with(chosen)],
            Step::MoveCards(step) if step.to.ends().is_some() => step.each_of(chosen),
            Step::SwapBasePower { first, second, duration, first_id: None } => chosen
                .iter()
                .map(|id| Step::SwapBasePower { first: first.clone(), second: second.clone(), duration: *duration, first_id: Some(*id) })
                .collect(),
            Step::AttachRestedEnergy { target, count, up_to: true, .. } => chosen
                .iter()
                .map(|id| {
                    Step::AttachEnergy(AttachEnergy {
                        target: target.clone(),
                        count: *count,
                        from: Some(Countable::RestedEnergy),
                        owner: TargetOwner::Me,
                        min_targets: 0,
                        target_id: Some(*id),
                        source_id: None,
                        is_rest: false,
                        up_to: true,
                    })
                })
                .collect(),
            Step::AttachEnergy(step) => match step.target_id {
                None => chosen.iter().map(|id| Step::AttachEnergy(step.to(*id, None, None, false))).collect(),
                // With none chosen, the player stops here.
                Some(target) if chosen.is_empty() => vec![Step::AttachEnergy(step.to(target, Some(0), None, false))],
                Some(target) => chosen.iter().map(|id| Step::AttachEnergy(step.to(target, None, Some(*id), false))).collect(),
            },
            _ => Vec::new(),
        };
        let mut next = state.clone();
        next.unseen().sequence += 1;
        next.unseen().prompt = None;
        if to_play.is_empty() && !matches!(effect, Step::WithTarget { .. }) {
            let removal = self.removal(&next, controller, source, ability_id, effect, chosen, remaining_effects.clone());
            if let Some(waiting) = self.offer_instead(&next, removal) {
                return Ok(waiting);
            }
            next = self.apply_targeted_effect(next, controller, source, ability_id, effect, chosen);
        }
        if next.is_game_over() {
            return Ok(next);
        }
        let mut effects = to_play;
        if matches!(effect, Step::PayOrMore { .. }) {
            effects.extend(self.with_paid(state, remaining_effects, chosen));
        } else {
            effects.extend(remaining_effects.iter().cloned());
        }
        Ok(self.execute_effect_queue(next, controller, source, ability_id, effects))
    }

    fn resolve_arrange(&self, state: &GameState, top: &[Iid], bottom: &[Iid]) -> EngineResult {
        let Some(Prompt::ArrangeCards { player, source, ability_id, owner, life, cards, to_bottom, at_bottom, first_to_deck, controller, remaining_effects }) = &state.prompt
        else {
            unreachable!()
        };
        let (player, owner, source) = (*player, *owner, *source);
        let ids: Vec<Iid> = top.iter().chain(bottom).copied().collect();
        let by_id = |id: &Iid| cards.iter().find(|card| card.id == *id);
        if ids.len() != cards.len() || unique(ids.iter().copied()).len() != ids.len() || !ids.iter().all(|id| by_id(id).is_some()) || !to_bottom && !bottom.is_empty() {
            return refuse(RuleErrorCode::InvalidPromptResponse, "Every card needs one place.");
        }
        let controller = controller.unwrap_or(player);
        let order: Vec<Card> = top.iter().map(|id| by_id(id).unwrap().clone()).collect();
        let who = up(player);
        let mut next = state.clone();
        next.unseen().sequence += 1;
        next.unseen().prompt = None;
        if *at_bottom {
            let deck = &mut next.board_mut(owner).deck;
            let kept = deck.len() - order.len();
            deck.truncate(kept);
            deck.extend(order.iter().cloned());
            next = self.log(next, |_| Entry {
                hidden: Some(format!("{who} ordered the cards at the bottom of the deck. The last one is at the end: {}.", self.names_of(&order))),
                hidden_for: Some(player),
                ..Entry::new(player, "cardsArranged", "ability", format!("{who} ordered the {} cards at the bottom of the deck.", order.len()))
            });
        } else if *first_to_deck {
            let before = next.clone();
            let board = next.board_mut(owner);
            board.life = order[1..].to_vec().into();
            board.deck.insert(0, face_down(&order[0]));
            next = self.log(next, |_| {
                let life = &self.rules().life_word;
                let others = if order.len() < 2 { String::new() } else { format!(". From the top of {life}: {}", self.names_of(&order[1..])) };
                Entry {
                    hidden: Some(format!("{who} put {} from {life} on top of the deck{others}.", self.names_of(&order[..1]))),
                    hidden_for: Some(player),
                    ..Entry::new(player, "cardsArranged", "ability", format!("{who} looked at all {life} cards and put one on top of the deck."))
                }
            });
            next = self.react_to_life_lost(&before, next, &order[..1], Some(controller));
        } else {
            let board = next.board_mut(owner);
            let pile = if *life { &mut board.life } else { &mut board.deck };
            let mut arranged = order.clone();
            arranged.extend(pile.drain(..).skip(cards.len()));
            let at_bottom: Vec<Card> = bottom.iter().map(|id| by_id(id).unwrap().clone()).collect();
            arranged.extend(at_bottom.iter().cloned());
            *pile = arranged.into();
            next = self.log(next, |_| {
                let pile = if *life { self.rules().life_word.as_str() } else { "deck" };
                Entry {
                    hidden: Some(format!(
                        "{who} looked at the {pile} of {}. From the top: {}{}.",
                        up(owner),
                        if order.is_empty() { "nothing".to_string() } else { self.names_of(&order) },
                        if at_bottom.is_empty() { String::new() } else { format!(". At the bottom: {}", self.names_of(&at_bottom)) }
                    )),
                    hidden_for: Some(player),
                    ..Entry::new(
                        player,
                        "cardsArranged",
                        "ability",
                        format!(
                            "{who} looked at {} {pile} card{} of {} and put {} at the bottom.",
                            ids.len(),
                            if ids.len() == 1 { "" } else { "s" },
                            up(owner),
                            at_bottom.len()
                        ),
                    )
                }
            });
        }
        Ok(self.execute_effect_queue(next, controller, source, ability_id, remaining_effects.clone()))
    }

    fn resolve_select_revealed(&self, state: &GameState, actor: Seat, chosen: Option<Iid>) -> EngineResult {
        let Some(Prompt::SelectFromRevealed { source, ability_id, revealed, eligible: could, picks_left, search, remaining_effects, .. }) = &state.prompt else {
            unreachable!()
        };
        let source = *source;
        if chosen.is_some_and(|id| !could.contains(&id)) {
            return refuse(RuleErrorCode::InvalidPromptResponse, "Chosen card is not eligible for this search effect.");
        }
        let mut next = state.clone();
        next.unseen().sequence += 1;
        next.unseen().prompt = None;
        let board = next.board(actor);
        let picked = revealed.iter().find(|card| Some(card.id) == chosen);
        let others: Vec<Card> = revealed.iter().filter(|card| Some(card.id) != chosen).cloned().collect();
        // Those are still in the trash, and never come to the deck.
        let is_in_trash = |card: &Card| board.trash.contains(card);
        let mut effects = Vec::new();
        if let (Some(picked), Some(search)) = (picked, search) {
            if search.play {
                let zone = if is_in_trash(picked) { TargetZone::Trash } else { TargetZone::DeckTop };
                effects.push(Step::PlayCard {
                    aim: Aim::new(TargetFilter::new(TargetOwner::Me, zone), 0, 1),
                    rested: search.rested,
                    chosen_id: Some(picked.id),
                    then: Vec::new(),
                });
            }
        }
        effects.extend(remaining_effects.iter().cloned());
        let is_played = |card: &Card| effects.iter().any(|e| matches!(e, Step::PlayCard { chosen_id: Some(id), .. } if *id == card.id));
        // A set in Dart, so each card once.
        let mut to_play: Vec<&Card> = Vec::new();
        for card in picked.into_iter().chain(&board.hand).chain(&board.trash) {
            if is_played(card) && !to_play.contains(&card) {
                to_play.push(card);
            }
        }
        let coming = to_play.iter().filter(|card| self.catalog.card(card.card).ctype == CardType::Character).count() as i64;
        let mut taken: Vec<&Text> = Vec::new();
        if search.as_ref().is_some_and(|search| search.filter.different_names) {
            for card in &to_play {
                taken.extend(&self.catalog.card(card.card).names);
            }
        }
        let eligible: Vec<Iid> = others
            .iter()
            .filter(|card| {
                could.contains(&card.id)
                    && !self.catalog.card(card.card).names.iter().any(|name| taken.contains(&name))
                    && search.as_ref().is_none_or(|search| !search.play || self.can_put_into_play(state, actor, card, false, coming))
            })
            .map(|card| card.id)
            .collect();
        let goes_on = picked.is_some() && *picks_left > 1 && !eligible.is_empty();
        let rest: Vec<Card> = if goes_on { Vec::new() } else { others.iter().filter(|card| !is_in_trash(card)).cloned().collect() };
        let to = search.as_ref().map_or(CardDestination::DeckBottom, |search| search.rest);
        let to_hand = search.as_ref().is_none_or(|search| search.to == CardDestination::Hand);
        let into_life = !to_hand && search.as_ref().is_some_and(|search| search.to.is_life());
        // The opponent does not see which one goes face down to Life. They
        // see one for the hand only to know that it fits, so not where
        // every card does.
        let is_secret = picked.is_some()
            && search.as_ref().is_some_and(|search| {
                if into_life {
                    !search.face_up
                } else {
                    to_hand && !search.reveal && search.filter.is_without_limits() && search.filter.card_types.is_empty()
                }
            });
        let picked_in_trash = picked.is_some_and(is_in_trash);
        let rest_count = rest.len();
        let rest_ids: Vec<Iid> = rest.iter().map(|card| card.id).collect();

        let board = next.board_mut(actor);
        if let Some(picked) = picked {
            if to_hand && !picked_in_trash {
                board.hand.push(picked.clone());
                if !is_secret {
                    board.shown_in_hand.push(picked.card);
                }
            }
        }
        match to {
            CardDestination::DeckTop | CardDestination::DeckTopOrBottom => {
                board.deck.splice(0..0, rest);
            }
            CardDestination::DeckBottom => board.deck.extend(rest),
            CardDestination::Trash => board.trash.extend(rest),
            _ => {}
        }
        if let (Some(picked), false) = (picked, to_hand) {
            let search = search.as_ref().expect("a search that does not add to hand");
            put(board, picked.clone(), search.to, search.face_up);
            // The first pick stays above the others.
            let above = (search.max_picks - picks_left) as usize;
            if search.to == CardDestination::LifeTop && above > 0 {
                let first = board.life.remove(0);
                board.life.insert(above, first);
            }
        }
        next = self.log(next, |_| {
            let name = picked.map_or("", |picked| self.catalog.card(picked.card).name_with_id.as_str());
            // Cards that go to the trash have an entry of their own.
            let place = if goes_on {
                String::new()
            } else if search.as_ref().is_some_and(|search| search.look_count.is_none()) {
                "shuffled the deck".to_string()
            } else if rest_count == 0 || to == CardDestination::Trash {
                String::new()
            } else {
                format!(
                    "put {rest_count} card{} {}",
                    if rest_count == 1 { "" } else { "s" },
                    match to {
                        CardDestination::DeckTop => "on top of the deck",
                        CardDestination::DeckBottom => "at the bottom of the deck",
                        _ => "back",
                    }
                )
            };
            let resolved = |card: &str| {
                let took = if picked.is_none() {
                    "took none of them".to_string()
                } else if into_life {
                    format!("added {card} to {}", self.rules().life_word)
                } else if !to_hand {
                    format!("put {card} into {}", self.rules().trash_word)
                } else if is_secret {
                    format!("added {card} to hand")
                } else {
                    format!("revealed {card}{}", if search.as_ref().is_some_and(|search| search.play) { "" } else { " and added it to hand" })
                };
                let joint = if place.is_empty() {
                    ""
                } else if picked.is_none() {
                    " and "
                } else {
                    ", and "
                };
                format!("{} {took}{joint}{place}.", up(actor))
            };
            let mut explained: Vec<Iid> = picked.map(|picked| picked.id).into_iter().collect();
            if to != CardDestination::Trash {
                explained.extend(&rest_ids);
            }
            Entry {
                source: Some(source),
                hidden: is_secret.then(|| resolved(name)),
                hidden_for: Some(actor),
                // Everywhere else, both players see it where it goes.
                revealed: picked.filter(|_| to_hand && !is_secret).map(|picked| picked.card).into_iter().collect(),
                explained,
                ..Entry::new(actor, "searchResolved", "search", resolved(if is_secret { "a card" } else { name }))
            }
        });
        if goes_on {
            next.unseen().prompt = Some(Prompt::SelectFromRevealed {
                player: actor,
                source,
                ability_id: ability_id.clone(),
                revealed: others,
                eligible,
                picks_left: picks_left - 1,
                search: search.clone(),
                remaining_effects: effects,
            });
            return Ok(next);
        }
        if self.is_deck_out(&next, actor) {
            return Ok(self.deck_out(next, actor));
        }
        if search.as_ref().is_some_and(|search| search.look_count.is_none()) {
            let mut rng = Rng { state: next.rng_state };
            rng.shuffle(&mut next.board_mut(actor).deck);
            next.unseen().rng_state = rng.state;
        }
        // The cards that it plays come before the rest finds its place.
        let played = effects.iter().take_while(|e| matches!(e, Step::PlayCard { chosen_id: Some(_), .. })).count();
        if to == CardDestination::DeckTopOrBottom && rest_count > 0 {
            effects.insert(
                played,
                Step::ArrangeCards { count: Some(rest_count as i64), life: false, owner: TargetOwner::Me, stays_on_top: false, at_bottom: false, first_to_deck: false },
            );
        }
        Ok(self.execute_effect_queue(next, actor, source, ability_id, effects))
    }
}

fn must_answer() -> EngineResult {
    refuse(RuleErrorCode::PromptRequired, "You must resolve the active prompt first.")
}

/// The ways to answer `prompt` that the engine offers. Dart's `_arrangements`.
pub(super) fn arrangements(cards: &[Card], to_bottom: bool) -> Vec<Action> {
    let ids: Vec<Iid> = cards.iter().map(|card| card.id).collect();
    let splits = if !to_bottom {
        1
    } else if ids.len() <= 5 {
        1 << ids.len()
    } else {
        2
    };
    let goes_down = |split: usize, i: usize| if ids.len() <= 5 { split & (1 << i) != 0 } else { split == 1 };
    let mut all = Vec::new();
    for split in 0..splits {
        all.push(Action::ArrangeCards {
            top: ids.iter().enumerate().filter(|(i, _)| !goes_down(split, *i)).map(|(_, id)| *id).collect(),
            bottom: ids.iter().enumerate().filter(|(i, _)| goes_down(split, *i)).map(|(_, id)| *id).collect(),
        });
    }
    for id in ids.iter().skip(1) {
        let mut top = vec![*id];
        top.extend(ids.iter().filter(|other| *other != id));
        all.push(Action::ArrangeCards { top, bottom: Vec::new() });
    }
    all
}
