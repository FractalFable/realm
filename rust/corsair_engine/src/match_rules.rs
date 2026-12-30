//! `match_rules.dart`: power, cost, keywords, filters, and conditions, worked
//! out from the state of a match.

use std::rc::Rc;
use crate::ability::{Condition, TurnEvent};
use crate::cards::{CardAttribute, CardKeyword, CardType};
use crate::catalog::Catalog;
use crate::filter::*;
use crate::ids::{Iid, Seat};
use crate::rules::AttackTarget;
use crate::state::*;
use crate::steps::*;

#[derive(Clone, Copy, PartialEq)]
enum Stage {
    Silencing,
    Costs,
    Others,
}

/// A number for some cards, in the order in which they got one.
#[derive(Clone, Default, PartialEq, Debug)]
pub struct Amounts(Vec<(Iid, i64)>);

impl Amounts {
    pub fn get(&self, id: Iid) -> Option<i64> {
        self.0.iter().find(|(known, _)| *known == id).map(|(_, amount)| *amount)
    }
    fn set(&mut self, id: Iid, amount: i64) {
        match self.0.iter_mut().find(|(known, _)| *known == id) {
            Some(entry) => entry.1 = amount,
            None => self.0.push((id, amount)),
        }
    }
}

/// What continuous abilities change at the moment. Nothing is stored in the
/// match: this is worked out from it.
#[derive(Clone, Default, PartialEq, Debug)]
pub struct Continuous {
    power: Amounts,
    base_power: Amounts,
    cost: Amounts,
    counter: Amounts,
    base_counter: Amounts,
    keywords: Vec<(Iid, Vec<CardKeyword>)>,
    against: Vec<(Iid, Vec<(CardKeyword, Seat, TargetFilter)>)>,
}

impl Continuous {
    fn keywords_of(&self, id: Iid) -> &[CardKeyword] {
        self.keywords.iter().find(|(known, _)| *known == id).map_or(&[], |(_, keywords)| keywords)
    }
    fn gives(&self, id: Iid, keyword: CardKeyword) -> bool {
        self.keywords_of(id).contains(&keyword)
    }
}

fn within(value: i64, min: Option<i64>, max: Option<i64>) -> bool {
    value >= min.unwrap_or(value) && value <= max.unwrap_or(value)
}

fn pool(board: &Board, zone: TargetZone) -> impl Iterator<Item = &Card> {
    // One chain for every zone, so that no list has to be made.
    let (leader, characters, stage, pile): (bool, bool, bool, &[Card]) = match zone {
        TargetZone::Leader => (true, false, false, &[]),
        TargetZone::Character => (false, true, false, &[]),
        TargetZone::LeaderOrCharacter => (true, true, false, &[]),
        TargetZone::Field => (true, true, true, &[]),
        TargetZone::Hand => (false, false, false, &board.hand),
        TargetZone::Trash => (false, false, false, &board.trash),
        TargetZone::Life => (false, false, false, &board.life),
        TargetZone::DeckTop => (false, false, false, &board.deck),
    };
    leader
        .then_some(&board.leader)
        .into_iter()
        .chain(if characters { &board.characters[..] } else { &[] })
        .chain(if stage { board.stage.as_ref() } else { None })
        .chain(pile)
}

const SEATS: [Seat; 2] = [Seat::P1, Seat::P2];

impl GameState {
    pub fn find_in_play(&self, id: Iid) -> Option<(Seat, &Card)> {
        for seat in SEATS {
            if let Some(card) = self.board(seat).in_play().find(|card| card.id == id) {
                return Some((seat, card));
            }
        }
        None
    }

    pub fn cards_in_play(&self, seat: Seat) -> impl Iterator<Item = &Card> {
        self.board(seat).in_play()
    }

    pub fn has_keyword(&self, card: &Card, keyword: CardKeyword, catalog: &Catalog) -> bool {
        self.has_keyword_with(card, keyword, catalog, &self.continuous(catalog))
    }

    fn has_keyword_with(&self, card: &Card, keyword: CardKeyword, catalog: &Catalog, continuous: &Continuous) -> bool {
        self.is_given(card, keyword, continuous)
            || catalog.card(card.card).has_keyword(keyword) && !self.is_given(card, CardKeyword::Silenced, continuous)
    }

    pub fn has_keyword_where_it_is(&self, card: &Card, keyword: CardKeyword, catalog: &Catalog) -> bool {
        self.has_where_it_is(card, keyword, catalog, &self.continuous(catalog))
    }

    fn has_where_it_is(&self, card: &Card, keyword: CardKeyword, catalog: &Catalog, continuous: &Continuous) -> bool {
        if self.find_in_play(card.id).is_none() {
            catalog.card(card.card).has_keyword(keyword) || continuous.gives(card.id, keyword)
        } else {
            self.has_keyword_with(card, keyword, catalog, continuous)
        }
    }

    fn is_given(&self, card: &Card, keyword: CardKeyword, continuous: &Continuous) -> bool {
        self.keyword_modifiers.iter().any(|m| m.target == card.id && m.keyword == keyword && m.against.is_none())
            || continuous.gives(card.id, keyword)
    }

    pub fn is_battle_proof(&self, card: &Card, catalog: &Catalog) -> bool {
        if self.has_keyword(card, CardKeyword::BattleProof, catalog) {
            return true;
        }
        let Some(battle) = &self.battle else { return false };
        let foe_id = if card.id == battle.attacker { battle.target } else { battle.attacker };
        self.find_in_play(foe_id).is_some_and(|(seat, foe)| self.is_against(card, CardKeyword::BattleProof, seat, foe, catalog))
    }

    fn is_against(&self, card: &Card, keyword: CardKeyword, owner: Seat, other: &Card, catalog: &Catalog) -> bool {
        let ctype = catalog.card(other.card).ctype;
        let continuous = self.continuous(catalog);
        let always = continuous.against.iter().find(|(id, _)| *id == card.id).map(|(_, all)| all);
        if always.is_none() && self.keyword_modifiers.is_empty() {
            return false;
        }
        let given = self
            .keyword_modifiers
            .iter()
            .filter(|m| m.target == card.id)
            .filter_map(|m| m.against.as_ref().map(|against| (m.keyword, m.source_seat, against)));
        let always = always.into_iter().flatten().map(|(keyword, seat, against)| (*keyword, *seat, against));
        given.chain(always).any(|(one, seat, against)| {
            one == keyword
                && match against.zone {
                    TargetZone::Leader => ctype == CardType::Leader,
                    TargetZone::Character => ctype == CardType::Character,
                    _ => ctype == CardType::Leader || ctype == CardType::Character,
                }
                && self.is_meant(seat, Some(against), owner, other, catalog)
        })
    }

    fn is_meant(&self, controller: Seat, filter: Option<&TargetFilter>, owner: Seat, card: &Card, catalog: &Catalog) -> bool {
        let Some(filter) = filter else { return false };
        (match filter.owner {
            TargetOwner::Me => owner == controller,
            TargetOwner::Opponent => owner != controller,
            TargetOwner::Any => true,
        }) && self.matches(owner, card, filter, catalog, &self.continuous(catalog), Iid::NONE, controller)
    }

    pub fn forbids_effect(&self, seat: Seat, what: Forbidden, source_type: Option<CardType>) -> bool {
        self.restrictions
            .iter()
            .any(|r| r.what == what && r.source_seat == seat && (r.card_types.is_empty() || source_type.is_some_and(|t| r.card_types.contains(&t))))
    }

    /// Whether the cards `ids` can be chosen together.
    pub fn fit_together(&self, filter: &TargetFilter, ids: &[Iid], catalog: &Catalog) -> bool {
        if !filter.is_about_all() {
            return true;
        }
        let mut names: Vec<&Text> = Vec::new();
        let (mut cost, mut power) = (0, 0);
        for seat in SEATS {
            let board = self.board(seat);
            for card in board.in_play().chain(&board.trash).chain(&board.hand) {
                if !ids.contains(&card.id) {
                    continue;
                }
                if filter.different_names {
                    for name in &catalog.card(card.card).names {
                        if names.contains(&name) {
                            return false;
                        }
                        names.push(name);
                    }
                }
                if filter.max_total_cost.is_some() {
                    cost += self.effective_cost(card, catalog);
                }
                if filter.max_total_power.is_some() {
                    power += self.effective_power(seat, card, catalog);
                }
            }
        }
        cost <= filter.max_total_cost.unwrap_or(cost) && power <= filter.max_total_power.unwrap_or(power)
    }

    pub fn counter_of(&self, card: &Card, catalog: &Catalog) -> i64 {
        let def = catalog.card(card.card);
        if def.ctype == CardType::Event && !def.abilities_for(AbilityTrigger::Counter).is_empty() {
            return 0;
        }
        let continuous = self.continuous(catalog);
        let base = continuous.base_counter.get(card.id).unwrap_or(def.counter);
        (base + continuous.counter.get(card.id).unwrap_or(0)).max(0)
    }

    pub fn may_play(&self, seat: Seat, card: &Card, catalog: &Catalog, from_hand: bool) -> bool {
        !self
            .restrictions
            .iter()
            .any(|r| r.what == Forbidden::Play && (from_hand || !r.from_hand) && self.is_meant(r.source_seat, r.filter.as_ref(), seat, card, catalog))
    }

    /// What makes the next card cheaper that `seat` plays, if it is `card`.
    pub fn discounts_of(&self, seat: Seat, card: &Card, catalog: &Catalog) -> Vec<&KeywordModifier> {
        self.keyword_modifiers
            .iter()
            .filter(|m| {
                m.keyword == CardKeyword::CheaperNextPlay
                    && m.target == self.board(seat).leader.id
                    && catalog.card(card.card).ctype != CardType::Event
                    && self.is_meant(m.source_seat, m.against.as_ref(), seat, card, catalog)
            })
            .collect()
    }

    pub fn play_cost(&self, seat: Seat, card: &Card, catalog: &Catalog) -> i64 {
        let discounts = self.discounts_of(seat, card, catalog);
        if discounts.is_empty() {
            return self.effective_cost(card, catalog);
        }
        discounts.iter().fold(self.unlimited_cost(card, catalog), |cost, m| cost - m.count.unwrap_or(0)).max(0)
    }

    pub fn leader_has(&self, seat: Seat, keyword: CardKeyword, catalog: &Catalog) -> bool {
        catalog.uses_keyword(keyword) && self.has_keyword(&self.board(seat).leader, keyword, catalog)
    }

    pub fn loses_on_play(&self, seat: Seat, ctype: CardType, catalog: &Catalog) -> bool {
        ctype != CardType::Event && self.leader_has(seat, CardKeyword::NoOnPlay, catalog)
    }

    pub fn energy_kept_rested(&self, seat: Seat) -> i64 {
        self.board(seat).rested_energy.min(self.counted(&self.board(seat).leader, CardKeyword::EnergyStaysRested))
    }

    pub fn energy_to_keep(&self, seat: Seat) -> i64 {
        self.board(seat).rested_energy - self.energy_kept_rested(seat)
    }

    pub fn attack_price(&self, card: &Card) -> i64 {
        self.counted(card, CardKeyword::PaysToAttack)
    }

    fn counted(&self, card: &Card, keyword: CardKeyword) -> i64 {
        self.keyword_modifiers.iter().filter(|m| m.keyword == keyword && m.target == card.id).map(|m| m.count.unwrap_or(0)).sum()
    }

    fn can_pay_attack(&self, card: &Card) -> bool {
        match self.attack_price(card) {
            0 => true,
            price => self.find_in_play(card.id).is_some_and(|(owner, _)| self.board(owner).hand.len() as i64 >= price),
        }
    }

    pub fn can_attack(&self, card: &Card, catalog: &Catalog) -> bool {
        self.can_pay_attack(card)
            && self.turn_number >= catalog.rules.first_attack_turn
            && !card.rested
            && !self.has_keyword(card, CardKeyword::CannotAttack, catalog)
            && !self.has_keyword(card, CardKeyword::CannotBeRested, catalog)
            && match catalog.card(card.card).ctype {
                CardType::Leader => true,
                CardType::Character => !self.waits_to_attack(card, catalog),
                CardType::Event | CardType::Stage => false,
            }
    }

    pub fn waits_to_attack(&self, card: &Card, catalog: &Catalog) -> bool {
        card.turn_played == self.turn_number
            && !catalog.rules.attacks_when_played
            && !self.has_keyword(card, CardKeyword::Rush, catalog)
            && !self.has_keyword(card, CardKeyword::RushCharacters, catalog)
    }

    fn has_one_that(&self, seat: Seat, keyword: CardKeyword, catalog: &Catalog) -> bool {
        self.cards_in_play(seat).any(|card| self.has_keyword(card, keyword, catalog))
    }

    pub fn can_be_attacked(&self, card: &Card, catalog: &Catalog, attacker: &Card) -> bool {
        let targets = &catalog.rules.attack_targets;
        if let Some((owner, _)) = self.find_in_play(card.id) {
            if self.is_against(attacker, CardKeyword::CannotAttack, owner, card, catalog)
                || !self.has_keyword(card, CardKeyword::DrawsAttacks, catalog) && self.has_one_that(owner, CardKeyword::DrawsAttacks, catalog)
            {
                return false;
            }
        }
        match catalog.card(card.card).ctype {
            CardType::Leader => {
                targets.contains(&AttackTarget::Leader)
                    && (attacker.turn_played != self.turn_number
                        || catalog.rules.attacks_when_played
                        || catalog.card(attacker.card).ctype == CardType::Leader
                        || self.has_keyword(attacker, CardKeyword::Rush, catalog))
            }
            CardType::Character if card.rested => targets.contains(&AttackTarget::RestedCharacters),
            CardType::Character => {
                targets.contains(&AttackTarget::ActiveCharacters) || self.has_keyword(attacker, CardKeyword::AttacksActive, catalog)
            }
            CardType::Event | CardType::Stage => false,
        }
    }

    pub fn can_block(&self, card: &Card, catalog: &Catalog) -> bool {
        !card.rested
            && self.has_keyword(card, CardKeyword::Blocker, catalog)
            && !self.has_keyword(card, CardKeyword::CannotBlock, catalog)
            && !self.has_keyword(card, CardKeyword::CannotBeRested, catalog)
            && match self.find_in_play(card.id) {
                Some((owner, _)) => {
                    !self.restrictions.iter().any(|r| r.what == Forbidden::Block && self.is_meant(r.source_seat, r.filter.as_ref(), owner, card, catalog))
                }
                None => true,
            }
    }

    pub fn is_blocker(&self, card: &Card, catalog: &Catalog) -> bool {
        if catalog.card(card.card).ctype != CardType::Character || !self.can_block(card, catalog) {
            return false;
        }
        let Some(battle) = &self.battle else { return true };
        // Too late for this attack, but not for the next one.
        if battle.step != BattleStep::Attack && battle.step != BattleStep::Block
            || self.find_in_play(card.id).map(|(seat, _)| seat) != Some(battle.defender_seat)
        {
            return true;
        }
        let attacker = self.find_in_play(battle.attacker).map(|(_, card)| card);
        card.id != battle.target && !attacker.is_some_and(|attacker| self.has_keyword(attacker, CardKeyword::Evasive, catalog))
    }

    /// Whether `effect` of `controller` does nothing to `card`.
    pub fn resists(&self, owner: Seat, card: &Card, effect: &Step, controller: Seat, catalog: &Catalog, source: Iid) -> bool {
        let has = |keyword| self.has_keyword(card, keyword, catalog);
        match effect {
            Step::RestTarget { .. } => has(CardKeyword::CannotBeRested) || owner != controller && has(CardKeyword::RestProof),
            Step::KoTarget(_) | Step::KoAll { .. } => {
                owner != controller && (has(CardKeyword::EffectProof) || has(CardKeyword::KoProof))
                    || self.anywhere(source).is_some_and(|source| self.is_against(card, CardKeyword::KoProof, controller, source, catalog))
            }
            Step::BounceToHand(_) | Step::BottomDeck(_) | Step::MoveCards(_) => owner != controller && has(CardKeyword::EffectProof),
            _ => false,
        }
    }

    /// The keywords that `card` has got, in the order in which it got them.
    pub fn granted_keywords(&self, card: &Card, catalog: &Catalog) -> Vec<CardKeyword> {
        let mut all = Vec::new();
        let continuous = self.continuous(catalog);
        let given = self.keyword_modifiers.iter().filter(|m| m.target == card.id && m.against.is_none()).map(|m| m.keyword);
        for keyword in given.chain(continuous.keywords_of(card.id).iter().copied()) {
            if !all.contains(&keyword) {
                all.push(keyword);
            }
        }
        all
    }

    pub fn effective_power(&self, owner: Seat, card: &Card, catalog: &Catalog) -> i64 {
        self.power(owner, card, catalog, &self.continuous(catalog))
    }

    pub fn effective_cost(&self, card: &Card, catalog: &Catalog) -> i64 {
        self.cost(card, catalog, &self.continuous(catalog))
    }

    fn reaches(&self, target: Iid, card: &Card) -> bool {
        target == card.id && self.find_in_play(target).is_some()
    }

    fn power(&self, owner: Seat, card: &Card, catalog: &Catalog, continuous: &Continuous) -> i64 {
        let mut power = self.base_power_with(card, catalog, continuous).unwrap_or(0);
        if owner == self.active_player || catalog.rules.attached_power_always {
            power += card.attached_energy * catalog.rules.attached_power;
        }
        for m in &self.power_modifiers {
            if !m.is_base && self.reaches(m.target, card) {
                power += m.delta;
            }
        }
        if let Some(battle) = &self.battle {
            if self.reaches(battle.target, card) {
                power += battle.counter_power_bonus;
            }
        }
        power + continuous.power.get(card.id).unwrap_or(0)
    }

    fn base_power_with(&self, card: &Card, catalog: &Catalog, continuous: &Continuous) -> Option<i64> {
        let mut base = continuous.base_power.get(card.id);
        for m in &self.power_modifiers {
            if m.is_base && m.delta > base.unwrap_or(m.delta - 1) && self.reaches(m.target, card) {
                base = Some(m.delta);
            }
        }
        base.or(catalog.card(card.card).power)
    }

    pub fn base_power(&self, card: &Card, catalog: &Catalog) -> Option<i64> {
        self.base_power_with(card, catalog, &self.continuous(catalog))
    }

    pub fn times_of(&self, controller: Seat, per: &Per, catalog: &Catalog, source: Iid) -> i64 {
        self.times(controller, per, catalog, &self.continuous(catalog), source)
    }

    fn times(&self, controller: Seat, per: &Per, catalog: &Catalog, continuous: &Continuous, source: Iid) -> i64 {
        if per.known.is_some() {
            // Until the engine knows it, that much is likely.
            return 1;
        }
        if let Some(times) = per.times {
            return times;
        }
        let count = match &per.filter {
            Some(filter) => self.count_apart(&self.find(controller, filter, catalog, continuous, source), filter, catalog),
            None => self.count_of(controller, per.of.expect("per needs something to count"), per.owner, catalog, continuous),
        };
        count / per.every
    }

    /// The base power that a `setBasePower` gives. `None` if it copies that of
    /// a card that is not there.
    pub fn base_power_of(&self, controller: Seat, power: i64, same_as: Option<&TargetFilter>, of_base: bool, catalog: &Catalog, source: Iid) -> Option<i64> {
        self.base_power_of_with(controller, power, same_as, of_base, catalog, &self.continuous(catalog), source)
    }

    #[allow(clippy::too_many_arguments)]
    fn base_power_of_with(
        &self,
        controller: Seat,
        power: i64,
        same_as: Option<&TargetFilter>,
        of_base: bool,
        catalog: &Catalog,
        continuous: &Continuous,
        source: Iid,
    ) -> Option<i64> {
        let Some(same_as) = same_as else { return Some(power) };
        let mut highest: Option<i64> = None;
        for id in self.find(controller, same_as, catalog, continuous, source) {
            if let Some((owner, card)) = self.find_in_play(id) {
                if catalog.card(card.card).power.is_some() {
                    let power = if of_base {
                        self.base_power_with(card, catalog, continuous).unwrap_or(0)
                    } else {
                        self.power(owner, card, catalog, continuous)
                    };
                    highest = Some(highest.unwrap_or(power).max(power));
                }
            }
        }
        highest
    }

    fn cost(&self, card: &Card, catalog: &Catalog, continuous: &Continuous) -> i64 {
        self.unlimited_cost_with(card, catalog, continuous).max(0)
    }

    pub fn unlimited_cost(&self, card: &Card, catalog: &Catalog) -> i64 {
        self.unlimited_cost_with(card, catalog, &self.continuous(catalog))
    }

    fn unlimited_cost_with(&self, card: &Card, catalog: &Catalog, continuous: &Continuous) -> i64 {
        let mut cost = catalog.card(card.card).cost.unwrap_or(0);
        for m in &self.cost_modifiers {
            if self.reaches(m.target, card) {
                cost += m.delta;
            }
        }
        cost + continuous.cost.get(card.id).unwrap_or(0)
    }

    pub fn find_targets(&self, controller: Seat, filter: &TargetFilter, catalog: &Catalog, source: Iid) -> Vec<Iid> {
        self.find(controller, filter, catalog, &self.continuous(catalog), source)
    }

    fn find(&self, controller: Seat, filter: &TargetFilter, catalog: &Catalog, continuous: &Continuous, source: Iid) -> Vec<Iid> {
        let seats: &[Seat] = match filter.owner {
            TargetOwner::Me => &[controller],
            TargetOwner::Opponent => &[controller.opponent()],
            TargetOwner::Any => &[controller, controller.opponent()],
        };
        let mut found = Vec::new();
        for seat in seats {
            let board = self.board(*seat);
            // Dart's loop ends after the second zone, also if both are the same.
            let mut zone = Some(filter.zone);
            while let Some(now) = zone {
                for card in pool(board, now) {
                    if self.matches(*seat, card, filter, catalog, continuous, source, controller) {
                        // Two zones may overlap.
                        if filter.or_zone.is_none() || !found.contains(&card.id) {
                            found.push(card.id);
                        }
                    }
                }
                zone = if Some(now) == filter.or_zone { None } else { filter.or_zone };
            }
        }
        found
    }

    /// Whether a player can choose the card in play `id` for `filter`.
    pub fn is_choosable(&self, id: Iid, filter: &TargetFilter, catalog: &Catalog, source: Iid) -> bool {
        let Some((owner, card)) = self.find_in_play(id) else { return false };
        let is_leader = self.board(owner).leader.id == id;
        (match filter.zone {
            TargetZone::Leader => is_leader,
            TargetZone::Character => !is_leader,
            TargetZone::LeaderOrCharacter | TargetZone::Field => true,
            _ => false,
        }) && self.matches_filter(owner, card, filter, catalog, source)
    }

    pub fn matches_filter(&self, owner: Seat, card: &Card, filter: &TargetFilter, catalog: &Catalog, source: Iid) -> bool {
        let controller = if filter.owner == TargetOwner::Opponent { owner.opponent() } else { owner };
        self.matches(owner, card, filter, catalog, &self.continuous(catalog), source, controller)
    }

    #[allow(clippy::too_many_arguments)]
    fn matches(&self, owner: Seat, card: &Card, filter: &TargetFilter, catalog: &Catalog, continuous: &Continuous, source: Iid, controller: Seat) -> bool {
        if let Some(ids) = &filter.only_ids {
            return ids.contains(&card.id);
        }
        if filter.chosen
            || filter.paid
            || filter.named_as_paid
            || filter.excluded_ids.contains(&card.id)
            || !filter.chosen_ids.as_ref().is_none_or(|ids| ids.contains(&card.id))
        {
            return false;
        }
        let battle = self.battle.as_ref();
        if filter.in_battle_with_self && battle.and_then(|battle| battle.opposite(source)) != Some(card.id) {
            return false;
        }
        if filter.trigger_card
            || filter.attacking && battle.map(|battle| battle.attacker) != Some(card.id)
            || filter.attacked && battle.map(|battle| battle.target) != Some(card.id)
        {
            return false;
        }
        let is_source = card.id == source;
        if filter.exclude_self && is_source || filter.only_self && !is_source {
            return false;
        }
        if filter.must_be_rested && !card.rested || filter.must_be_active && card.rested || card.attached_energy < filter.min_attached_energy {
            return false;
        }
        let def = catalog.card(card.card);
        let more: Vec<CardAttribute> = if filter.required_attribute.is_some() || filter.without_attribute.is_some() {
            self.keyword_modifiers.iter().filter(|m| self.reaches(m.target, card)).filter_map(|m| m.attribute).collect()
        } else {
            Vec::new()
        };
        if !def.fits(filter, &more) {
            return false;
        }
        if filter.cost_is_attached_energy && (def.ctype == CardType::Leader || self.cost(card, catalog, continuous) != card.attached_energy) {
            return false;
        }
        if filter.min_base_power.is_some() || filter.max_base_power.is_some() {
            let power = self.base_power_with(card, catalog, continuous);
            if filter.min_base_power.is_some_and(|min| power.is_none_or(|power| power < min))
                || filter.max_base_power.is_some_and(|max| power.is_none_or(|power| power > max))
            {
                return false;
            }
        }
        if filter.required_keyword.is_some_and(|keyword| !self.has_where_it_is(card, keyword, catalog, continuous)) {
            return false;
        }
        if filter.without_keyword.is_some_and(|keyword| self.has_where_it_is(card, keyword, catalog, continuous)) {
            return false;
        }
        if !filter.any_of.is_empty() && !filter.any_of.iter().any(|one| self.matches(owner, card, one, catalog, continuous, source, controller)) {
            return false;
        }
        if let Some(number) = &filter.max_cost_of {
            if def.ctype == CardType::Leader || self.cost(card, catalog, continuous) > self.count_of(controller, number.of, number.owner, catalog, continuous) {
                return false;
            }
        }
        if filter.max_cost.is_some() || filter.min_cost.is_some() {
            if def.ctype == CardType::Leader {
                return false;
            }
            let cost = self.cost(card, catalog, continuous);
            if cost > filter.max_cost.unwrap_or(cost) || cost < filter.min_cost.unwrap_or(cost) {
                return false;
            }
        }
        if filter.max_power.is_some() || filter.min_power.is_some() {
            let power = self.power(owner, card, catalog, continuous);
            if power > filter.max_power.unwrap_or(power) || power < filter.min_power.unwrap_or(power) {
                return false;
            }
        }
        true
    }

    /// The card `id`, wherever it is.
    pub fn anywhere(&self, id: Iid) -> Option<&Card> {
        for seat in SEATS {
            let board = self.board(seat);
            for zone in [TargetZone::Field, TargetZone::Trash, TargetZone::Hand, TargetZone::Life, TargetZone::DeckTop] {
                if let Some(card) = pool(board, zone).find(|card| card.id == id) {
                    return Some(card);
                }
            }
        }
        None
    }

    fn in_trash(&self, id: Iid) -> Option<(Seat, &Card)> {
        SEATS.into_iter().find_map(|seat| self.board(seat).trash.iter().find(|card| card.id == id).map(|card| (seat, card)))
    }

    fn count_apart(&self, ids: &[Iid], filter: &TargetFilter, catalog: &Catalog) -> i64 {
        if !filter.different_names {
            return ids.len() as i64;
        }
        // One with several names could keep others from counting.
        let names = |id: &Iid| self.find_in_play(*id).or(self.in_trash(*id)).map_or(1, |(_, card)| catalog.card(card.card).names.len());
        let mut sorted = ids.to_vec();
        // Dart sorts up to 32 entries in a stable way, as this does always.
        sorted.sort_by_key(names);
        let mut apart: Vec<Iid> = Vec::new();
        for id in sorted {
            apart.push(id);
            if !self.fit_together(filter, &apart, catalog) {
                apart.pop();
            }
        }
        apart.len() as i64
    }

    pub fn conditions_met(&self, controller: Seat, conditions: &[Condition], catalog: &Catalog, source: Iid) -> bool {
        conditions.is_empty() || self.all_met(controller, conditions, catalog, &self.continuous(catalog), source)
    }

    fn all_met(&self, controller: Seat, conditions: &[Condition], catalog: &Catalog, continuous: &Continuous, source: Iid) -> bool {
        conditions.iter().all(|condition| self.is_met(controller, condition, catalog, continuous, source))
    }

    fn is_met(&self, controller: Seat, condition: &Condition, catalog: &Catalog, continuous: &Continuous, source: Iid) -> bool {
        let board = self.board(controller);
        match condition {
            Condition::LifeAtMost(count) => board.life.len() as i64 <= *count,
            Condition::HandAtMost(count) => board.hand.len() as i64 <= *count,
            Condition::ControlsTrait { trait_name, min_count } => {
                self.cards_in_play(controller).filter(|card| catalog.card(card.card).traits.contains(trait_name)).count() as i64 >= *min_count
            }
            Condition::OpponentCharactersAtLeast(count) => self.board(controller.opponent()).characters.len() as i64 >= *count,
            Condition::YourTurn => self.active_player == controller,
            Condition::OpponentTurn => self.active_player != controller,
            Condition::HandTrashedThisTurn => self.hands_trashed.contains(&controller),
            Condition::HappenedThisTurn { what, owner, min_base_cost } => {
                let source = source.text();
                self.remembered.iter().any(|m| {
                    m.what == *what
                        && if *what == TurnEvent::BattledCharacter {
                            *m.card_id == *source
                        } else {
                            m.cost >= *min_base_cost && (*owner == TargetOwner::Any || (m.seat == controller) == (*owner == TargetOwner::Me))
                        }
                })
            }
            Condition::PlayedThisTurn => self.find_in_play(source).is_some_and(|(_, card)| card.turn_played == self.turn_number),
            Condition::Turn { min, max } => within(self.turn_number, *min, *max),
            Condition::Count { of, owner, min, max } => within(self.count_of(controller, *of, *owner, catalog, continuous), *min, *max),
            Condition::CompareCount { of, min_difference, max_difference } => within(
                self.count(controller, *of, catalog, continuous) - self.count(controller.opponent(), *of, catalog, continuous),
                *min_difference,
                *max_difference,
            ),
            Condition::Matching { filter, min, max } => {
                within(self.count_apart(&self.find(controller, filter, catalog, continuous, source), filter, catalog), *min, *max)
            }
            Condition::OnlyMatching(filter) => {
                let mut all = TargetFilter::new(filter.owner, filter.zone);
                all.or_zone = filter.or_zone;
                match self.find(controller, &all, catalog, continuous, source).len() {
                    0 => false,
                    count => count == self.find(controller, filter, catalog, continuous, source).len(),
                }
            }
            Condition::AnyOf(conditions) => conditions.iter().any(|one| self.is_met(controller, one, catalog, continuous, source)),
        }
    }

    fn count_of(&self, controller: Seat, of: Countable, owner: TargetOwner, catalog: &Catalog, continuous: &Continuous) -> i64 {
        (if owner == TargetOwner::Opponent { 0 } else { self.count(controller, of, catalog, continuous) })
            + (if owner == TargetOwner::Me { 0 } else { self.count(controller.opponent(), of, catalog, continuous) })
    }

    fn count(&self, seat: Seat, of: Countable, catalog: &Catalog, continuous: &Continuous) -> i64 {
        let board = self.board(seat);
        let attached = || std::iter::once(&board.leader).chain(&board.characters).map(|card| card.attached_energy).sum::<i64>();
        match of {
            Countable::Life => board.life.len() as i64,
            Countable::FaceUpLife => board.life.iter().filter(|card| card.face_up).count() as i64,
            Countable::RestedCards => board.in_play().filter(|card| card.rested).count() as i64 + board.rested_energy,
            Countable::Hand => board.hand.len() as i64,
            Countable::Deck => board.deck.len() as i64,
            Countable::Trash => board.trash.len() as i64,
            Countable::Characters => board.characters.len() as i64,
            Countable::LifeAndHand => (board.life.len() + board.hand.len()) as i64,
            Countable::CharacterCost => board.characters.iter().map(|card| self.cost(card, catalog, continuous)).sum(),
            Countable::Energy => board.active_energy + board.rested_energy + attached(),
            Countable::AttachedEnergy => attached(),
            Countable::ActiveEnergy => board.active_energy,
            Countable::RestedEnergy => board.rested_energy,
        }
    }

    /// What continuous abilities change in this state.
    pub fn continuous(&self, catalog: &Catalog) -> Rc<Continuous> {
        self.continuous_once(|| self.work_out_continuous(catalog))
    }

    fn work_out_continuous(&self, catalog: &Catalog) -> Continuous {
        let mut result = Continuous::default();
        if !catalog.has_continuous_abilities {
            return result;
        }
        // First who is silenced, because the abilities of those do not count.
        // Then the costs in play, which the others may ask for.
        let mut seen = Continuous::default();
        for stage in [Stage::Silencing, Stage::Costs, Stage::Others] {
            if stage == Stage::Silencing && !catalog.can_silence() {
                continue;
            }
            for seat in SEATS {
                for card in self.cards_in_play(seat) {
                    // Most cards have none.
                    if !catalog.card(card.card).continuous_abilities.is_empty()
                        && (stage == Stage::Silencing || !self.is_given(card, CardKeyword::Silenced, &result))
                    {
                        self.add_continuous(&mut result, seat, card, catalog, &seen, stage, false);
                    }
                }
                if stage == Stage::Others {
                    for card in &self.board(seat).hand {
                        if !catalog.card(card.card).continuous_abilities.is_empty() {
                            self.add_continuous(&mut result, seat, card, catalog, &seen, stage, true);
                        }
                    }
                }
            }
            if stage == Stage::Costs && !result.cost.0.is_empty() {
                // A copy, because cards in hand can still change their own cost.
                seen = Continuous { cost: result.cost.clone(), ..Continuous::default() };
            }
        }
        result
    }

    #[allow(clippy::too_many_arguments)]
    fn add_continuous(&self, result: &mut Continuous, seat: Seat, card: &Card, catalog: &Catalog, seen: &Continuous, stage: Stage, in_hand: bool) {
        let silencing = stage == Stage::Silencing;
        let is_always_now = silencing || in_hand;
        let asks_for_costs = stage == Stage::Costs;
        let silences = |effect: &Step| matches!(effect, Step::GrantKeyword(grant) if grant.keyword == CardKeyword::Silenced);
        for ability in &catalog.card(card.card).continuous_abilities {
            let has_effect_on_costs = ability.effects.iter().any(|effect| matches!(effect, Step::ModifyCost(_)) == asks_for_costs);
            if silencing != (catalog.can_silence() && ability.effects.iter().any(silences))
                || silencing && self.is_given(card, CardKeyword::Silenced, &Continuous::default())
                || !is_always_now && !has_effect_on_costs
                || card.attached_energy < ability.energy_required
                || !self.all_met(seat, &ability.conditions, catalog, seen, card.id)
            {
                continue;
            }
            crate::seen_ability!(catalog.card(card.card).id, ability.id);
            for effect in &ability.effects {
                let target = match effect {
                    Step::ModifyPower(stat) | Step::ModifyCost(stat) => &stat.aim.target,
                    Step::SetBasePower { aim, .. } => &aim.target,
                    Step::ModifyCounter { target, .. } => target,
                    Step::GrantKeyword(grant) => &grant.aim.target,
                    _ => continue,
                };
                if !is_always_now && matches!(effect, Step::ModifyCost(_)) != asks_for_costs
                    || in_hand && !(target.zone == TargetZone::Hand && target.only_self)
                {
                    continue;
                }
                let base = match effect {
                    Step::SetBasePower { power, same_as, of_base, .. } => {
                        self.base_power_of_with(seat, *power, same_as.as_ref(), *of_base, catalog, seen, card.id)
                    }
                    _ => None,
                };
                let times = match effect {
                    Step::ModifyPower(ModifyStat { per: Some(per), .. }) | Step::ModifyCost(ModifyStat { per: Some(per), .. }) => {
                        self.times(seat, per, catalog, seen, card.id)
                    }
                    _ => 1,
                };
                for id in self.find(seat, target, catalog, seen, card.id) {
                    match effect {
                        Step::ModifyPower(stat) => result.power.set(id, result.power.get(id).unwrap_or(0) + stat.delta * times),
                        Step::SetBasePower { .. } => {
                            if let Some(base) = base {
                                result.base_power.set(id, result.base_power.get(id).unwrap_or(base).max(base));
                            }
                        }
                        Step::ModifyCost(stat) => result.cost.set(id, result.cost.get(id).unwrap_or(0) + stat.delta * times),
                        Step::ModifyCounter { delta, value, .. } => {
                            result.counter.set(id, result.counter.get(id).unwrap_or(0) + delta);
                            if let Some(value) = value {
                                result.base_counter.set(id, result.base_counter.get(id).unwrap_or(*value).max(*value));
                            }
                        }
                        Step::GrantKeyword(grant) => match &grant.against {
                            Some(against) => {
                                let entry = (grant.keyword, seat, against.clone());
                                match result.against.iter_mut().find(|(known, _)| *known == id) {
                                    Some((_, all)) => all.push(entry),
                                    None => result.against.push((id, vec![entry])),
                                }
                            }
                            None => match result.keywords.iter_mut().find(|(known, _)| *known == id) {
                                Some((_, all)) => {
                                    if !all.contains(&grant.keyword) {
                                        all.push(grant.keyword);
                                    }
                                }
                                None => result.keywords.push((id, vec![grant.keyword])),
                            },
                        },
                        _ => {}
                    }
                }
            }
        }
    }
}
