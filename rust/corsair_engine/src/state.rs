//! The state of a match, as in `game_state.dart`, and `dump`, which writes it
//! the way `tool/record_matches.dart` does, to compare the two engines.

use std::rc::Rc;

use crate::ability::{CardAbility, Condition, TurnEvent};
use crate::cards::{CardAttribute, CardKeyword, CardType};
use crate::catalog::{CardId, Catalog};
use crate::filter::*;
use crate::ids::{Iid, Seat};
use crate::json::*;
use crate::named;
use crate::steps::*;

named!(TurnPhase {
    ChooseTurnOrder = "chooseTurnOrder",
    Mulligan = "mulligan",
    Refresh = "refresh",
    Draw = "draw",
    Energy = "energy",
    Main = "main",
    End = "end",
    GameOver = "gameOver",
});
named!(BattleStep { Attack = "attack", Block = "block", Counter = "counter", Damage = "damage" });
named!(EndReason {
    ZeroLifeDamage = "zeroLifeDamage",
    DeckOut = "deckOut",
    Concede = "concede",
    DisconnectForfeit = "disconnectForfeit",
    Effect = "effect",
    TimeLimit = "timeLimit",
});

/// How far a turn or an attack has got in its graph of phases.
#[derive(Clone, PartialEq, Debug)]
pub struct PhasePoint {
    pub id: Rc<str>,
    pub steps_done: i64,
}

/// A list that a copy of the match shares with it until one of them changes
/// it, as Dart's states share the lists that a step leaves alone.
#[derive(Clone, PartialEq, Debug)]
pub struct Shared<T>(Rc<Vec<T>>);

impl<T> Default for Shared<T> {
    fn default() -> Shared<T> {
        Shared(Rc::new(Vec::new()))
    }
}

impl<T> std::ops::Deref for Shared<T> {
    type Target = Vec<T>;
    #[inline]
    fn deref(&self) -> &Vec<T> {
        &self.0
    }
}

impl<T: Clone> std::ops::DerefMut for Shared<T> {
    #[inline]
    fn deref_mut(&mut self) -> &mut Vec<T> {
        Rc::make_mut(&mut self.0)
    }
}

impl<T> From<Vec<T>> for Shared<T> {
    fn from(list: Vec<T>) -> Shared<T> {
        Shared(Rc::new(list))
    }
}

impl<T: Clone> Shared<T> {
    /// The list itself, without a copy when nothing else shares it.
    pub fn into_vec(self) -> Vec<T> {
        Rc::try_unwrap(self.0).unwrap_or_else(|shared| (*shared).clone())
    }
}

impl<'a, T> IntoIterator for &'a Shared<T> {
    type Item = &'a T;
    type IntoIter = std::slice::Iter<'a, T>;
    fn into_iter(self) -> Self::IntoIter {
        self.0.iter()
    }
}

impl<'a, T: Clone> IntoIterator for &'a mut Shared<T> {
    type Item = &'a mut T;
    type IntoIter = std::slice::IterMut<'a, T>;
    fn into_iter(self) -> Self::IntoIter {
        Rc::make_mut(&mut self.0).iter_mut()
    }
}

impl<T: Clone> IntoIterator for Shared<T> {
    type Item = T;
    type IntoIter = std::vec::IntoIter<T>;
    fn into_iter(self) -> Self::IntoIter {
        self.into_vec().into_iter()
    }
}

impl<T> FromIterator<T> for Shared<T> {
    fn from_iter<I: IntoIterator<Item = T>>(items: I) -> Shared<T> {
        Shared(Rc::new(items.into_iter().collect()))
    }
}

/// One card of a match.
#[derive(Clone, PartialEq, Debug)]
pub struct Card {
    pub id: Iid,
    pub card: CardId,
    pub rested: bool,
    pub attached_energy: i64,
    pub turn_played: i64,
    pub face_up: bool,
    /// The abilities that were used this turn and can be used only once.
    pub used: Vec<Text>,
}

impl Card {
    pub fn new(id: Iid, card: CardId) -> Card {
        Card { id, card, rested: false, attached_energy: 0, turn_played: 0, face_up: false, used: Vec::new() }
    }

    pub fn to_json(&self, catalog: &Catalog) -> J {
        let mut json = Obj::new();
        json.insert("instanceId".into(), self.id.text().into());
        json.insert("cardId".into(), catalog.card(self.card).id.to_string().into());
        if self.rested {
            json.insert("rested".into(), true.into());
        }
        if self.attached_energy > 0 {
            json.insert("attachedEnergy".into(), self.attached_energy.into());
        }
        if self.turn_played > 0 {
            json.insert("turnPlayed".into(), self.turn_played.into());
        }
        if self.face_up {
            json.insert("faceUp".into(), true.into());
        }
        if !self.used.is_empty() {
            json.insert("usedOncePerTurnAbilityIds".into(), self.used.iter().map(|id| id.to_string()).collect::<Vec<_>>().into());
        }
        J::Object(json)
    }
}

fn cards_json(cards: &[Card], catalog: &Catalog) -> J {
    J::Array(cards.iter().map(|card| card.to_json(catalog)).collect())
}

#[derive(Clone, PartialEq, Debug)]
pub struct StatModifier {
    pub target: Iid,
    pub delta: i64,
    pub duration: ModifierDuration,
    pub source_seat: Seat,
    /// Whether `delta` takes the place of the printed number.
    pub is_base: bool,
}

impl StatModifier {
    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        json.insert("targetInstanceId".into(), self.target.text().into());
        json.insert("delta".into(), self.delta.into());
        json.insert("duration".into(), self.duration.name().into());
        json.insert("sourceSeat".into(), self.source_seat.name().into());
        if self.is_base {
            json.insert("isBase".into(), true.into());
        }
        J::Object(json)
    }
}

/// Something that a player may not do for a while.
#[derive(Clone, PartialEq, Debug)]
pub struct Restriction {
    pub what: Forbidden,
    pub duration: ModifierDuration,
    pub source_seat: Seat,
    pub filter: Option<TargetFilter>,
    pub card_types: Vec<CardType>,
    pub from_hand: bool,
}

impl Restriction {
    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        json.insert("what".into(), self.what.name().into());
        if let Some(filter) = &self.filter {
            json.insert("filter".into(), filter.to_json());
        }
        if !self.card_types.is_empty() {
            json.insert("cardTypes".into(), self.card_types.iter().map(|t| t.name()).collect::<Vec<_>>().into());
        }
        json.insert("duration".into(), self.duration.name().into());
        json.insert("sourceSeat".into(), self.source_seat.name().into());
        if self.from_hand {
            json.insert("fromHand".into(), true.into());
        }
        J::Object(json)
    }
}

#[derive(Clone, PartialEq, Debug)]
pub struct KeywordModifier {
    pub target: Iid,
    pub keyword: CardKeyword,
    pub duration: ModifierDuration,
    pub source_seat: Seat,
    pub against: Option<TargetFilter>,
    pub attribute: Option<CardAttribute>,
    pub count: Option<i64>,
    pub ability: Option<Rc<CardAbility>>,
    pub ability_card_id: Option<Text>,
}

impl KeywordModifier {
    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        json.insert("targetInstanceId".into(), self.target.text().into());
        json.insert("keyword".into(), self.keyword.name().into());
        json.insert("duration".into(), self.duration.name().into());
        json.insert("sourceSeat".into(), self.source_seat.name().into());
        if let Some(against) = &self.against {
            json.insert("against".into(), against.to_json());
        }
        if let Some(attribute) = self.attribute {
            json.insert("attribute".into(), attribute.name().into());
        }
        if let Some(count) = self.count {
            json.insert("count".into(), count.into());
        }
        if let Some(ability) = &self.ability {
            json.insert("ability".into(), ability.to_json());
        }
        if let Some(id) = &self.ability_card_id {
            json.insert("abilityCardId".into(), id.to_string().into());
        }
        J::Object(json)
    }
}

/// An ability that waits to happen.
#[derive(Clone, PartialEq, Debug)]
pub struct PendingTrigger {
    pub controller: Seat,
    pub source: Iid,
    pub source_card: CardId,
    pub ability_id: Text,
    pub trigger: AbilityTrigger,
    pub effects: Vec<Step>,
    pub costs: Vec<Cost>,
    pub conditions: Vec<Condition>,
    pub energy_required: i64,
    pub once_per_turn: bool,
    pub optional: bool,
    pub saves: Option<Iid>,
    /// The others that would leave with `saves` and stay, too.
    pub saves_too: Vec<Iid>,
    pub delayed: bool,
    pub is_next: bool,
}

impl PendingTrigger {
    /// All cards that stay in play if this resolves, except one that pays
    /// for it.
    pub fn all_saved(&self) -> Vec<Iid> {
        self.saves.into_iter().chain(self.saves_too.iter().copied()).collect()
    }

    /// Whether `other` is the same ability and does the same. One that does
    /// something with the card that it saves does not, for another card.
    pub fn does_the_same_as(&self, other: &PendingTrigger) -> bool {
        self.source == other.source
            && self.source_card == other.source_card
            && self.ability_id == other.ability_id
            && self.costs.iter().map(Cost::to_json).eq(other.costs.iter().map(Cost::to_json))
            && steps_json(&self.effects) == steps_json(&other.effects)
    }

    pub fn as_next(&self) -> PendingTrigger {
        PendingTrigger { is_next: true, ..self.clone() }
    }

    /// This life trigger if its card is in the hand of its player.
    pub fn from_hand(&self) -> PendingTrigger {
        PendingTrigger { effects: crate::ability::as_from_hand(&self.effects), ..self.clone() }
    }

    /// This without a card that it could be about.
    pub fn without_card(&self, id: Iid) -> PendingTrigger {
        PendingTrigger {
            controller: self.controller,
            source: if self.source == id { Iid::NONE } else { self.source },
            source_card: self.source_card,
            ability_id: self.ability_id.clone(),
            trigger: self.trigger,
            effects: crate::ability::without_chosen(&self.effects, id),
            costs: Vec::new(),
            conditions: Vec::new(),
            energy_required: 0,
            once_per_turn: false,
            optional: false,
            saves: None,
            saves_too: Vec::new(),
            delayed: self.delayed,
            is_next: self.is_next,
        }
    }

    pub fn to_json(&self, catalog: &Catalog) -> J {
        let mut json = Obj::new();
        json.insert("controller".into(), self.controller.name().into());
        json.insert("sourceInstanceId".into(), self.source.text().into());
        json.insert("sourceCardId".into(), catalog.card(self.source_card).id.to_string().into());
        json.insert("abilityId".into(), self.ability_id.to_string().into());
        json.insert("trigger".into(), self.trigger.name().into());
        json.insert("effects".into(), steps_json(&self.effects));
        if !self.costs.is_empty() {
            json.insert("costs".into(), J::Array(self.costs.iter().map(Cost::to_json).collect()));
        }
        if !self.conditions.is_empty() {
            json.insert("conditions".into(), J::Array(self.conditions.iter().map(Condition::to_json).collect()));
        }
        if self.energy_required > 0 {
            json.insert("energyRequired".into(), self.energy_required.into());
        }
        if self.once_per_turn {
            json.insert("oncePerTurn".into(), true.into());
        }
        if self.optional {
            json.insert("optional".into(), true.into());
        }
        if let Some(saves) = self.saves {
            json.insert("saves".into(), saves.text().into());
        }
        if !self.saves_too.is_empty() {
            json.insert("savesToo".into(), J::Array(self.saves_too.iter().map(|id| id.text().into()).collect()));
        }
        if self.delayed {
            json.insert("delayed".into(), true.into());
        }
        if self.is_next {
            json.insert("isNext".into(), true.into());
        }
        J::Object(json)
    }
}

fn triggers_json(triggers: &[PendingTrigger], catalog: &Catalog) -> J {
    J::Array(triggers.iter().map(|trigger| trigger.to_json(catalog)).collect())
}

/// Cards that are about to leave play, while something else may still happen
/// instead.
#[derive(Clone, PartialEq, Debug)]
pub struct PendingRemoval {
    pub controller: Seat,
    pub source: Iid,
    pub ability_id: Text,
    /// What removes them, or `None` if they lost a battle.
    pub effect: Option<Step>,
    pub target_ids: Vec<Iid>,
    pub leaving: Vec<Iid>,
    pub offered: Vec<String>,
    pub remaining_effects: Vec<Step>,
    pub moved: i64,
    pub is_damage: bool,
}

impl PendingRemoval {
    pub fn is_ko(&self) -> bool {
        !self.is_damage && matches!(self.effect, None | Some(Step::KoTarget(_)))
    }

    /// What can replace this.
    pub fn replacements(&self) -> Vec<AbilityTrigger> {
        if self.is_damage {
            vec![AbilityTrigger::InsteadOfDamage]
        } else if matches!(self.effect, Some(Step::RestTarget { .. })) {
            vec![AbilityTrigger::InsteadOfRest]
        } else if self.is_ko() {
            vec![AbilityTrigger::InsteadOfKo, AbilityTrigger::InsteadOfLeaving]
        } else {
            vec![AbilityTrigger::InsteadOfLeaving]
        }
    }

    /// This removal after the replacements `keys` were offered.
    pub fn offering(&self, keys: &[String]) -> PendingRemoval {
        let mut next = self.clone();
        for key in keys {
            if !next.offered.contains(key) {
                next.offered.push(key.clone());
            }
        }
        next
    }

    /// This removal without the cards `ids`, which stay in play.
    pub fn sparing(&self, ids: &[Iid]) -> PendingRemoval {
        let mut next = self.clone();
        next.target_ids.retain(|other| !ids.contains(other));
        next
    }
}

#[derive(Clone, PartialEq, Debug)]
pub struct ActiveBattle {
    pub attacker_seat: Seat,
    pub attacker: Iid,
    pub defender_seat: Seat,
    pub target: Iid,
    pub step: BattleStep,
    pub counter_power_bonus: i64,
    pub blocker_used: bool,
    pub remaining_leader_damage: i64,
    pub point: Option<PhasePoint>,
    pub met_targets: Vec<Iid>,
    pub before_damage: Option<Rc<GameState>>,
    pub is_over: bool,
    pub at_end: Vec<PendingTrigger>,
}

impl ActiveBattle {
    /// The card that battles `id`, if that is in this battle.
    pub fn opposite(&self, id: Iid) -> Option<Iid> {
        if id == self.attacker {
            Some(self.target)
        } else if id == self.target {
            Some(self.attacker)
        } else {
            None
        }
    }
}

/// A choice that a player has to make before the match goes on.
#[derive(Clone, PartialEq, Debug)]
pub enum Prompt {
    ChooseTurnOrder { player: Seat },
    Mulligan { player: Seat },
    ConfirmAbility { trigger: PendingTrigger, others: Vec<PendingTrigger> },
    SelectTargets {
        player: Seat,
        controller: Seat,
        source: Iid,
        ability_id: Text,
        candidates: Vec<Iid>,
        min_targets: i64,
        max_targets: i64,
        pending_effect: Step,
        remaining_effects: Vec<Step>,
    },
    ChooseOption {
        player: Seat,
        controller: Seat,
        source: Iid,
        ability_id: Text,
        labels: Vec<String>,
        options: Vec<Vec<Step>>,
        remaining_effects: Vec<Step>,
        how_many: bool,
        target_id: Option<Iid>,
    },
    SelectFromRevealed {
        player: Seat,
        source: Iid,
        ability_id: Text,
        revealed: Vec<Card>,
        eligible: Vec<Iid>,
        picks_left: i64,
        search: Option<SearchTopDeck>,
        remaining_effects: Vec<Step>,
    },
    ArrangeCards {
        player: Seat,
        source: Iid,
        ability_id: Text,
        owner: Seat,
        life: bool,
        cards: Vec<Card>,
        to_bottom: bool,
        at_bottom: bool,
        first_to_deck: bool,
        controller: Option<Seat>,
        remaining_effects: Vec<Step>,
    },
    LifeTrigger { player: Seat, life_card: Card, effect_of: Option<Seat> },
}

impl Prompt {
    pub fn player(&self) -> Seat {
        match self {
            Prompt::ChooseTurnOrder { player }
            | Prompt::Mulligan { player }
            | Prompt::SelectTargets { player, .. }
            | Prompt::ChooseOption { player, .. }
            | Prompt::SelectFromRevealed { player, .. }
            | Prompt::ArrangeCards { player, .. }
            | Prompt::LifeTrigger { player, .. } => *player,
            Prompt::ConfirmAbility { trigger, .. } => trigger.controller,
        }
    }

    /// Dart's `toJson`, and what it leaves out for the players.
    fn dump(&self, catalog: &Catalog) -> J {
        let mut json = Obj::new();
        macro_rules! put {
            ($key:literal, $value:expr) => {
                json.insert($key.into(), $value.into())
            };
        }
        match self {
            Prompt::ChooseTurnOrder { player } => {
                put!("kind", "chooseTurnOrder");
                put!("player", player.name());
            }
            Prompt::Mulligan { player } => {
                put!("kind", "mulligan");
                put!("player", player.name());
            }
            Prompt::ConfirmAbility { trigger, others } => {
                put!("kind", "confirmAbility");
                put!("player", trigger.controller.name());
                put!("trigger", trigger.to_json(catalog));
                if !others.is_empty() {
                    put!("others", triggers_json(others, catalog));
                }
            }
            Prompt::SelectTargets { player, controller, source, ability_id, candidates, min_targets, max_targets, pending_effect, remaining_effects } => {
                put!("kind", "selectTargets");
                put!("player", player.name());
                put!("sourceInstanceId", source.text());
                put!("abilityId", ability_id.to_string());
                put!("candidateInstanceIds", ids_json(candidates));
                put!("minTargets", *min_targets);
                put!("maxTargets", *max_targets);
                put!("pendingEffect", pending_effect.to_json());
                if controller != player {
                    put!("controller", controller.name());
                }
                put!("remainingEffects", steps_json(remaining_effects));
            }
            Prompt::ChooseOption { player, controller, source, ability_id, labels, options, remaining_effects, how_many, target_id } => {
                put!("kind", "chooseOption");
                put!("player", player.name());
                put!("controller", controller.name());
                put!("sourceInstanceId", source.text());
                put!("abilityId", ability_id.to_string());
                put!("labels", labels.clone());
                if *how_many {
                    put!("howMany", true);
                }
                if let Some(id) = target_id {
                    put!("targetId", id.text());
                }
                put!("options", options.iter().map(|option| steps_json(option)).collect::<Vec<_>>());
                put!("remainingEffects", steps_json(remaining_effects));
            }
            Prompt::SelectFromRevealed { player, source, ability_id, revealed, eligible, picks_left, search, remaining_effects } => {
                put!("kind", "selectFromRevealed");
                put!("player", player.name());
                put!("sourceInstanceId", source.text());
                put!("revealedCards", cards_json(revealed, catalog));
                put!("eligibleInstanceIds", ids_json(eligible));
                if *picks_left != 1 {
                    put!("picksLeft", *picks_left);
                }
                put!("abilityId", ability_id.to_string());
                put!("search", search.as_ref().map_or(J::Null, |search| Step::SearchTopDeck(search.clone()).to_json()));
                put!("remainingEffects", steps_json(remaining_effects));
            }
            Prompt::ArrangeCards { player, source, ability_id, owner, life, cards, to_bottom, at_bottom, first_to_deck, controller, remaining_effects } => {
                put!("kind", "arrangeCards");
                put!("player", player.name());
                put!("sourceInstanceId", source.text());
                put!("abilityId", ability_id.to_string());
                put!("owner", owner.name());
                put!("life", *life);
                put!("cards", cards_json(cards, catalog));
                put!("toBottom", *to_bottom);
                if *at_bottom {
                    put!("atBottom", true);
                }
                if *first_to_deck {
                    put!("firstToDeck", true);
                }
                put!("controller", controller.map_or(J::Null, |seat| seat.name().into()));
                put!("remainingEffects", steps_json(remaining_effects));
            }
            Prompt::LifeTrigger { player, life_card, effect_of } => {
                put!("kind", "lifeTrigger");
                put!("player", player.name());
                put!("lifeCard", life_card.to_json(catalog));
                if let Some(seat) = effect_of {
                    put!("effectOf", seat.name());
                }
            }
        }
        J::Object(json)
    }
}

/// Something of this turn that a card can ask for later.
#[derive(Clone, PartialEq, Debug)]
pub struct TurnMemory {
    pub what: TurnEvent,
    pub seat: Seat,
    /// The card, or which one of the match it is if `what` is about that.
    pub card_id: Text,
    pub cost: i64,
}

#[derive(Clone, PartialEq, Debug)]
pub struct LogEntry {
    pub sequence: i64,
    pub turn_number: i64,
    pub actor: Option<Seat>,
    pub kind_of: String,
    pub message: String,
    pub kind: Option<String>,
    pub source: Option<Iid>,
    pub targets: Vec<Iid>,
    pub ability_id: Option<Text>,
    pub hidden: Option<String>,
    pub hidden_for: Option<Seat>,
    pub revealed_card_ids: Vec<Text>,
}

/// All zones of one player.
#[derive(Clone, PartialEq, Debug)]
pub struct Board {
    pub seat: Seat,
    pub leader: Card,
    pub characters: Shared<Card>,
    pub stage: Option<Card>,
    pub active_energy: i64,
    pub rested_energy: i64,
    pub energy_deck: i64,
    /// From the top.
    pub deck: Shared<Card>,
    pub hand: Shared<Card>,
    /// The cards in `hand` that both players know of. Not which copies they
    /// are: when one of two goes, nobody can tell which of them it was.
    pub shown_in_hand: Shared<CardId>,
    /// From the top, which is taken next.
    pub life: Shared<Card>,
    /// The oldest first.
    pub trash: Shared<Card>,
}

impl Board {
    /// The Leader, Characters, and Stage, in that order.
    pub fn in_play(&self) -> impl Iterator<Item = &Card> {
        std::iter::once(&self.leader).chain(&self.characters).chain(&self.stage)
    }

    pub fn in_play_mut(&mut self) -> impl Iterator<Item = &mut Card> {
        std::iter::once(&mut self.leader).chain(self.characters.iter_mut()).chain(self.stage.iter_mut())
    }

    /// Forgets one copy of `card`, because everybody saw it leave the hand.
    pub fn seen_leaving(&mut self, card: CardId) {
        if let Some(index) = self.shown_in_hand.iter().position(|shown| *shown == card) {
            self.shown_in_hand.remove(index);
        }
    }

    /// Everybody has seen all of `cards` in the hand. The same card can be
    /// shown again. Dart's `withShown`.
    pub fn show(&mut self, cards: &[Card]) {
        let mut more: Vec<CardId> = cards.iter().map(|card| card.card).collect();
        for shown in &self.shown_in_hand {
            if let Some(index) = more.iter().position(|card| card == shown) {
                more.remove(index);
            }
        }
        if !more.is_empty() {
            self.shown_in_hand.extend(more);
        }
    }

    pub fn total_energy(&self) -> i64 {
        self.energy_deck
            + self.active_energy
            + self.rested_energy
            + self.leader.attached_energy
            + self.characters.iter().map(|card| card.attached_energy).sum::<i64>()
    }

    fn dump(&self, catalog: &Catalog) -> J {
        let mut json = Obj::new();
        json.insert("leader".into(), self.leader.to_json(catalog));
        json.insert("characters".into(), cards_json(&self.characters, catalog));
        json.insert("stage".into(), self.stage.as_ref().map_or(J::Null, |stage| stage.to_json(catalog)));
        json.insert("activeEnergy".into(), self.active_energy.into());
        json.insert("restedEnergy".into(), self.rested_energy.into());
        json.insert("energyDeck".into(), self.energy_deck.into());
        json.insert("deck".into(), cards_json(&self.deck, catalog));
        json.insert("hand".into(), cards_json(&self.hand, catalog));
        json.insert("shownInHand".into(), self.shown_in_hand.iter().map(|card| catalog.card(*card).id.to_string()).collect::<Vec<_>>().into());
        json.insert("life".into(), cards_json(&self.life, catalog));
        json.insert("trash".into(), cards_json(&self.trash, catalog));
        J::Object(json)
    }
}

/// Everything about a match, with what was worked out from it. Reading goes
/// straight to [Match]; any change of it goes through `deref_mut`, which
/// forgets what was worked out, so that it can never be out of date.
#[derive(Clone, Debug)]
pub struct GameState {
    // Behind a pointer, so that handing a state on moves two words, and a
    // copy that is only read costs nothing.
    is: Rc<Match>,
    continuous: std::cell::OnceCell<Rc<crate::match_rules::Continuous>>,
    /// The match as the log last saw it, while a log is written.
    pub(crate) mark: Option<Rc<crate::engine::LogMark>>,
}

impl GameState {
    pub fn new(is: Match) -> GameState {
        GameState { is: Rc::new(is), continuous: std::cell::OnceCell::new(), mark: None }
    }

    /// What continuous abilities change, worked out once for each state.
    pub(crate) fn continuous_once(&self, work_out: impl Fn() -> crate::match_rules::Continuous) -> Rc<crate::match_rules::Continuous> {
        let kept = self.continuous.get_or_init(|| Rc::new(work_out())).clone();
        #[cfg(feature = "coverage")]
        assert!(*kept == work_out(), "what was worked out for an earlier state was kept");
        kept
    }
}

impl std::ops::Deref for GameState {
    type Target = Match;
    #[inline]
    fn deref(&self) -> &Match {
        &self.is
    }
}

impl std::ops::DerefMut for GameState {
    #[inline]
    fn deref_mut(&mut self) -> &mut Match {
        self.continuous.take();
        Rc::make_mut(&mut self.is)
    }
}

impl GameState {
    /// For a change of what continuous abilities cannot see: the prompt, the
    /// waiting triggers, the point of the turn, the counters, the log. What
    /// was worked out stays. `replay` works it out again each time and stops
    /// if this was ever used for something else.
    #[inline]
    pub(crate) fn unseen(&mut self) -> &mut Match {
        Rc::make_mut(&mut self.is)
    }
}

impl PartialEq for GameState {
    fn eq(&self, other: &GameState) -> bool {
        Rc::ptr_eq(&self.is, &other.is) || self.is == other.is
    }
}

/// Everything about a match.
#[derive(Clone, PartialEq, Debug)]
pub struct Match {
    pub match_id: Rc<str>,
    pub turn_number: i64,
    pub first_player: Seat,
    pub active_player: Seat,
    pub phase: TurnPhase,
    pub turn_point: Option<PhasePoint>,
    pub boards: [Board; 2],
    pub battle: Option<ActiveBattle>,
    pub power_modifiers: Shared<StatModifier>,
    pub cost_modifiers: Shared<StatModifier>,
    pub keyword_modifiers: Shared<KeywordModifier>,
    pub restrictions: Shared<Restriction>,
    pub prompt: Option<Prompt>,
    pub pending_triggers: Shared<PendingTrigger>,
    /// The most urgent last.
    pub pending_removals: Shared<PendingRemoval>,
    pub at_end_of_turn: Shared<PendingTrigger>,
    pub at_opponents_main: Shared<PendingTrigger>,
    pub turn_ending: bool,
    pub next_turn_of: Option<Seat>,
    pub hands_trashed: Shared<Seat>,
    pub remembered: Shared<TurnMemory>,
    pub moved: i64,
    pub ability_steps: i64,
    pub rng_state: u32,
    pub sequence: i64,
    pub winner: Option<Seat>,
    pub end_reason: Option<EndReason>,
    pub log: Shared<LogEntry>,
}

fn point_json(point: &Option<PhasePoint>) -> J {
    point.as_ref().map_or(J::Null, |point| serde_json::json!({"id": &*point.id, "stepsDone": point.steps_done}))
}

fn seat_json(seat: Option<Seat>) -> J {
    seat.map_or(J::Null, |seat| seat.name().into())
}

impl GameState {
    pub fn board(&self, seat: Seat) -> &Board {
        &self.boards[seat.index()]
    }

    pub fn board_mut(&mut self, seat: Seat) -> &mut Board {
        &mut self.boards[seat.index()]
    }

    /// The card `id` of `seat` if it is in play, to change it.
    pub fn card_in_play_mut(&mut self, seat: Seat, id: Iid) -> Option<&mut Card> {
        self.board_mut(seat).in_play_mut().find(|card| card.id == id)
    }

    pub fn is_game_over(&self) -> bool {
        self.phase == TurnPhase::GameOver
    }

    /// The player whose move the match waits for.
    pub fn waits_for(&self) -> Option<Seat> {
        if self.is_game_over() {
            return None;
        }
        Some(self.prompt.as_ref().map(Prompt::player).or(self.battle.as_ref().map(|battle| battle.defender_seat)).unwrap_or(self.active_player))
    }

    /// What `dumpState` of `tool/record_matches.dart` writes.
    pub fn dump(&self, catalog: &Catalog, writes_log: bool) -> J {
        let mut json = Obj::new();
        macro_rules! put {
            ($key:literal, $value:expr) => {
                json.insert($key.into(), $value.into())
            };
        }
        put!("matchId", &*self.match_id);
        put!("turnNumber", self.turn_number);
        put!("firstPlayer", self.first_player.name());
        put!("activePlayer", self.active_player.name());
        put!("phase", self.phase.name());
        put!("turnPoint", point_json(&self.turn_point));
        put!("p1", self.boards[0].dump(catalog));
        put!("p2", self.boards[1].dump(catalog));
        put!(
            "battle",
            self.battle.as_ref().map_or(J::Null, |battle| {
                let mut json = Obj::new();
                json.insert("attackerSeat".into(), battle.attacker_seat.name().into());
                json.insert("attackerInstanceId".into(), battle.attacker.text().into());
                json.insert("defenderSeat".into(), battle.defender_seat.name().into());
                json.insert("targetInstanceId".into(), battle.target.text().into());
                json.insert("step".into(), battle.step.name().into());
                if battle.counter_power_bonus != 0 {
                    json.insert("counterPowerBonus".into(), battle.counter_power_bonus.into());
                }
                if battle.blocker_used {
                    json.insert("blockerUsed".into(), true.into());
                }
                if battle.remaining_leader_damage > 0 {
                    json.insert("remainingLeaderDamage".into(), battle.remaining_leader_damage.into());
                }
                json.insert("point".into(), point_json(&battle.point));
                json.insert("metTargets".into(), ids_json(&battle.met_targets));
                json.insert("beforeDamage".into(), battle.before_damage.as_ref().map_or(J::Null, |before| before.dump(catalog, writes_log)));
                json.insert("isOver".into(), battle.is_over.into());
                json.insert("atEnd".into(), triggers_json(&battle.at_end, catalog));
                J::Object(json)
            })
        );
        put!("powerModifiers", self.power_modifiers.iter().map(StatModifier::to_json).collect::<Vec<_>>());
        put!("costModifiers", self.cost_modifiers.iter().map(StatModifier::to_json).collect::<Vec<_>>());
        put!("keywordModifiers", self.keyword_modifiers.iter().map(KeywordModifier::to_json).collect::<Vec<_>>());
        put!("restrictions", self.restrictions.iter().map(Restriction::to_json).collect::<Vec<_>>());
        put!("pendingPrompt", self.prompt.as_ref().map_or(J::Null, |prompt| prompt.dump(catalog)));
        put!("pendingTriggers", triggers_json(&self.pending_triggers, catalog));
        put!(
            "pendingRemovals",
            self.pending_removals
                .iter()
                .map(|removal| {
                    serde_json::json!({
                        "controller": removal.controller.name(),
                        "sourceInstanceId": removal.source.text(),
                        "abilityId": removal.ability_id.to_string(),
                        "effect": removal.effect.as_ref().map_or(J::Null, Step::to_json),
                        "targetIds": ids_json(&removal.target_ids),
                        "leaving": ids_json(&removal.leaving),
                        "offered": removal.offered,
                        "remainingEffects": steps_json(&removal.remaining_effects),
                        "moved": removal.moved,
                        "isDamage": removal.is_damage,
                    })
                })
                .collect::<Vec<_>>()
        );
        put!("atEndOfTurn", triggers_json(&self.at_end_of_turn, catalog));
        put!("atOpponentsMain", triggers_json(&self.at_opponents_main, catalog));
        put!("turnEnding", self.turn_ending);
        put!("nextTurnOf", seat_json(self.next_turn_of));
        put!("handsTrashed", self.hands_trashed.iter().map(|seat| seat.name()).collect::<Vec<_>>());
        put!(
            "remembered",
            self.remembered
                .iter()
                .map(|memory| {
                    serde_json::json!({
                        "what": memory.what.name(),
                        "seat": memory.seat.name(),
                        "cardId": memory.card_id.to_string(),
                        "cost": memory.cost,
                    })
                })
                .collect::<Vec<_>>()
        );
        put!("moved", self.moved);
        put!("abilitySteps", self.ability_steps);
        put!("rngState", self.rng_state);
        put!("sequence", self.sequence);
        put!("winner", seat_json(self.winner));
        put!("endReason", self.end_reason.map_or(J::Null, |reason| reason.name().into()));
        if writes_log {
            put!(
                "log",
                self.log
                    .iter()
                    .map(|entry| {
                        let mut json = Obj::new();
                        json.insert("sequence".into(), entry.sequence.into());
                        json.insert("turnNumber".into(), entry.turn_number.into());
                        if let Some(actor) = entry.actor {
                            json.insert("actor".into(), actor.name().into());
                        }
                        json.insert("type".into(), entry.kind_of.clone().into());
                        json.insert("message".into(), entry.message.clone().into());
                        if let Some(kind) = &entry.kind {
                            json.insert("kind".into(), kind.clone().into());
                        }
                        if let Some(source) = entry.source {
                            json.insert("sourceInstanceId".into(), source.text().into());
                        }
                        if !entry.targets.is_empty() {
                            json.insert("targetInstanceIds".into(), ids_json(&entry.targets));
                        }
                        if let Some(id) = &entry.ability_id {
                            json.insert("abilityId".into(), id.to_string().into());
                        }
                        if let Some(hidden) = &entry.hidden {
                            json.insert("hidden".into(), hidden.clone().into());
                        }
                        if let Some(seat) = entry.hidden_for {
                            json.insert("hiddenFor".into(), seat.name().into());
                        }
                        if !entry.revealed_card_ids.is_empty() {
                            json.insert("revealedCardIds".into(), entry.revealed_card_ids.iter().map(|id| id.to_string()).collect::<Vec<_>>().into());
                        }
                        J::Object(json)
                    })
                    .collect::<Vec<_>>()
            );
        }
        J::Object(json)
    }
}
