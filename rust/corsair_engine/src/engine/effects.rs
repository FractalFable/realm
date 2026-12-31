//! `engine/effects.dart`: what the steps of an ability do, one after the
//! other, until one of them has to ask a player.

use super::*;

fn seat_of(owner: TargetOwner, controller: Seat) -> Seat {
    if owner == TargetOwner::Me {
        controller
    } else {
        controller.opponent()
    }
}

/// Whether `step` is one of Dart's `CountedEffect` that lets the player do
/// less.
fn is_up_to(step: &Step) -> bool {
    match step {
        Step::Draw { up_to, .. }
        | Step::SetEnergyActive { up_to, .. }
        | Step::RestEnergyCards { up_to, .. }
        | Step::AddEnergy { up_to, .. }
        | Step::AttachRestedEnergy { up_to, .. }
        | Step::TrashTopLife { up_to, .. }
        | Step::RecoverLife { up_to, .. } => *up_to,
        Step::AttachEnergy(step) => step.up_to,
        _ => false,
    }
}

/// Dart's `exactly`: `step` for `count`, no longer for up to that many.
fn exactly(step: &Step, count: i64) -> Step {
    match step {
        Step::SetEnergyActive { .. } => Step::SetEnergyActive { count, up_to: false },
        Step::Draw { owner, .. } => Step::Draw { count, per_trigger_card: false, up_to_hand: None, owner: *owner, per: None, up_to: false },
        Step::RestEnergyCards { owner, .. } => Step::RestEnergyCards { count, owner: *owner, or_more: false, up_to: false },
        Step::AddEnergy { active, owner, .. } => Step::AddEnergy { count, active: *active, owner: *owner, up_to: false },
        Step::AttachRestedEnergy { target, max_targets, all_targets, .. } => {
            Step::AttachRestedEnergy { target: target.clone(), count, max_targets: *max_targets, all_targets: *all_targets, up_to: false }
        }
        Step::AttachEnergy(step) => Step::AttachEnergy(step.exactly(count)),
        Step::TrashTopLife { target_owner, .. } => Step::TrashTopLife { target_owner: *target_owner, count, up_to: false },
        Step::RecoverLife { .. } => Step::RecoverLife { count, up_to: false },
        _ => unreachable!("a step without a count"),
    }
}

pub(super) fn draw(count: i64) -> Step {
    Step::Draw { count, per_trigger_card: false, up_to_hand: None, owner: TargetOwner::Me, per: None, up_to: false }
}

fn move_cards(target: TargetFilter, to: CardDestination, min: i64, max: i64) -> MoveCards {
    MoveCards { aim: Aim::new(target, min, max), to, face_up: false, or_bottom: false, by_opponent: false, by_chance: false, chosen_id: None, from_bottom: false }
}

/// What a step that asks needs to know of the ability that it is part of.
struct Asking<'a> {
    controller: Seat,
    source: Iid,
    ability_id: &'a Text,
    remaining: Vec<Step>,
}

impl Asking<'_> {
    fn option(self, mut next: GameState, options: Vec<(String, Vec<Step>)>, player: Option<Seat>, how_many: bool, target_id: Option<Iid>) -> GameState {
        let (labels, options) = options.into_iter().unzip();
        next.unseen().prompt = Some(Prompt::ChooseOption {
            player: player.unwrap_or(self.controller),
            controller: self.controller,
            source: self.source,
            ability_id: self.ability_id.clone(),
            labels,
            options,
            remaining_effects: self.remaining,
            how_many,
            target_id,
        });
        next
    }

    #[allow(clippy::too_many_arguments)]
    fn targets(self, mut next: GameState, player: Seat, candidates: Vec<Iid>, min: i64, max: i64, effect: Step) -> GameState {
        next.unseen().prompt = Some(Prompt::SelectTargets {
            player,
            controller: self.controller,
            source: self.source,
            ability_id: self.ability_id.clone(),
            candidates,
            min_targets: min,
            max_targets: max,
            pending_effect: effect,
            remaining_effects: self.remaining,
        });
        next
    }
}

impl Engine<'_> {
    /// Does `effects` one after the other, and writes down what each has done.
    pub(super) fn execute_effect_queue(&self, state: GameState, controller: Seat, source: Iid, ability_id: &Text, effects: Vec<Step>) -> GameState {
        let done = self.run_effects(state, controller, source, ability_id, effects);
        self.catch_up(done, Some(controller), Some(source), Some(ability_id), &[], false)
    }

    /// Tells both players which cards `seat` shows them.
    fn log_revealed(&self, state: GameState, seat: Seat, source: Iid, cards: &[Card]) -> GameState {
        self.log(state, |_| Entry {
            source: Some(source),
            revealed: cards.iter().map(|card| card.card).collect(),
            ..Entry::new(
                seat,
                "cardsRevealed",
                "ability",
                format!(
                    "{} revealed {}.",
                    up(seat),
                    cards.iter().map(|card| self.catalog.card(card.card).name_with_id.as_str()).collect::<Vec<_>>().join(", ")
                ),
            )
        })
    }

    fn run_effects(&self, state: GameState, controller: Seat, source: Iid, ability_id: &Text, effects: Vec<Step>) -> GameState {
        let mut next = state;
        macro_rules! resolve {
            ($effects:expr) => {
                return self.execute_effect_queue(next, controller, source, ability_id, $effects)
            };
        }
        for i in 0..effects.len() {
            if next.is_game_over() {
                return next;
            }
            let step = &effects[i];
            next = self.catch_up(next, Some(controller), Some(source), Some(ability_id), &[], false);
            let note = |next: &GameState, why: &str| {
                if self.writes_log {
                    if let Some((_, card)) = self.find_card(next, source) {
                        self.note(next, card.card, ability_id, &format!("{}: {why}", step.to_json()["kind"].as_str().unwrap_or_default()));
                    }
                }
            };
            if self.is_forbidden(&next, controller, source, step) {
                note(&next, "an earlier effect forbids it");
                if starts_to_move(step) {
                    next.unseen().moved = 0;
                }
                continue;
            }
            crate::seen_part!("step", step.to_json());
            let remaining = || effects[i + 1..].to_vec();
            let with_rest = |mut first: Vec<Step>| {
                first.extend(effects[i + 1..].iter().cloned());
                first
            };
            let asking = || Asking { controller, source, ability_id, remaining: remaining() };

            if starts_to_move(step) {
                // Only an amount that is about the step before still needs that.
                let moved = std::mem::take(&mut next.unseen().moved);
                let counted = match step {
                    Step::Draw { count, owner, per: Some(per), .. } => {
                        let times = self.times_of(&next, moved, controller, per, source);
                        Some(Step::Draw { count: count * times, per_trigger_card: false, up_to_hand: None, owner: *owner, per: None, up_to: false })
                    }
                    Step::DrawThenTrash { draw_count, trash_count, per: Some(per) } => {
                        let times = self.times_of(&next, moved, controller, per, source);
                        Some(Step::DrawThenTrash { draw_count: draw_count * times, trash_count: trash_count * times, per: None })
                    }
                    _ => None,
                };
                if let Some(counted) = counted {
                    resolve!(with_rest(vec![counted]));
                }
            }
            if is_up_to(step) {
                if let Some(most) = self.most_of(&next, controller, step).filter(|most| *most > 0) {
                    return self.ask_how_many(asking(), next, step, most);
                }
            }
            match step {
                Step::Draw { count, up_to_hand, owner, .. } => {
                    let seat = seat_of(*owner, controller);
                    let count = match up_to_hand {
                        Some(wanted) => (wanted - next.board(seat).hand.len() as i64).max(0),
                        None => *count,
                    };
                    next = self.draw_cards_of(next, seat, count, true, Some(controller));
                }
                Step::TrashDownTo { count, life, owner } => {
                    let board = next.board(seat_of(*owner, controller));
                    let over = (if *life { board.life.len() } else { board.hand.len() }) as i64 - count;
                    if over < 1 {
                        continue;
                    }
                    let first = if *life {
                        Step::TrashTopLife { target_owner: *owner, count: over, up_to: false }
                    } else {
                        let mut moving = move_cards(TargetFilter::new(*owner, TargetZone::Hand), CardDestination::Trash, over, over);
                        moving.by_opponent = *owner == TargetOwner::Opponent;
                        Step::MoveCards(moving)
                    };
                    resolve!(with_rest(vec![first]));
                }
                Step::AddEnergy { count, active, owner, .. } => {
                    let board = next.board_mut(seat_of(*owner, controller));
                    let added = (*count).min(board.energy_deck);
                    board.energy_deck -= added;
                    if *active {
                        board.active_energy += added;
                    } else {
                        board.rested_energy += added;
                    }
                }
                Step::TrashTopLife { target_owner, count, .. } => {
                    let seat = seat_of(*target_owner, controller);
                    let actual = (*count).min(next.board(seat).life.len() as i64);
                    if actual > 0 {
                        let before = next.clone();
                        let board = next.board_mut(seat);
                        let lost: Vec<Card> = board.life.drain(..actual as usize).collect();
                        board.trash.extend(lost.iter().map(face_down));
                        next.unseen().moved = actual;
                        next = self.react_to_life_lost(&before, next, &lost, Some(controller));
                    }
                }
                Step::RecoverLife { count, .. } => {
                    let board = next.board_mut(controller);
                    let actual = (*count).min(board.deck.len() as i64) as usize;
                    if actual > 0 {
                        let added: Vec<Card> = board.deck.drain(..actual).collect();
                        board.life.splice(0..0, added);
                        if self.is_deck_out(&next, controller) {
                            return self.deck_out(next, controller);
                        }
                    }
                }
                Step::SearchTopDeck(search) => {
                    let board = next.board(controller);
                    let actual = search.look_count.map_or(board.deck.len(), |count| (count.max(0) as usize).min(board.deck.len()));
                    let fits = |card: &Card| next.matches_filter(controller, card, &search.filter, self.catalog, source);
                    let mut revealed: Vec<Card> = board.deck[..actual].to_vec();
                    if search.or_trash {
                        // They stay there until they are taken.
                        revealed.extend(board.trash.iter().filter(|card| fits(card)).cloned());
                    }
                    if revealed.is_empty() {
                        continue;
                    }
                    if search.reveal {
                        next = self.log_revealed(next, controller, source, &revealed);
                    }
                    let fits = |card: &Card| next.matches_filter(controller, card, &search.filter, self.catalog, source);
                    let eligible = revealed
                        .iter()
                        .filter(|card| (!search.play || self.can_put_into_play(&next, controller, card, false, 0)) && fits(card))
                        .map(|card| card.id)
                        .collect();
                    next.board_mut(controller).deck.drain(..actual);
                    next.unseen().prompt = Some(Prompt::SelectFromRevealed {
                        player: controller,
                        source,
                        ability_id: ability_id.clone(),
                        revealed,
                        eligible,
                        picks_left: search.max_picks,
                        search: Some(search.clone()),
                        remaining_effects: remaining(),
                    });
                    return next;
                }
                Step::RevealTopDeck { life: true, filter, effects: then, .. } => {
                    let Some(top) = next.board(controller).life.first().cloned() else { continue };
                    next = self.log_revealed(next, controller, source, std::slice::from_ref(&top));
                    let top = &top;
                    if next.matches_filter(controller, top, filter, self.catalog, source) {
                        let bound = self.with_chosen(&next, then, &[top.id]);
                        resolve!(with_rest(bound));
                    }
                }
                Step::RevealTopDeck { filter, effects: then, to, revealed_id, .. } => {
                    if let Some(revealed) = revealed_id {
                        let board = next.board_mut(controller);
                        if let (Some(at), Some(to)) = (board.deck.iter().position(|card| card.id == *revealed), to) {
                            let card = board.deck.remove(at);
                            put_from(board, card, *to, false, true);
                            if self.is_deck_out(&next, controller) {
                                return self.deck_out(next, controller);
                            }
                        }
                        continue;
                    }
                    let Some(top) = next.board(controller).deck.first().cloned() else { continue };
                    next = self.log_revealed(next, controller, source, std::slice::from_ref(&top));
                    let top = &top;
                    if next.matches_filter(controller, top, filter, self.catalog, source) {
                        let mut bound = self.with_chosen(&next, then, &[top.id]);
                        bound.push(Step::RevealTopDeck { filter: filter.clone(), effects: Vec::new(), to: *to, revealed_id: Some(top.id), life: false });
                        resolve!(with_rest(bound));
                    }
                }
                Step::GuessTopDeck { owner, effects: then, cost } => {
                    let seat = seat_of(*owner, controller);
                    let Some(top) = next.board(seat).deck.first() else { continue };
                    let Some(cost) = cost else {
                        let options = self
                            .catalog
                            .costs()
                            .into_iter()
                            .map(|cost| (format!("Cost {cost}"), vec![Step::GuessTopDeck { owner: *owner, effects: then.clone(), cost: Some(cost) }]))
                            .collect();
                        return asking().option(next, options, None, false, None);
                    };
                    let top = top.clone();
                    next = self.log_revealed(next, seat, source, std::slice::from_ref(&top));
                    if self.catalog.card(top.card).cost == Some(*cost) {
                        resolve!(with_rest(then.clone()));
                    }
                }
                Step::ArrangeCards { at_bottom: true, count: Some(count), owner, .. } => {
                    let seat = seat_of(*owner, controller);
                    let deck = &next.board(seat).deck;
                    let cards = deck[deck.len() - *count as usize..].to_vec();
                    next.unseen().prompt = Some(Prompt::ArrangeCards {
                        player: seat,
                        source,
                        ability_id: ability_id.clone(),
                        owner: seat,
                        life: false,
                        cards,
                        to_bottom: false,
                        at_bottom: true,
                        first_to_deck: false,
                        controller: Some(controller),
                        remaining_effects: remaining(),
                    });
                    return next;
                }
                Step::ArrangeCards { count, life, owner, stays_on_top, first_to_deck, .. } => {
                    let pile = |seat: Seat| if *life { &next.board(seat).life } else { &next.board(seat).deck };
                    if *owner == TargetOwner::Any {
                        let name = if *life { self.rules().life_word.as_str() } else { "Deck" };
                        let of = |owner| vec![Step::ArrangeCards { count: *count, life: *life, owner, stays_on_top: false, at_bottom: false, first_to_deck: false }];
                        let mut options = Vec::new();
                        if !pile(controller).is_empty() {
                            options.push((format!("Your {name}"), of(TargetOwner::Me)));
                        }
                        if !pile(controller.opponent()).is_empty() {
                            options.push((format!("Opponent's {name}"), of(TargetOwner::Opponent)));
                        }
                        if options.is_empty() {
                            continue;
                        }
                        options.push(("None".to_string(), Vec::new()));
                        return asking().option(next, options, None, false, None);
                    }
                    let seat = seat_of(*owner, controller);
                    let cards: Vec<Card> = pile(seat).iter().take(count.map_or(usize::MAX, |count| count.max(0) as usize)).cloned().collect();
                    if cards.is_empty() {
                        continue;
                    }
                    next.unseen().prompt = Some(Prompt::ArrangeCards {
                        player: controller,
                        source,
                        ability_id: ability_id.clone(),
                        owner: seat,
                        life: *life,
                        cards,
                        to_bottom: count.is_some() && !stays_on_top,
                        at_bottom: false,
                        first_to_deck: *first_to_deck,
                        controller: None,
                        remaining_effects: remaining(),
                    });
                    return next;
                }
                Step::KoAll { target } => {
                    let reached: Vec<Iid> = next
                        .find_targets(controller, target, self.catalog, source)
                        .into_iter()
                        .filter(|id| next.find_in_play(*id).is_some_and(|(owner, card)| !next.resists(owner, card, step, controller, self.catalog, source)))
                        .collect();
                    let ko = Step::KoTarget(Aim::new(target.clone(), 0, 1));
                    let removal = self.removal(&next, controller, source, ability_id, &ko, &reached, remaining());
                    if let Some(waiting) = self.offer_instead(&next, removal) {
                        return waiting;
                    }
                    next = self.ko_characters_batch(next, &reached, Some(CardKeyword::Steadfast), Some(controller), false);
                    next.unseen().moved = reached.iter().filter(|id| next.find_in_play(**id).is_none()).count() as i64;
                }
                Step::PlayFromTrash { max_cost, required_trait, required_color } => {
                    if next.board(controller).characters.len() as i64 >= self.rules().max_characters {
                        continue;
                    }
                    let mut filter = TargetFilter::new(TargetOwner::Me, TargetZone::Trash);
                    filter.card_types = vec![CardType::Character];
                    filter.max_cost = Some(*max_cost);
                    filter.required_trait = required_trait.clone();
                    filter.required_color = *required_color;
                    let candidates: Vec<Iid> = next
                        .find_targets(controller, &filter, self.catalog, source)
                        .into_iter()
                        .filter(|id| self.find_card(&next, *id).is_some_and(|(_, card)| next.may_play(controller, &card, self.catalog, false)))
                        .collect();
                    if candidates.is_empty() {
                        continue;
                    }
                    if candidates.len() == 1 && self.rules().takes_only_target {
                        next = self.apply_targeted_effect(next, controller, source, ability_id, step, &candidates);
                        continue;
                    }
                    return asking().targets(next, controller, candidates, 0, 1, step.clone());
                }
                Step::DrawThenTrash { draw_count, trash_count, .. } => {
                    if !self.is_forbidden(&next, controller, source, &draw(*draw_count)) {
                        next = self.draw_cards_of(next, controller, *draw_count, true, Some(controller));
                    }
                    if next.is_game_over() {
                        return next;
                    }
                    let hand: Vec<Iid> = next.board(controller).hand.iter().map(|card| card.id).collect();
                    let actual = (*trash_count).min(hand.len() as i64);
                    if actual <= 0 {
                        continue;
                    }
                    return asking().targets(next, controller, hand, actual, actual, step.clone());
                }
                Step::RestEnergyCards { count, or_more: true, .. } => {
                    let rest = remaining();
                    let mut asking = asking();
                    asking.remaining = Vec::new();
                    let options = (*count..=next.board(controller).active_energy)
                        .map(|n| {
                            let mut steps = vec![Step::RestEnergyCards { count: n, owner: TargetOwner::Me, or_more: false, up_to: false }];
                            steps.extend(with_paid(&rest, n, &[], &[]));
                            (format!("Rest {n} {}", self.rules().energy_word), steps)
                        })
                        .collect();
                    return asking.option(next, options, None, false, None);
                }
                Step::RestEnergyCards { count, owner, .. } => {
                    let board = next.board_mut(seat_of(*owner, controller));
                    let turned = (*count).min(board.active_energy);
                    board.active_energy -= turned;
                    board.rested_energy += turned;
                }
                Step::RestTarget { aim, or_energy: true } => {
                    let cards = self.candidates(&next, controller, step, source).len() as i64;
                    let energy = next.board(seat_of(aim.target.owner, controller)).active_energy;
                    // First how many of them are Energy, and then the cards.
                    let mut options = Vec::new();
                    for n in (aim.min - cards).min(energy).max(0)..=aim.max.min(energy) {
                        let mut steps = Vec::new();
                        if n > 0 {
                            steps.push(Step::RestEnergyCards { count: n, owner: aim.target.owner, or_more: false, up_to: false });
                        }
                        if n < aim.max {
                            steps.push(Step::RestTarget { aim: Aim::new(aim.target.clone(), (aim.min - n).max(0), aim.max - n), or_energy: false });
                        }
                        let amount = if n == 0 { "no".to_string() } else { n.to_string() };
                        options.push((format!("Rest {amount} {}", self.rules().energy_word), steps));
                    }
                    if options.len() == 1 {
                        resolve!(with_rest(options.pop().unwrap().1));
                    }
                    return asking().option(next, options, None, false, None);
                }
                Step::GrantKeyword(grant) if grant.or_energy => {
                    let aim = &grant.aim;
                    let cards = self.candidates(&next, controller, step, source).len() as i64;
                    let energy = next.energy_to_keep(seat_of(aim.target.owner, controller));
                    let keep = |target: TargetFilter, keyword, min, max, count| {
                        Step::GrantKeyword(GrantKeyword {
                            aim: Aim::new(target, min, max),
                            keyword,
                            duration: grant.duration,
                            against: None,
                            attribute: None,
                            count,
                            ability: None,
                            or_energy: false,
                        })
                    };
                    let mut options = Vec::new();
                    for n in (aim.min - cards).min(energy).max(0)..=aim.max.min(energy) {
                        let mut steps = Vec::new();
                        if n > 0 {
                            steps.push(keep(TargetFilter::new(aim.target.owner, TargetZone::Leader), CardKeyword::EnergyStaysRested, 1, 1, Some(n)));
                        }
                        if n < aim.max {
                            steps.push(keep(aim.target.clone(), CardKeyword::StaysRested, (aim.min - n).max(0), aim.max - n, None));
                        }
                        let amount = if n == 0 { "No".to_string() } else { n.to_string() };
                        options.push((format!("{amount} {}", self.rules().energy_word), steps));
                    }
                    if options.len() == 1 {
                        resolve!(with_rest(options.pop().unwrap().1));
                    }
                    return asking().option(next, options, None, false, None);
                }
                Step::ReturnEnergy { owner, down_to_opponent: true, .. } => {
                    let seat = seat_of(*owner, controller);
                    let there = |seat: Seat| next.board(seat).total_energy() - next.board(seat).energy_deck;
                    let amount = (there(seat) - there(seat.opponent())).max(0);
                    resolve!(with_rest(vec![return_energy(amount, *owner)]));
                }
                Step::TrashFaceUpLife => {
                    if !next.board(controller).life.iter().any(|card| card.face_up) {
                        continue;
                    }
                    let before = next.clone();
                    let board = next.board_mut(controller);
                    let (trashed, kept): (Vec<Card>, Vec<Card>) = std::mem::take(&mut board.life).into_iter().partition(|card| card.face_up);
                    board.life = kept.into();
                    board.trash.extend(trashed.iter().map(face_down));
                    next.unseen().moved = trashed.len() as i64;
                    next = self.react_to_life_lost(&before, next, &trashed, Some(controller));
                }
                Step::ReturnEnergy { amount, owner, or_more: true, .. } => {
                    let seat = seat_of(*owner, controller);
                    let board = next.board(seat);
                    let options: Vec<(String, Vec<Step>)> = (*amount..=board.total_energy() - board.energy_deck)
                        .map(|n| {
                            let count = if n == 0 { "no".to_string() } else { n.to_string() };
                            (format!("Return {count} {}", self.rules().energy_word), vec![return_energy(n, *owner)])
                        })
                        .collect();
                    if options.len() > 1 {
                        return asking().option(next, options, Some(seat), false, None);
                    }
                    resolve!(with_rest(vec![return_energy(*amount, *owner)]));
                }
                Step::ReturnEnergy { amount, owner, active_only, returned, detaches, .. } => {
                    let seat = seat_of(*owner, controller);
                    let sources = self.energy_sources(&next, seat, *active_only, *detaches);
                    if *amount <= 0 || sources.is_empty() {
                        if !detaches {
                            next = self.react_to_energy(next, seat, *returned, controller);
                        }
                        continue;
                    }
                    let rest = Step::ReturnEnergy {
                        amount: amount - 1,
                        owner: *owner,
                        active_only: *active_only,
                        or_more: false,
                        returned: returned + 1,
                        down_to_opponent: false,
                        detaches: *detaches,
                    };
                    let board = next.board(seat);
                    let there = if *detaches { self.attached_on(board) } else { board.total_energy() - board.energy_deck };
                    // All of it goes, or it is all the same.
                    if sources.len() == 1 || *amount >= there {
                        next = self.return_energy(next, seat, sources[0], *detaches);
                        resolve!(with_rest(vec![rest]));
                    }
                    let mut asking = asking();
                    asking.remaining.insert(0, rest);
                    return asking.targets(next, seat, sources, 1, 1, step.clone());
                }
                Step::AttachEnergy(attach) if attach.target_id.is_none() => {
                    let reached = |count| self.attach_targets(&next, controller, attach, source, count);
                    let mut targets = reached(if attach.up_to { 1 } else { attach.count });
                    if targets.is_empty() {
                        targets = reached(1);
                    }
                    if targets.is_empty() {
                        continue;
                    }
                    if targets.len() == 1 && (attach.min_targets == 1 || self.rules().takes_only_target || attach.target.chosen_ids.is_some()) {
                        let chosen = Step::AttachEnergy(attach.to(targets[0], None, None, false));
                        if attach.up_to {
                            let most = attach.count.min(self.attachable(&next, attach, targets[0]));
                            return self.ask_how_many(asking(), next, &chosen, most);
                        }
                        resolve!(with_rest(vec![chosen]));
                    }
                    return asking().targets(next, controller, targets, attach.min_targets, 1, step.clone());
                }
                Step::AttachEnergy(attach) => {
                    let target = attach.target_id.unwrap();
                    let count = attach.count;
                    let available = self.attachable(&next, attach, target);
                    // The player could already say none, by choosing no card.
                    if attach.up_to && count.min(available) > 1 {
                        return self.ask_how_many(asking(), next, step, count.min(available));
                    }
                    if available == 0 || count == 0 {
                        if attach.is_rest {
                            next = self.react_to_attached_by(next, target, Some(controller));
                        }
                        continue;
                    }
                    let seat = next.find_in_play(target).expect("the card that gets Energy").0;
                    if attach.from != Some(Countable::AttachedEnergy) {
                        let n = count.min(available);
                        let board = next.board_mut(seat);
                        let rested = match attach.from {
                            Some(Countable::RestedEnergy) => n,
                            Some(Countable::ActiveEnergy) => 0,
                            _ if seat == controller => n.min(board.rested_energy),
                            _ => (n - board.active_energy).max(0),
                        };
                        board.rested_energy -= rested;
                        board.active_energy -= n - rested;
                        next = self.attached(next, controller, seat, target, n);
                        next = self.react_to_attached_by(next, target, Some(controller));
                        continue;
                    }
                    let board = next.board(seat);
                    let givers: Vec<Iid> =
                        std::iter::once(&board.leader).chain(&board.characters).filter(|card| card.attached_energy > 0 && card.id != target).map(|card| card.id).collect();
                    let giver = attach.source_id.or_else(|| (givers.len() == 1 || attach.min_targets == 1 && available <= count).then(|| givers[0]));
                    let Some(giver) = giver else {
                        return asking().targets(next, controller, givers, attach.min_targets, 1, step.clone());
                    };
                    if let Some(card) = next.card_in_play_mut(seat, giver) {
                        card.attached_energy -= 1;
                    }
                    next = self.attached(next, controller, seat, target, 1);
                    resolve!(with_rest(vec![Step::AttachEnergy(attach.to(target, Some(count - 1), None, true))]));
                }
                Step::TurnLife { count, face_up, or_bottom: true, .. } => {
                    let ends = turnable(next.board(controller), *count, *face_up, true);
                    if ends.len() == 1 {
                        next = self.turn_life(next, controller, *count, *face_up, ends[0]);
                    } else if ends.len() > 1 {
                        let options = ends
                            .into_iter()
                            .map(|bottom| {
                                (
                                    format!("{} of {}", if bottom { "Bottom" } else { "Top" }, self.rules().life_word),
                                    vec![Step::TurnLife { face_up: *face_up, count: *count, all: false, or_bottom: false, from_bottom: bottom }],
                                )
                            })
                            .collect();
                        return asking().option(next, options, None, false, None);
                    }
                }
                Step::TurnLife { count, all, face_up, from_bottom, .. } => {
                    let count = if *all { next.board(controller).life.len() as i64 } else { *count };
                    next = self.turn_life(next, controller, count, *face_up, *from_bottom);
                }
                Step::ModifyPower(stat) if stat.per.is_some() && !stat.is_per_target() => {
                    let times = self.times_of(&next, next.moved, controller, stat.per.as_ref().unwrap(), source);
                    if times > 0 {
                        resolve!(with_rest(vec![Step::ModifyPower(stat.counted(times))]));
                    }
                }
                Step::ModifyCost(stat) if stat.per.is_some() => {
                    let times = self.times_of(&next, next.moved, controller, stat.per.as_ref().unwrap(), source);
                    if times > 0 {
                        resolve!(with_rest(vec![Step::ModifyCost(stat.counted(times))]));
                    }
                }
                Step::SetBasePower { aim, duration, same_as: Some(same_as), of_base, power } => {
                    if let Some(power) = next.base_power_of(controller, *power, Some(same_as), *of_base, self.catalog, source) {
                        resolve!(with_rest(vec![Step::SetBasePower { aim: aim.clone(), power, duration: *duration, same_as: None, of_base: false }]));
                    }
                }
                Step::Forbid { what, duration, filter, card_types, from_hand } => next.restrictions.push(Restriction {
                    what: *what,
                    duration: *duration,
                    source_seat: controller,
                    filter: filter.clone(),
                    card_types: card_types.clone(),
                    from_hand: *from_hand,
                }),
                Step::AlsoNamed { .. }
                | Step::AnyNumberInDeck
                | Step::DeckLimit { .. }
                | Step::EnergyDeck { .. }
                | Step::EmptyDeck { .. }
                | Step::FaceUpLife { .. }
                | Step::ModifyCounter { .. } => {}
                Step::DealDamage { owner, count, is_certain } => {
                    let seat = seat_of(*owner, controller);
                    if !is_certain {
                        let damage = self.damage(&next, seat, controller, source, ability_id, Some(step.clone()), remaining());
                        if let Some(waiting) = self.offer_instead(&next, damage) {
                            return waiting;
                        }
                    }
                    let Some(top) = next.board(seat).life.first().cloned() else {
                        let message = format!("{} took damage at 0 {}!", up(seat), self.rules().life_word);
                        return self.finish_match(next, seat.opponent(), EndReason::ZeroLifeDamage, controller, message);
                    };
                    let to = self.hand_from_life(&next, seat, &top);
                    let has_trigger = self.catalog.card(top.card).has_ability_for(AbilityTrigger::LifeTrigger);
                    let before = next.clone();
                    let board = next.board_mut(seat);
                    board.life.remove(0);
                    if !has_trigger {
                        put(board, top.clone(), to, false);
                    }
                    next = self.log(next, |next| {
                        let (life, name) = (&self.rules().life_word, &self.catalog.card(top.card).name_with_id);
                        Entry {
                            source: Some(source),
                            targets: vec![next.board(seat).leader.id],
                            hidden: (has_trigger || to == CardDestination::Hand).then(|| format!("{} took 1 {life}: {name}.", up(seat))),
                            hidden_for: Some(seat),
                            explained: vec![top.id],
                            ..Entry::new(
                                seat,
                                if has_trigger { "lifeTriggerRevealed" } else { "lifeTaken" },
                                "damage",
                                if has_trigger {
                                    format!("{} took 1 {life} and may use its [{}].", up(seat), self.rules().trigger_word)
                                } else {
                                    format!(
                                        "{} took 1 {life} into {}{}.",
                                        up(seat),
                                        self.name_of(to),
                                        if to == CardDestination::Hand { String::new() } else { format!(": {name}") }
                                    )
                                },
                            )
                        }
                    });
                    next = self.react_to_life_lost(&before, next, std::slice::from_ref(&top), Some(controller));
                    let mut more = Vec::new();
                    if *count > 1 {
                        more.push(Step::DealDamage { owner: *owner, count: count - 1, is_certain: true });
                    }
                    more.extend(remaining());
                    if !has_trigger {
                        if to == CardDestination::Hand {
                            next = self.react_to_life_in_hand(next, seat, Some(controller));
                        }
                        next = self.react_to_damage(next, seat, Some(controller));
                        resolve!(more);
                    }
                    // The rest waits until its player has answered.
                    let later = (!more.is_empty()).then(|| self.later(&next, controller, source, ability_id, more, AbilityTrigger::EndOfTurn).as_next());
                    next = self.react_to_damage(next, seat, Some(controller));
                    next.unseen().pending_triggers.splice(0..0, later);
                    next.unseen().prompt = Some(Prompt::LifeTrigger {
                        player: seat,
                        life_card: top,
                        effect_of: Some(controller),
                    });
                    return next;
                }
                Step::RevealHand { owner, count, filter, effects: then } => {
                    let seat = seat_of(*owner, controller);
                    let mut cards = next.board(seat).hand.clone();
                    if let Some(count) = count {
                        let mut rng = Rng { state: next.rng_state };
                        rng.shuffle(&mut cards);
                        next.unseen().rng_state = rng.state;
                        cards.truncate((*count).max(0) as usize);
                    }
                    if cards.is_empty() {
                        continue;
                    }
                    next.board_mut(seat).show(&cards);
                    next = self.log_revealed(next, seat, source, &cards);
                    if filter.as_ref().is_some_and(|filter| cards.iter().any(|card| next.matches_filter(seat, card, filter, self.catalog, source))) {
                        resolve!(with_rest(then.clone()));
                    }
                }
                Step::WinMatch => {
                    let by = self.find_card(&next, source).map_or(String::new(), |(_, card)| format!(" by {}", self.catalog.card(card.card).name_with_id));
                    return self.finish_match(next, controller, EndReason::Effect, controller, format!("{} won the match{by}!", up(controller)));
                }
                Step::ExtraTurn => {
                    // After a turn of the opponent, the next one is the
                    // controller's anyway, so that must not take an extra
                    // turn away.
                    if controller == next.active_player {
                        next.unseen().next_turn_of = Some(controller);
                        next = self.log(next, |_| Entry {
                            source: Some(source),
                            ..Entry::new(controller, "extraTurn", "turn", format!("{} takes another turn after this one.", up(controller)))
                        });
                    }
                }
                Step::PutOff { effects: then, at } => {
                    let trigger = match at {
                        LaterMoment::AtEndOfTurn => AbilityTrigger::EndOfTurn,
                        LaterMoment::AtEndOfBattle => AbilityTrigger::OnBattleEnd,
                        LaterMoment::AtOpponentsMain => AbilityTrigger::YourTurnAura,
                    };
                    let later = self.later(&next, controller, source, ability_id, then.clone(), trigger);
                    match at {
                        LaterMoment::AtEndOfTurn => next.unseen().at_end_of_turn.push(later),
                        LaterMoment::AtOpponentsMain => next.unseen().at_opponents_main.push(later),
                        LaterMoment::AtEndOfBattle => {
                            if let Some(battle) = &mut next.battle {
                                battle.at_end.push(later);
                            }
                        }
                    }
                }
                Step::OpponentDoes { effects: then } => {
                    let trigger = self.trigger_of(&next, source, ability_id);
                    let mut first = vec![self.later(&next, controller.opponent(), source, ability_id, then.clone(), trigger).as_next()];
                    let rest = remaining();
                    if !rest.is_empty() {
                        first.push(self.later(&next, controller, source, ability_id, rest, trigger).as_next());
                    }
                    next.unseen().pending_triggers.splice(0..0, first);
                    return next;
                }
                Step::ChooseOne { options, by_opponent } => {
                    // A map in Dart: a label that comes again replaces what the first one does.
                    let mut choices: Vec<(String, Vec<Step>)> = Vec::new();
                    for option in options {
                        match choices.iter_mut().find(|(label, _)| *label == option.label) {
                            Some(choice) => choice.1 = option.effects.clone(),
                            None => choices.push((option.label.clone(), option.effects.clone())),
                        }
                    }
                    let player = if *by_opponent { controller.opponent() } else { controller };
                    return asking().option(next, choices, Some(player), false, None);
                }
                Step::MayDo { effects: then, if_done, otherwise, by_opponent } => {
                    let strict = !if_done.is_empty() || !otherwise.is_empty();
                    let can = |step: &Step| self.can_do(&next, controller, source, step, strict);
                    if if strict { !then.iter().all(can) } else { !then.iter().any(can) } {
                        resolve!(with_rest(otherwise.clone()));
                    }
                    let mut yes = then.clone();
                    yes.extend(if_done.iter().cloned());
                    let player = if *by_opponent { controller.opponent() } else { controller };
                    return asking().option(next, vec![("Yes".to_string(), yes), ("No".to_string(), otherwise.clone())], Some(player), false, None);
                }
                Step::MoveCards(moving) if moving.from_pile() || moving.chosen_id.is_some() => {
                    let owner = match moving.chosen_id {
                        Some(chosen) => self.where_chosen(&next, &moving.aim.target, chosen),
                        None => Some(seat_of(moving.aim.target.owner, controller)),
                    };
                    let Some(owner) = owner else { continue };
                    let board = next.board(owner);
                    let life = &self.rules().life_word;
                    let one = |label: String, step: MoveCards| (label, vec![Step::MoveCards(step)]);
                    if moving.from_pile() {
                        let is_life = moving.aim.target.zone == TargetZone::Life;
                        let pile = if is_life { &board.life } else { &board.deck };
                        if pile.is_empty() {
                            continue;
                        }
                        if moving.aim.min == 0 {
                            return asking().option(next, vec![one("Yes".into(), moving.agreed()), ("No".into(), Vec::new())], None, false, None);
                        }
                        if moving.or_bottom && pile.len() as i64 > moving.aim.max {
                            let name = if is_life { life.as_str() } else { "the Deck" };
                            let options = vec![one(format!("Top of {name}"), moving.taken_from(false)), one(format!("Bottom of {name}"), moving.taken_from(true))];
                            return asking().option(next, options, None, false, None);
                        }
                    }
                    if let Some((top, bottom)) = moving.to.ends() {
                        if (if moving.to.is_life() { &board.life } else { &board.deck }).is_empty() {
                            resolve!(with_rest(vec![Step::MoveCards(moving.placed_at(top))]));
                        }
                        let name = if moving.to.is_life() { life.as_str() } else { "the Deck" };
                        let options = vec![one(format!("Top of {name}"), moving.placed_at(top)), one(format!("Bottom of {name}"), moving.placed_at(bottom))];
                        let player = if moving.by_opponent { controller.opponent() } else { controller };
                        return asking().option(next, options, Some(player), false, moving.chosen_id);
                    }
                    let Some(chosen) = moving.chosen_id else {
                        next = self.move_pile(next, controller, owner, moving);
                        if self.is_deck_out(&next, owner) {
                            return self.deck_out(next, owner);
                        }
                        continue;
                    };
                    let removal = self.removal(&next, controller, source, ability_id, step, &[chosen], remaining());
                    if let Some(waiting) = self.offer_instead(&next, removal) {
                        return waiting;
                    }
                    next = self.apply_targeted_effect(next, controller, source, ability_id, step, &[chosen]);
                }
                Step::SetEnergyActive { count, .. } => {
                    let board = next.board_mut(controller);
                    let turned = (*count).min(board.rested_energy);
                    board.active_energy += turned;
                    board.rested_energy -= turned;
                }
                Step::Conditional { conditions, effects: then, otherwise } => {
                    let holds = next.conditions_met(controller, conditions, self.catalog, source);
                    resolve!(with_rest(if holds { then.clone() } else { otherwise.clone() }));
                }
                Step::UseAbility { trigger } => {
                    let Some((_, card)) = self.find_card(&next, source) else { continue };
                    let triggers = self.collect_card_triggers(&next, controller, &card, *trigger, None);
                    next = enqueue(next, triggers);
                }
                Step::PlayCard { aim, rested, chosen_id: Some(chosen), .. } => {
                    let Some(card) = self.find_to_play(&next, controller, &aim.target, *chosen) else { continue };
                    let from = self.origin_of(&next, controller, &card, &aim.target, source, Some(ability_id));
                    if !self.can_put_into_play(&next, controller, &card, from == TargetZone::Hand, 0) {
                        continue;
                    }
                    let characters = &next.board(controller).characters;
                    if self.catalog.card(card.card).ctype == CardType::Character && characters.len() as i64 >= self.rules().max_characters {
                        let candidates = characters.iter().map(|card| card.id).collect();
                        let mut asking = asking();
                        asking.remaining.insert(0, step.clone());
                        return asking.targets(next, controller, candidates, 1, 1, step.clone());
                    }
                    let character_of = self.character_behind(&next, source, ability_id);
                    next = self.play_without_cost(next, controller, &card, *rested, from, character_of);
                }
                Step::AttachRestedEnergy { target, count, max_targets, all_targets, up_to } => {
                    let rested = next.board(controller).rested_energy;
                    if rested <= 0 {
                        continue;
                    }
                    let candidates = next.find_targets(controller, target, self.catalog, source);
                    if candidates.is_empty() {
                        continue;
                    }
                    // The last one may get less than the others.
                    let reachable = if *up_to { rested } else { (rested + count - 1) / count };
                    let wanted = if *all_targets { candidates.len() as i64 } else { (*max_targets).min(candidates.len() as i64) };
                    let is_settled = candidates.len() == 1 && self.rules().takes_only_target
                        || (*all_targets || target.chosen_ids.is_some()) && wanted == candidates.len() as i64 && (wanted == 1 || rested >= count * wanted);
                    if is_settled && *up_to && candidates.len() == 1 {
                        let chosen = Step::AttachEnergy(AttachEnergy {
                            target: target.clone(),
                            count: *count,
                            from: Some(Countable::RestedEnergy),
                            owner: TargetOwner::Me,
                            min_targets: 0,
                            target_id: Some(candidates[0]),
                            source_id: None,
                            is_rest: false,
                            up_to: true,
                        });
                        return self.ask_how_many(asking(), next, &chosen, (*count).min(rested));
                    }
                    // With "up to", a card gets none if the player leaves it out.
                    if is_settled && !up_to {
                        next = self.apply_targeted_effect(next, controller, source, ability_id, step, &candidates);
                        continue;
                    }
                    return asking().targets(next, controller, candidates, 0, wanted.min(reachable), step.clone());
                }
                _ => {
                    let aim = step.targeted().expect("a step with targets");
                    let (max_targets, min_targets) = (aim.max, aim.min);
                    let is_chosen = aim.target.chosen_ids.is_some();
                    let mut candidates = self.candidates(&next, controller, step, source);
                    if let Step::PlayCard { aim, .. } = step {
                        candidates = self.playable(&next, controller, &candidates, &aim.target, source, Some(ability_id));
                    }
                    if candidates.is_empty() {
                        note(&next, "no card fits");
                        if matches!(step, Step::PayOrMore { .. }) {
                            resolve!(with_paid(&remaining(), 0, &[], &[]));
                        }
                        continue;
                    }
                    let mut by_chance = None;
                    if matches!(step, Step::MoveCards(moving) if moving.by_chance) {
                        let mut shuffled = candidates.clone();
                        let mut rng = Rng { state: next.rng_state };
                        rng.shuffle(&mut shuffled);
                        next.unseen().rng_state = rng.state;
                        shuffled.truncate(max_targets.max(0) as usize);
                        by_chance = Some(shuffled);
                    }
                    let is_by_chance = by_chance.is_some();
                    let reached = by_chance.or_else(|| self.without_choice(step, &candidates).then(|| candidates.clone()));
                    let Some(reached) = reached else {
                        let player = if matches!(step, Step::MoveCards(moving) if moving.by_opponent) { controller.opponent() } else { controller };
                        let min = min_targets.min(candidates.len() as i64);
                        return asking().targets(next, player, candidates, min, max_targets, step.clone());
                    };
                    match step {
                        Step::PlayCard { aim, rested, then, .. } => {
                            let mut steps = Vec::new();
                            for id in &reached {
                                steps.push(Step::PlayCard { aim: Aim::new(aim.target.clone(), 0, 1), rested: *rested, chosen_id: Some(*id), then: Vec::new() });
                                steps.extend(self.with_chosen(&next, then, &[*id]));
                            }
                            resolve!(with_rest(steps));
                        }
                        Step::MoveCards(moving) if moving.to.ends().is_some() => resolve!(with_rest(moving.each_of(&reached))),
                        Step::SwapBasePower { first, second, duration, first_id: None } => {
                            let steps = reached
                                .iter()
                                .take(1)
                                .map(|id| Step::SwapBasePower { first: first.clone(), second: second.clone(), duration: *duration, first_id: Some(*id) })
                                .collect();
                            resolve!(with_rest(steps));
                        }
                        Step::WithTarget { effects: then, .. } => {
                            let bound = self.with_chosen(&next, then, &reached);
                            resolve!(with_rest(bound));
                        }
                        Step::PayOrMore { cost, .. } => {
                            let mut steps = vec![cost.paid_with(&reached)];
                            steps.extend(self.with_paid(&next, &remaining(), &reached));
                            resolve!(steps);
                        }
                        _ => {}
                    }
                    let removal = self.removal(&next, controller, source, ability_id, step, &reached, remaining());
                    if let Some(waiting) = self.offer_instead(&next, removal) {
                        return waiting;
                    }
                    next = self.apply_targeted_effect(next, controller, source, ability_id, step, &reached);
                    // Nobody has picked them one after the other.
                    if !is_by_chance && !is_chosen {
                        let order = self.to_order(&next, controller, step, &reached);
                        if !order.is_empty() {
                            resolve!(with_rest(order));
                        }
                    }
                }
            }
        }
        next
    }

    fn ask_how_many(&self, asking: Asking, next: GameState, step: &Step, most: i64) -> GameState {
        let mut options: Vec<(String, Vec<Step>)> = (1..=most).rev().map(|n| (self.amount_of(step, n), vec![exactly(step, n)])).collect();
        options.push((self.amount_of(step, 0), Vec::new()));
        let target_id = match step {
            Step::AttachEnergy(step) => step.target_id,
            _ => None,
        };
        asking.option(next, options, None, true, target_id)
    }

    pub(super) fn apply_targeted_effect(&self, state: GameState, controller: Seat, source: Iid, ability_id: &Text, effect: &Step, target_ids: &[Iid]) -> GameState {
        let before = state.clone();
        let mut next = self.apply_to(state, controller, source, ability_id, effect, target_ids);
        if matches!(effect, Step::MoveCards(_) | Step::KoTarget(_) | Step::BounceToHand(_) | Step::BottomDeck(_) | Step::ReturnFromTrash(_)) {
            next.unseen().moved = before.moved + target_ids.iter().filter(|id| before.find_in_play(**id).is_none() || next.find_in_play(**id).is_none()).count() as i64;
        }
        if matches!(effect, Step::KoTarget(_)) {
            return next;
        }
        // Making room is a rule, not what the effect does.
        let effect_of = if matches!(effect, Step::PlayCard { .. }) { None } else { Some(controller) };
        self.react_to_leaving(&before, next, effect_of)
    }

    fn apply_to(&self, state: GameState, controller: Seat, source: Iid, ability_id: &Text, effect: &Step, target_ids: &[Iid]) -> GameState {
        let trashed = |before: &GameState, next: GameState| {
            if **ability_id == *ID_OF_RULES {
                next
            } else {
                self.react_to_hand_trashed(before, next, target_ids, source, controller)
            }
        };
        match effect {
            Step::KoTarget(aim) => {
                // Nothing saves a card that pays a cost.
                let saved_by = if aim.target.only_ids.is_none() { Some(CardKeyword::Steadfast) } else { None };
                return self.ko_characters_batch(state, target_ids, saved_by, Some(controller), false);
            }
            Step::ReturnFromTrash(_) => return self.return_cards_from_trash_to_hand(state, target_ids),
            Step::PlayFromTrash { .. } => {
                let character_of = self.character_behind(&state, source, ability_id);
                return self.play_characters_from_trash(state, controller, target_ids, character_of);
            }
            Step::DrawThenTrash { .. } => {
                let before = state.clone();
                return trashed(&before, self.trash_cards_from_hand(state, controller, target_ids));
            }
            Step::ReturnEnergy { owner, detaches, .. } => {
                return target_ids.iter().fold(state, |next, id| self.return_energy(next, seat_of(*owner, controller), *id, *detaches));
            }
            Step::RevealFromHand(_) => {
                let cards: Vec<Card> = target_ids.iter().filter_map(|id| self.find_card(&state, *id)).map(|(_, card)| card).collect();
                let hand = &state.board(controller).hand;
                let shown: Vec<Card> = cards.iter().filter(|card| hand.contains(card)).cloned().collect();
                let mut state = state;
                state.board_mut(controller).show(&shown);
                return self.log_revealed(state, controller, source, &cards);
            }
            Step::UseLifeTrigger { .. } => return target_ids.iter().fold(state, |next, id| self.use_life_trigger(next, *id)),
            Step::MoveCards(moving) => {
                if moving.to != CardDestination::Trash {
                    return self.move_cards(state, target_ids, moving.to, moving.face_up);
                }
                let before = state.clone();
                return trashed(&before, self.move_cards(state, target_ids, moving.to, moving.face_up));
            }
            Step::RedirectAttack { .. } => {
                let mut next = state;
                if let (Some(battle), Some(target)) = (&mut next.battle, target_ids.first()) {
                    // Counters were played for the card that was attacked
                    // before.
                    battle.target = *target;
                    battle.counter_power_bonus = 0;
                    let target = *target;
                    return self.log(next, |next| Entry {
                        source: Some(source),
                        targets: target_ids.to_vec(),
                        ..Entry::new(
                            controller,
                            "attackRedirected",
                            "attack",
                            format!(
                                "{} turned the attack to {}.",
                                up(controller),
                                self.catalog.card(next.find_in_play(target).expect("the new target").1.card).name_with_id
                            ),
                        )
                    });
                }
                return next;
            }
            Step::ActivateEvent { .. } => return target_ids.iter().fold(state, |next, id| self.use_event(next, controller, *id)),
            // What was chosen makes room for the card.
            Step::PlayCard { .. } => return target_ids.iter().fold(state, |next, id| self.remove_character_to_trash(next, controller, *id)),
            _ => {}
        }
        let mut next = state;
        for target in target_ids {
            let target = *target;
            let Some((owner, found)) = next.find_in_play(target) else { continue };
            let modifier = |delta, duration, is_base| StatModifier { target, delta, duration, source_seat: controller, is_base };
            match effect {
                Step::SwapBasePower { first_id, duration, .. } => {
                    let first = first_id.and_then(|id| next.find_in_play(id)).and_then(|(_, card)| next.base_power(card, self.catalog));
                    if let (Some(one), Some(two)) = (first, next.base_power(found, self.catalog)) {
                        next.power_modifiers.push(StatModifier { target: first_id.unwrap(), ..modifier(two, *duration, true) });
                        next.power_modifiers.push(modifier(one, *duration, true));
                    }
                }
                Step::ModifyPower(stat) => {
                    let power = next.effective_power(owner, found, self.catalog);
                    let delta = if stat.is_per_target() { stat.delta * (found.attached_energy / stat.per.as_ref().unwrap().every) } else { stat.delta };
                    next.power_modifiers.push(modifier(stat.value.map_or(delta, |value| value - power), stat.duration, false));
                }
                Step::SetBasePower { power, duration, .. } => next.power_modifiers.push(modifier(*power, *duration, true)),
                Step::ModifyCost(stat) => {
                    let cost = next.unlimited_cost(found, self.catalog);
                    next.cost_modifiers.push(modifier(stat.value.map_or(stat.delta, |value| value - cost), stat.duration, false));
                }
                Step::GrantKeyword(grant) => {
                    // Only what is rested now can stay so.
                    let count = if grant.keyword == CardKeyword::EnergyStaysRested {
                        Some(grant.count.unwrap_or(0).min(next.energy_to_keep(owner)))
                    } else {
                        grant.count
                    };
                    if count == Some(0) {
                        continue;
                    }
                    let from: Option<Text> = match &grant.ability {
                        Some(_) => self.find_card(&next, source).map(|(_, card)| self.catalog.card(card.card).id.clone()),
                        None => None,
                    };
                    let ability = grant.ability.as_ref().map(|ability| match &from {
                        Some(from) => Rc::new(ability.given_by(from)),
                        None => Rc::new((**ability).clone()),
                    });
                    next.keyword_modifiers.push(KeywordModifier {
                        target,
                        keyword: grant.keyword,
                        duration: grant.duration,
                        source_seat: controller,
                        against: grant.against.clone(),
                        attribute: grant.attribute,
                        count,
                        ability,
                        ability_card_id: from,
                    });
                }
                Step::BounceToHand(_) => next = self.move_character_to_zone(next, owner, target, false),
                Step::BottomDeck(_) => next = self.move_character_to_zone(next, owner, target, true),
                Step::RestTarget { .. } => {
                    let character_of = self.character_behind(&next, source, ability_id);
                    next = self.rest(next, owner, target, Some(controller), character_of);
                }
                Step::SetActive(_) => {
                    if let Some(card) = next.card_in_play_mut(owner, target) {
                        card.rested = false;
                    }
                }
                Step::AttachRestedEnergy { count, .. } => {
                    let actual = (*count).min(next.board(controller).rested_energy);
                    if actual > 0 && owner == controller {
                        next.board_mut(controller).rested_energy -= actual;
                        if let Some(card) = next.card_in_play_mut(controller, target) {
                            card.attached_energy += actual;
                        }
                        next = self.react_to_attached_by(next, target, Some(controller));
                    }
                }
                _ => {}
            }
        }
        next
    }

    /// A trigger for steps that happen later, whatever becomes of their card.
    fn later(&self, state: &GameState, controller: Seat, source: Iid, ability_id: &Text, effects: Vec<Step>, trigger: AbilityTrigger) -> PendingTrigger {
        PendingTrigger {
            controller,
            source,
            source_card: self.card_id_of(state, source),
            ability_id: ability_id.clone(),
            trigger,
            effects,
            costs: Vec::new(),
            conditions: Vec::new(),
            energy_required: 0,
            once_per_turn: false,
            optional: false,
            saves: None,
            saves_too: Vec::new(),
            delayed: true,
            is_next: false,
        }
    }

    fn card_id_of(&self, state: &GameState, id: Iid) -> CardId {
        for board in &state.boards {
            if let Some(card) = board.in_play().chain(&board.trash).chain(&board.hand).chain(&board.life).chain(&board.deck).find(|card| card.id == id) {
                return card.card;
            }
        }
        state.board(state.active_player).leader.card
    }

    fn trigger_of(&self, state: &GameState, source: Iid, ability_id: &Text) -> AbilityTrigger {
        let card = self.catalog.card(self.card_id_of(state, source));
        card.abilities.iter().find(|ability| ability.id == *ability_id).map_or(AbilityTrigger::EndOfTurn, |ability| ability.trigger)
    }

    pub(super) fn is_forbidden(&self, state: &GameState, controller: Seat, source: Iid, step: &Step) -> bool {
        if state.restrictions.is_empty() {
            return false;
        }
        let what = match step {
            Step::Draw { owner: TargetOwner::Me, .. } => Forbidden::Draw,
            Step::SetEnergyActive { .. } => Forbidden::SetEnergyActive,
            Step::MoveCards(moving)
                if moving.aim.target.zone == TargetZone::Life && moving.aim.target.owner == TargetOwner::Me && moving.to == CardDestination::Hand =>
            {
                Forbidden::LifeToHand
            }
            _ => return false,
        };
        state.forbids_effect(controller, what, self.type_of(state, source))
    }

    fn type_of(&self, state: &GameState, id: Iid) -> Option<CardType> {
        for board in &state.boards {
            if let Some(card) = board.in_play().chain(&board.trash).chain(&board.hand).chain(&board.life).chain(&board.deck).find(|card| card.id == id) {
                return Some(self.catalog.card(card.card).ctype);
            }
        }
        None
    }

    /// What a choice of how many is called. Dart's `_amountOf`.
    fn amount_of(&self, step: &Step, n: i64) -> String {
        let count = if n == 0 { "no".to_string() } else { n.to_string() };
        let (energy, life) = (&self.rules().energy_word, &self.rules().life_word);
        let cards = format!("{count} card{}", if n == 1 { "" } else { "s" });
        match step {
            Step::AddEnergy { .. } => format!("Add {count} {energy}"),
            Step::SetEnergyActive { .. } => format!("Set {count} {energy} active"),
            Step::RestEnergyCards { .. } => format!("Rest {count} {energy}"),
            Step::AttachEnergy(_) | Step::AttachRestedEnergy { .. } => format!("Attach {count} {energy}"),
            Step::TrashTopLife { .. } => format!("Trash {count} {life}"),
            Step::RecoverLife { .. } => format!("Add {cards} to {life}"),
            Step::Draw { .. } => format!("Draw {cards}"),
            _ => unreachable!("a step without a count"),
        }
    }

    /// How often `per` counts. `moved` is what the step before has moved.
    fn times_of(&self, state: &GameState, moved: i64, controller: Seat, per: &Per, source: Iid) -> i64 {
        if per.known == Some(Known::Moved) {
            moved / per.every
        } else {
            state.times_of(controller, per, self.catalog, source)
        }
    }

    /// Whether `step` would do something, or with `fully` all that it says.
    fn can_do(&self, state: &GameState, controller: Seat, source: Iid, step: &Step, fully: bool) -> bool {
        let own = state.board(controller);
        let enough = |there: i64, wanted: i64| there >= if fully { wanted.max(1) } else { 1 };
        let of = |owner: TargetOwner| state.board(seat_of(owner, controller));
        let there = |board: &Board| board.total_energy() - board.energy_deck;
        if self.is_forbidden(state, controller, source, step) {
            return false;
        }
        let per = match step {
            Step::ModifyPower(stat) | Step::ModifyCost(stat) => stat.per.as_ref(),
            Step::Draw { per, .. } | Step::DrawThenTrash { per, .. } => per.as_ref(),
            _ => None,
        };
        if per.is_some_and(|per| state.times_of(controller, per, self.catalog, source) == 0) {
            return false;
        }
        if let Step::SetBasePower { power, same_as: Some(same_as), of_base, .. } = step {
            if state.base_power_of(controller, *power, Some(same_as), *of_base, self.catalog, source).is_none() {
                return false;
            }
        }
        if let Step::MoveCards(moving) = step {
            if moving.from_pile() {
                let board = of(moving.aim.target.owner);
                let pile = if moving.aim.target.zone == TargetZone::Life { &board.life } else { &board.deck };
                return enough(pile.len() as i64, moving.aim.max);
            }
        }
        if let Some(aim) = step.targeted() {
            let ids = self.candidates(state, controller, step, source);
            let count = match step {
                Step::PlayCard { aim, .. } => self.playable(state, controller, &ids, &aim.target, source, None).len() as i64,
                Step::GrantKeyword(grant) if grant.or_energy => ids.len() as i64 + state.energy_to_keep(seat_of(aim.target.owner, controller)),
                Step::RestTarget { or_energy: true, .. } => ids.len() as i64 + of(aim.target.owner).active_energy,
                _ => ids.len() as i64,
            };
            return enough(count, aim.min);
        }
        match step {
            Step::RestEnergyCards { count, owner, .. } => enough(of(*owner).active_energy, *count),
            Step::DrawThenTrash { draw_count, trash_count, .. } => {
                let drawn = if self.is_forbidden(state, controller, source, &draw(*draw_count)) { 0 } else { *draw_count };
                enough(own.hand.len() as i64 + drawn, *trash_count)
            }
            Step::TrashFaceUpLife => own.life.iter().any(|card| card.face_up),
            Step::ReturnEnergy { down_to_opponent: true, owner, .. } => {
                (there(own) - there(state.board(controller.opponent()))) * (if *owner == TargetOwner::Me { 1 } else { -1 }) > 0
            }
            Step::ReturnEnergy { amount, owner, active_only, .. } => {
                let board = of(*owner);
                enough(if *active_only { board.active_energy } else { there(board) }, *amount)
            }
            Step::Draw { owner: TargetOwner::Opponent, count, .. } => enough(state.board(controller.opponent()).deck.len() as i64, *count),
            Step::Draw { count, up_to_hand, .. } => {
                let count = match up_to_hand {
                    Some(wanted) => (wanted - own.hand.len() as i64).max(0),
                    None => *count,
                };
                count != 0 && enough(own.deck.len() as i64, count)
            }
            Step::TrashDownTo { count, life, owner } => {
                let board = of(*owner);
                (if *life { board.life.len() } else { board.hand.len() }) as i64 > *count
            }
            Step::RecoverLife { count, .. } => enough(own.deck.len() as i64, *count),
            Step::AttachEnergy(attach) => !self.attach_targets(state, controller, attach, source, if fully { attach.count } else { 1 }).is_empty(),
            Step::TurnLife { count, face_up, or_bottom: true, .. } => !turnable(own, *count, *face_up, true).is_empty(),
            Step::TurnLife { count, all, face_up, .. } => {
                let count = if *all { own.life.len() as i64 } else { *count };
                enough(own.life.iter().take(count.max(0) as usize).filter(|card| card.face_up != *face_up).count() as i64, count)
            }
            Step::RevealTopDeck { life: true, .. } => !own.life.is_empty(),
            Step::SearchTopDeck(search) if search.or_trash => !own.deck.is_empty() || !own.trash.is_empty(),
            Step::RevealTopDeck { .. } | Step::SearchTopDeck(_) | Step::ArrangeCards { life: false, owner: TargetOwner::Me, .. } => !own.deck.is_empty(),
            Step::ArrangeCards { life: false, .. } => !state.board(controller.opponent()).deck.is_empty(),
            Step::RevealHand { owner, .. } => !of(*owner).hand.is_empty(),
            Step::ArrangeCards { owner, .. } => {
                *owner != TargetOwner::Opponent && !own.life.is_empty() || *owner != TargetOwner::Me && !state.board(controller.opponent()).life.is_empty()
            }
            _ => true,
        }
    }

    fn use_life_trigger(&self, state: GameState, id: Iid) -> GameState {
        let Some((seat, card)) = self.find_card(&state, id) else { return state };
        let mut state = state;
        if state.board(seat).hand.contains(&card) {
            state.board_mut(seat).show(std::slice::from_ref(&card));
        }
        let state = self.log(state, |_| Entry {
            revealed: vec![card.card],
            ..Entry::new(
                seat,
                "lifeTriggerActivated",
                "ability",
                format!("{} showed {} and used its [{}].", up(seat), self.catalog.card(card.card).name_with_id, self.rules().trigger_word),
            )
        });
        let mut triggers: Vec<PendingTrigger> =
            self.collect_card_triggers(&state, seat, &card, AbilityTrigger::LifeTrigger, None).iter().map(|trigger| trigger.from_hand().as_next()).collect();
        // As if it lay where such a card is otherwise.
        let seen = self.catalog.uses_trigger(AbilityTrigger::OnLifeTriggerUsed).then(|| self.move_cards(state.clone(), &[id], CardDestination::Trash, false));
        let mut next = state;
        triggers.append(&mut next.unseen().pending_triggers);
        next.unseen().pending_triggers = triggers.into();
        match seen {
            Some(seen) => self.react(next, AbilityTrigger::OnLifeTriggerUsed, &Happening::new(&seen, vec![id])),
            None => next,
        }
    }

    fn use_event(&self, state: GameState, controller: Seat, id: Iid) -> GameState {
        let board = state.board(controller);
        let Some(card) = board.hand.iter().chain(&board.trash).find(|card| card.id == id).cloned() else { return state };
        let from = if board.hand.contains(&card) { TargetZone::Hand } else { TargetZone::Trash };
        let mut next = state;
        take(&mut next, controller, &card);
        put(next.board_mut(controller), card.clone(), CardDestination::Trash, false);
        next = self.log(next, |_| Entry {
            source: Some(id),
            explained: vec![card.id],
            ..Entry::new(controller, "cardPlayed", "play", format!("{} used {}.", up(controller), self.catalog.card(card.card).name_with_id))
        });
        next = as_new_card(next, &card);
        self.react_to_play(next, controller, &card, from, None, None)
    }
}

fn return_energy(amount: i64, owner: TargetOwner) -> Step {
    Step::ReturnEnergy { amount, owner, active_only: false, or_more: false, returned: 0, down_to_opponent: false, detaches: false }
}
