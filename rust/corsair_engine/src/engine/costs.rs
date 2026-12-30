//! `engine/costs.dart`: whether the cost of an ability can be paid, and what
//! paying it does.

use super::*;

fn cannot(code: RuleErrorCode, message: &str) -> Option<RuleError> {
    Some(RuleError { code, message: message.into() })
}

fn count_with(count: i64, all: bool, life: usize) -> i64 {
    if all {
        (life as i64).max(1)
    } else {
        count
    }
}

impl Engine<'_> {
    pub(super) fn can_pay_costs(&self, state: &GameState, actor: Seat, source: &Card, costs: &[Cost], saves: Option<Iid>) -> Option<RuleError> {
        use RuleErrorCode::*;
        let board = state.board(actor);
        let (mut needed_active, mut needed_any, mut attached, mut needed_hand, mut needed_life) = (0, 0, 0, 0, 0);
        for cost in costs {
            let step = match cost {
                Cost::TakeLife { .. } => Some(Step::MoveCards(from_own_life(1, CardDestination::Hand, false))),
                Cost::Cards(cost) => Some(cost.step()),
                _ => None,
            };
            if step.as_ref().is_some_and(|step| self.is_forbidden(state, actor, source.id, step)) {
                return cannot(AbilityUnavailable, "Effects cannot add Life cards to the hand now.");
            }
            match cost {
                Cost::RestEnergy { amount, .. } => needed_active += amount,
                Cost::RestSelf => {
                    if source.rested {
                        return cannot(AbilityUnavailable, "Card is already rested.");
                    }
                    if state.has_keyword(source, CardKeyword::CannotBeRested, self.catalog) {
                        return cannot(AbilityUnavailable, "An effect keeps this card from being rested.");
                    }
                }
                Cost::TrashFromHand { count, filter, .. } => {
                    needed_hand += count;
                    if filter.as_ref().is_some_and(|filter| (state.find_targets(actor, filter, self.catalog, source.id).len() as i64) < *count) {
                        return cannot(AbilityUnavailable, "No matching card in hand to pay ability cost.");
                    }
                }
                Cost::ReturnEnergy { amount, detaches: true, .. } => {
                    if self.attached_on(board) < *amount {
                        return cannot(InsufficientEnergy, "Not enough Energy on cards to pay ability cost.");
                    }
                }
                Cost::ReturnEnergy { amount, active_only: true, .. } => needed_active += amount,
                Cost::ReturnEnergy { amount, .. } => {
                    needed_any += amount;
                    if cost.energy_is_chosen() {
                        attached = self.attached_on(board);
                    }
                }
                Cost::Cards(cards) => {
                    let step = step.as_ref().unwrap();
                    if let Step::MoveCards(moving) = step {
                        if moving.from_pile() {
                            let there = if moving.aim.target.zone == TargetZone::Life { board.life.len() } else { board.deck.len() };
                            if (there as i64) < cards.count {
                                return cannot(AbilityUnavailable, "Not enough cards on the pile to pay ability cost.");
                            }
                            continue;
                        }
                    }
                    let payable = self.payable(state, actor, source, costs, step, saves).len() as i64;
                    if cards.or_energy && payable < cards.count {
                        needed_active += cards.count - payable;
                    } else if payable < cards.count {
                        return cannot(AbilityUnavailable, "Not enough matching cards to pay ability cost.");
                    }
                }
                Cost::TrashSelf => {
                    if Some(source.id) == saves {
                        return cannot(AbilityUnavailable, "A card cannot be trashed to keep itself in play.");
                    }
                    if state.find_in_play(source.id).is_none() {
                        return cannot(CardNotFound, "Source card is not in play.");
                    }
                }
                Cost::TakeLife { count, all, .. } | Cost::TrashLife { count, all, .. } => needed_life += count_with(*count, *all, board.life.len()),
                Cost::AttachEnergy(step) => {
                    if step.from == Some(Countable::ActiveEnergy) && step.owner == TargetOwner::Me {
                        needed_active += step.count;
                    }
                    let mut targets = self.attach_targets(state, actor, step, source.id, step.count);
                    // A card that is trashed to pay is gone before the choice.
                    if costs.iter().any(|c| matches!(c, Cost::TrashSelf)) {
                        if let Some(at) = targets.iter().position(|id| *id == source.id) {
                            targets.remove(at);
                        }
                    }
                    if targets.is_empty() {
                        return cannot(InsufficientEnergy, "Not enough Energy, or no card to attach it to.");
                    }
                }
                Cost::TurnLife { count, face_up, or_bottom } => {
                    if turnable(board, *count, *face_up, *or_bottom).is_empty() {
                        return cannot(AbilityUnavailable, "The top Life cards cannot be turned that way.");
                    }
                }
            }
        }
        if board.active_energy < needed_active {
            return cannot(InsufficientEnergy, "Not enough active Energy to pay ability cost.");
        }
        if board.active_energy + board.rested_energy + attached < needed_any {
            return cannot(InsufficientEnergy, "Not enough Energy in Cost Area for Return-Energy cost.");
        }
        if (board.hand.len() as i64) < needed_hand {
            return cannot(AbilityUnavailable, "Not enough cards in hand to pay ability cost.");
        }
        if (board.life.len() as i64) < needed_life {
            return cannot(AbilityUnavailable, "Not enough Life cards to pay ability cost.");
        }
        None
    }

    pub(super) fn pay_costs(&self, state: GameState, actor: Seat, source: &Card, costs: &[Cost]) -> GameState {
        // What an earlier ability has moved is not about this one.
        let mut next = state;
        next.unseen().moved = 0;
        // Rested Energy can still be returned, but not the other way around.
        let is_rest = |cost: &&Cost| matches!(cost, Cost::RestEnergy { .. });
        for cost in costs.iter().filter(is_rest).chain(costs.iter().filter(|cost| !is_rest(cost))) {
            match cost {
                Cost::RestEnergy { amount, or_more: false } => {
                    let board = next.board_mut(actor);
                    board.active_energy -= amount;
                    board.rested_energy += amount;
                }
                Cost::RestSelf => next = self.rest(next, actor, source.id, Some(actor), None),
                // See `chosen_costs`.
                Cost::TrashFromHand { .. }
                | Cost::Cards(_)
                | Cost::AttachEnergy(_)
                | Cost::RestEnergy { or_more: true, .. }
                | Cost::TurnLife { or_bottom: true, .. }
                | Cost::TakeLife { or_bottom: true, .. }
                | Cost::TrashLife { .. } => {}
                Cost::ReturnEnergy { .. } if cost.energy_is_chosen() => {}
                Cost::ReturnEnergy { amount, active_only, .. } => {
                    let board = next.board_mut(actor);
                    let from_rested = if *active_only { 0 } else { (*amount).min(board.rested_energy) };
                    board.rested_energy -= from_rested;
                    board.active_energy -= amount - from_rested;
                    board.energy_deck += amount;
                    next = self.react_to_energy(next, actor, *amount, actor);
                }
                Cost::TrashSelf => {
                    let before = next.clone();
                    next = if next.board(actor).stage.as_ref().is_some_and(|stage| stage.id == source.id) {
                        self.move_cards(next, &[source.id], CardDestination::Trash, false)
                    } else {
                        self.remove_character_to_trash(next, actor, source.id)
                    };
                    next = self.react_to_leaving(&before, next, Some(actor));
                }
                Cost::TurnLife { count, face_up, .. } => next = self.turn_life(next, actor, *count, *face_up, false),
                Cost::TakeLife { count, all, .. } => {
                    let before = next.clone();
                    let board = next.board_mut(actor);
                    let count = count_with(*count, *all, board.life.len()) as usize;
                    let taken: Vec<Card> = board.life.drain(..count).collect();
                    put_all(board, &taken, |card| self.hand_from_life(&before, actor, card), false);
                    next = self.react_to_life_lost(&before, next, &taken, Some(actor));
                    if taken.iter().any(|card| self.hand_from_life(&before, actor, card) == CardDestination::Hand) {
                        next = self.react_to_life_in_hand(next, actor, Some(actor));
                    }
                }
            }
        }
        next
    }

    /// The steps for what a player chooses to pay with.
    pub(super) fn chosen_costs(&self, state: &GameState, actor: Seat, source: &Card, costs: &[Cost], effects: &[Step], saves: Option<Iid>) -> Vec<Step> {
        if costs.is_empty() {
            return Vec::new();
        }
        let fixed = |cost: &CardsCost| {
            let ids = unique(self.payable(state, actor, source, costs, &cost.step(), saves).into_iter());
            let count = ids.len() as i64;
            let mut target = TargetFilter::new(cost.target.owner, cost.target.zone);
            target.or_zone = cost.target.or_zone;
            target.only_ids = Some(ids);
            if cost.or_more {
                Step::PayOrMore { cost: cost.on(target), max_targets: count }
            } else if are_about_paid_cards(effects) {
                Step::PayOrMore { cost: cost.on(target), max_targets: cost.count }
            } else {
                cost.step_on(target)
            }
        };
        let life = state.board(actor).life.len();
        let mut steps = Vec::new();
        for cost in costs {
            match cost {
                Cost::TrashFromHand { count, filter, or_more } => steps.push(fixed(&CardsCost {
                    kind: CardsCostKind::MoveCards,
                    target: filter.clone().unwrap_or_else(|| TargetFilter::new(TargetOwner::Me, TargetZone::Hand)),
                    count: *count,
                    to: None,
                    delta: 0,
                    duration: ModifierDuration::ThisTurn,
                    or_energy: false,
                    or_more: *or_more,
                    face_up: false,
                })),
                Cost::Cards(cards) => match cards.step() {
                    Step::MoveCards(moving) if moving.from_pile() => steps.push(Step::MoveCards(moving)),
                    _ => steps.push(fixed(cards)),
                },
                Cost::TakeLife { count, all, or_bottom: true } => {
                    steps.push(Step::MoveCards(from_own_life(count_with(*count, *all, life), CardDestination::Hand, true)))
                }
                Cost::TrashLife { count, all, or_bottom } => {
                    steps.push(Step::MoveCards(from_own_life(count_with(*count, *all, life), CardDestination::Trash, *or_bottom)))
                }
                Cost::AttachEnergy(step) => steps.push(Step::AttachEnergy(step.clone())),
                Cost::RestEnergy { amount, or_more: true } => {
                    steps.push(Step::RestEnergyCards { count: *amount, owner: TargetOwner::Me, or_more: true, up_to: false })
                }
                Cost::TurnLife { count, face_up, or_bottom: true } => {
                    steps.push(Step::TurnLife { face_up: *face_up, count: *count, all: false, or_bottom: true, from_bottom: false })
                }
                Cost::ReturnEnergy { amount, or_more, detaches, .. } if cost.energy_is_chosen() => steps.push(Step::ReturnEnergy {
                    amount: *amount,
                    owner: TargetOwner::Me,
                    active_only: false,
                    or_more: *or_more,
                    returned: 0,
                    down_to_opponent: false,
                    detaches: *detaches,
                }),
                _ => {}
            }
        }
        steps
    }

    fn payable(&self, state: &GameState, actor: Seat, source: &Card, costs: &[Cost], step: &Step, saves: Option<Iid>) -> Vec<Iid> {
        let rests = matches!(step, Step::RestTarget { .. });
        // Another cost may use this card first.
        let uses_self = costs.iter().any(|c| matches!(c, Cost::TrashSelf) || matches!(c, Cost::RestSelf) && rests);
        self.candidates(state, actor, step, source.id)
            .into_iter()
            // A card that leaves play to pay cannot be what the ability keeps
            // there.
            .filter(|id| (!uses_self || *id != source.id) && (Some(*id) != saves || rests || matches!(step, Step::ModifyPower(_))))
            .collect()
    }
}
