//! `AbilityCondition` and `CardAbility` of `ability.dart`, and the ways in
//! which the engine rewrites steps once it knows which cards they are about.

use crate::cards::{CardColor, CardKeyword};
use crate::filter::*;
use crate::ids::Iid;
use crate::json::*;
use crate::named;
use crate::steps::*;

named!(TurnEvent { CharacterKo = "characterKo", EventPlayed = "eventPlayed", BattledCharacter = "battledCharacter", LifeLost = "lifeLost" });

#[derive(Clone, PartialEq, Debug)]
pub enum Condition {
    LifeAtMost(i64),
    HandAtMost(i64),
    ControlsTrait { trait_name: Text, min_count: i64 },
    OpponentCharactersAtLeast(i64),
    YourTurn,
    OpponentTurn,
    PlayedThisTurn,
    HandTrashedThisTurn,
    HappenedThisTurn { what: TurnEvent, owner: TargetOwner, min_base_cost: i64 },
    Turn { min: Option<i64>, max: Option<i64> },
    Count { of: Countable, owner: TargetOwner, min: Option<i64>, max: Option<i64> },
    CompareCount { of: Countable, min_difference: Option<i64>, max_difference: Option<i64> },
    Matching { filter: TargetFilter, min: Option<i64>, max: Option<i64> },
    OnlyMatching(TargetFilter),
    AnyOf(Vec<Condition>),
}

impl Condition {
    pub fn from_json(json: &Obj) -> Condition {
        match req_str(json, "kind") {
            "lifeAtMost" => Condition::LifeAtMost(req_int(json, "count")),
            "handAtMost" => Condition::HandAtMost(req_int(json, "count")),
            "controlsTrait" => {
                Condition::ControlsTrait { trait_name: req_str(json, "trait").into(), min_count: opt_int(json, "minCount").unwrap_or(1) }
            }
            "opponentCharactersAtLeast" => Condition::OpponentCharactersAtLeast(req_int(json, "count")),
            "yourTurn" => Condition::YourTurn,
            "opponentTurn" => Condition::OpponentTurn,
            "playedThisTurn" => Condition::PlayedThisTurn,
            "handTrashedThisTurn" => Condition::HandTrashedThisTurn,
            "happenedThisTurn" => Condition::HappenedThisTurn {
                what: TurnEvent::from_name(req_str(json, "what")),
                owner: TargetOwner::opt(json, "owner").unwrap_or(TargetOwner::Me),
                min_base_cost: opt_int(json, "minBaseCost").unwrap_or(0),
            },
            "turn" => Condition::Turn { min: opt_int(json, "min"), max: opt_int(json, "max") },
            "count" => Condition::Count {
                of: Countable::from_name(req_str(json, "of")),
                owner: TargetOwner::opt(json, "owner").unwrap_or(TargetOwner::Me),
                min: opt_int(json, "min"),
                max: opt_int(json, "max"),
            },
            "compareCount" => Condition::CompareCount {
                of: Countable::from_name(req_str(json, "of")),
                min_difference: opt_int(json, "minDifference"),
                max_difference: opt_int(json, "maxDifference"),
            },
            "matching" => {
                let max = opt_int(json, "max");
                // Without any number, one card is enough.
                let min = opt_int(json, "min").or(if max.is_none() { Some(1) } else { None });
                Condition::Matching { filter: TargetFilter::req(json, "filter"), min, max }
            }
            "onlyMatching" => Condition::OnlyMatching(TargetFilter::req(json, "filter")),
            "anyOf" => Condition::AnyOf(opt_list(json, "conditions").iter().map(|raw| Condition::from_json(obj(raw))).collect()),
            other => panic!("unknown condition: {other}"),
        }
    }

    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        macro_rules! put {
            ($key:literal, $value:expr) => {
                json.insert($key.into(), $value.into())
            };
        }
        macro_rules! opt {
            ($key:literal, $value:expr) => {
                if let Some(value) = $value {
                    json.insert($key.into(), value.into());
                }
            };
        }
        match self {
            Condition::LifeAtMost(count) => {
                put!("kind", "lifeAtMost");
                put!("count", *count);
            }
            Condition::HandAtMost(count) => {
                put!("kind", "handAtMost");
                put!("count", *count);
            }
            Condition::ControlsTrait { trait_name, min_count } => {
                put!("kind", "controlsTrait");
                put!("trait", trait_name.to_string());
                if *min_count != 1 {
                    put!("minCount", *min_count);
                }
            }
            Condition::OpponentCharactersAtLeast(count) => {
                put!("kind", "opponentCharactersAtLeast");
                put!("count", *count);
            }
            Condition::YourTurn => {
                put!("kind", "yourTurn");
            }
            Condition::OpponentTurn => {
                put!("kind", "opponentTurn");
            }
            Condition::PlayedThisTurn => {
                put!("kind", "playedThisTurn");
            }
            Condition::HandTrashedThisTurn => {
                put!("kind", "handTrashedThisTurn");
            }
            Condition::HappenedThisTurn { what, owner, min_base_cost } => {
                put!("kind", "happenedThisTurn");
                put!("what", what.name());
                if *owner != TargetOwner::Me {
                    put!("owner", owner.name());
                }
                if *min_base_cost > 0 {
                    put!("minBaseCost", *min_base_cost);
                }
            }
            Condition::Turn { min, max } => {
                put!("kind", "turn");
                opt!("min", *min);
                opt!("max", *max);
            }
            Condition::Count { of, owner, min, max } => {
                put!("kind", "count");
                put!("of", of.name());
                if *owner != TargetOwner::Me {
                    put!("owner", owner.name());
                }
                opt!("min", *min);
                opt!("max", *max);
            }
            Condition::CompareCount { of, min_difference, max_difference } => {
                put!("kind", "compareCount");
                put!("of", of.name());
                opt!("minDifference", *min_difference);
                opt!("maxDifference", *max_difference);
            }
            Condition::Matching { filter, min, max } => {
                put!("kind", "matching");
                put!("filter", filter.to_json());
                opt!("min", *min);
                opt!("max", *max);
            }
            Condition::OnlyMatching(filter) => {
                put!("kind", "onlyMatching");
                put!("filter", filter.to_json());
            }
            Condition::AnyOf(conditions) => {
                put!("kind", "anyOf");
                put!("conditions", conditions.iter().map(Condition::to_json).collect::<Vec<_>>());
            }
        }
        J::Object(json)
    }
}

pub fn conditions_from(json: &Obj, key: &str) -> Vec<Condition> {
    opt_list(json, key).iter().map(|raw| Condition::from_json(obj(raw))).collect()
}

pub fn costs_from(json: &Obj, key: &str) -> Vec<Cost> {
    opt_list(json, key).iter().map(|raw| Cost::from_json(obj(raw))).collect()
}

/// The ID of what the rules do by themselves.
pub const ID_OF_RULES: &str = "phase";

#[derive(Clone, PartialEq, Debug)]
pub struct CardAbility {
    pub id: Text,
    pub trigger: AbilityTrigger,
    pub effects: Vec<Step>,
    pub energy_required: i64,
    pub once_per_turn: bool,
    pub costs: Vec<Cost>,
    pub conditions: Vec<Condition>,
    pub optional: bool,
    pub watch: Option<TargetFilter>,
    pub by: Vec<AbilityCause>,
    pub from: Option<TargetZone>,
    pub to_hand: bool,
    pub min: i64,
    pub or_trigger: Option<AbilityTrigger>,
    pub or_watch: Option<TargetFilter>,
    pub or_by: Vec<AbilityCause>,
    /// Whether anything in it says `triggerCard`. Worked out once.
    pub is_about_trigger_card: bool,
}

fn causes(json: &Obj, key: &str) -> Vec<AbilityCause> {
    if let Some(J::String(cause)) = json.get(key) {
        return vec![AbilityCause::from_name(cause)];
    }
    let mut all = Vec::new();
    for name in str_list(json, key) {
        let cause = AbilityCause::from_name(name);
        if !all.contains(&cause) {
            all.push(cause);
        }
    }
    all
}

/// The order in which continuous abilities are added up. Each step sees what
/// the ones before it have changed, and nothing of its own.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum ContinuousStep {
    /// Who is silenced, because the abilities of those do not count.
    Silencing,
    /// The costs of cards in play. An ability that changes something else as
    /// well does that in one of the later steps.
    Costs,
    BasePower,
    /// Base power that is the same as that of another card.
    SameBasePower,
    /// Power on top of that.
    Power,
    /// Changes of either that ask how much power a card has.
    PowerByPower,
    /// All others, such as keywords.
    Others,
}

impl ContinuousStep {
    pub const ALL: [ContinuousStep; 7] = {
        use ContinuousStep::*;
        [Silencing, Costs, BasePower, SameBasePower, Power, PowerByPower, Others]
    };
}

impl Condition {
    fn asks_for_power(&self) -> bool {
        match self {
            Condition::Matching { filter, .. } | Condition::OnlyMatching(filter) => filter.asks_for_power(),
            Condition::AnyOf(conditions) => conditions.iter().any(Condition::asks_for_power),
            _ => false,
        }
    }
}

impl Step {
    /// Whether what it does all the time depends on the power of a card.
    fn asks_for_power(&self) -> bool {
        match self {
            Step::ModifyPower(stat) | Step::ModifyCost(stat) => {
                stat.aim.target.asks_for_power() || stat.per.as_ref().and_then(|per| per.filter.as_ref()).is_some_and(TargetFilter::asks_for_power)
            }
            Step::SetBasePower { aim, same_as, of_base, .. } => {
                aim.target.asks_for_power() || same_as.as_ref().is_some_and(|same_as| !of_base || same_as.asks_for_power())
            }
            Step::GrantKeyword(grant) => grant.aim.target.asks_for_power(),
            Step::ModifyCounter { target, .. } => target.asks_for_power(),
            _ => false,
        }
    }
}

impl CardAbility {
    /// The steps in which this ability counts, if it is continuous.
    pub fn continuous_steps(&self) -> Vec<ContinuousStep> {
        let any = |is: fn(&Step) -> bool| self.effects.iter().any(is);
        if any(|e| matches!(e, Step::GrantKeyword(grant) if grant.keyword == CardKeyword::Silenced)) {
            return vec![ContinuousStep::Silencing];
        }
        let changes_base = any(|e| matches!(e, Step::SetBasePower { .. }));
        let changes_power = changes_base || any(|e| matches!(e, Step::ModifyPower(_)));
        let mut steps = Vec::new();
        if any(|e| matches!(e, Step::ModifyCost(_))) {
            steps.push(ContinuousStep::Costs);
        }
        if changes_power && (self.conditions.iter().any(Condition::asks_for_power) || any(Step::asks_for_power)) {
            steps.push(ContinuousStep::PowerByPower);
        } else if any(|e| matches!(e, Step::SetBasePower { same_as: Some(_), .. })) {
            steps.push(ContinuousStep::SameBasePower);
        } else if changes_base {
            steps.push(ContinuousStep::BasePower);
        } else if changes_power {
            steps.push(ContinuousStep::Power);
        } else if any(|e| !matches!(e, Step::ModifyCost(_))) {
            steps.push(ContinuousStep::Others);
        }
        steps
    }

    pub fn from_json(json: &Obj) -> CardAbility {
        let mut ability = CardAbility {
            id: req_str(json, "id").into(),
            trigger: AbilityTrigger::from_name(req_str(json, "trigger")),
            effects: steps_from(json, "effects"),
            energy_required: opt_int(json, "energyRequired").or(opt_int(json, "donRequired")).unwrap_or(0),
            once_per_turn: opt_bool(json, "oncePerTurn"),
            costs: costs_from(json, "costs"),
            conditions: conditions_from(json, "conditions"),
            optional: opt_bool(json, "optional"),
            watch: TargetFilter::opt(json, "watch"),
            by: causes(json, "by"),
            from: TargetZone::opt(json, "from"),
            to_hand: opt_str(json, "to").is_some(),
            min: opt_int(json, "min").unwrap_or(1),
            or_trigger: AbilityTrigger::opt(json, "orTrigger"),
            or_watch: TargetFilter::opt(json, "orWatch"),
            or_by: causes(json, "orBy"),
            is_about_trigger_card: false,
        };
        ability.is_about_trigger_card = mentions_flag(&ability.to_json(), "triggerCard");
        ability
    }

    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        json.insert("id".into(), self.id.to_string().into());
        json.insert("trigger".into(), self.trigger.name().into());
        json.insert("effects".into(), steps_json(&self.effects));
        if self.energy_required > 0 {
            json.insert("energyRequired".into(), self.energy_required.into());
        }
        if self.once_per_turn {
            json.insert("oncePerTurn".into(), true.into());
        }
        if !self.costs.is_empty() {
            json.insert("costs".into(), J::Array(self.costs.iter().map(Cost::to_json).collect()));
        }
        if !self.conditions.is_empty() {
            json.insert("conditions".into(), J::Array(self.conditions.iter().map(Condition::to_json).collect()));
        }
        if self.optional {
            json.insert("optional".into(), true.into());
        }
        if let Some(watch) = &self.watch {
            json.insert("watch".into(), watch.to_json());
        }
        let names = |causes: &[AbilityCause]| J::Array(causes.iter().map(|cause| cause.name().into()).collect());
        if !self.by.is_empty() {
            json.insert("by".into(), names(&self.by));
        }
        if let Some(from) = self.from {
            json.insert("from".into(), from.name().into());
        }
        if self.to_hand {
            json.insert("to".into(), "hand".into());
        }
        if self.min > 1 {
            json.insert("min".into(), self.min.into());
        }
        if let Some(trigger) = self.or_trigger {
            json.insert("orTrigger".into(), trigger.name().into());
        }
        if let Some(watch) = &self.or_watch {
            json.insert("orWatch".into(), watch.to_json());
        }
        if !self.or_by.is_empty() {
            json.insert("orBy".into(), names(&self.or_by));
        }
        J::Object(json)
    }

    /// This ability with the cards that it reacts to in place of
    /// `triggerCard`.
    pub fn about(&self, ids: &[Iid]) -> CardAbility {
        if !self.is_about_trigger_card {
            return self.clone();
        }
        let bound = bound(&self.to_json(), &|mut json: Obj| {
            if json.get("triggerCard") == Some(&J::Bool(true)) {
                json.insert("chosenIds".into(), ids_json(ids));
                json.shift_remove("triggerCard");
            }
            json
        }, None);
        CardAbility::from_json(obj(&bound))
    }

    pub fn given_by(&self, card_id: &str) -> CardAbility {
        let mut json = self.to_json();
        json.as_object_mut().unwrap().insert("id".into(), format!("{card_id} {}", self.id).into());
        CardAbility::from_json(obj(&json))
    }

    /// The same ability for its second trigger.
    pub fn other(&self) -> Option<CardAbility> {
        let trigger = self.or_trigger?;
        Some(CardAbility {
            id: self.id.clone(),
            trigger,
            effects: self.effects.clone(),
            energy_required: self.energy_required,
            once_per_turn: self.once_per_turn,
            costs: self.costs.clone(),
            conditions: self.conditions.clone(),
            optional: self.optional,
            watch: self.or_watch.clone(),
            by: if self.or_by.is_empty() { self.by.clone() } else { self.or_by.clone() },
            from: None,
            to_hand: false,
            min: 1,
            or_trigger: None,
            or_watch: None,
            or_by: Vec::new(),
            is_about_trigger_card: self.is_about_trigger_card,
        })
    }
}

type IsInner = fn(&Obj, &str) -> bool;

/// Dart's `_choosesAgain`: the part of a step that chooses cards of its own.
fn chooses_again(step: &Obj, key: &str) -> bool {
    let kind = step.get("kind").and_then(J::as_str);
    matches!(kind, Some("withTarget" | "revealTopLife" | "revealTopDeck")) && key == "effects" || kind == Some("playCard") && key == "then"
}

/// Dart's `_bound`: `change` for every object in `json`, the inner ones first.
fn bound(json: &J, change: &dyn Fn(Obj) -> Obj, is_inner: Option<IsInner>) -> J {
    match json {
        J::Object(map) => {
            let mut next = Obj::new();
            for (key, value) in map {
                let kept = is_inner.is_some_and(|inner| inner(map, key));
                next.insert(key.clone(), if kept { value.clone() } else { bound(value, change, is_inner) });
            }
            J::Object(change(next))
        }
        J::Array(list) => J::Array(list.iter().map(|item| bound(item, change, is_inner)).collect()),
        other => other.clone(),
    }
}

/// Dart's `_rewritten`. What is not in the JSON of a step is lost, as there.
fn rewritten(step: &Step, change: &dyn Fn(Obj) -> Obj, is_inner: Option<IsInner>) -> Step {
    Step::from_json(obj(&bound(&step.to_json(), change, is_inner)))
}

fn is_true(json: &Obj, key: &str) -> bool {
    json.get(key) == Some(&J::Bool(true))
}

fn mentions_flag(json: &J, flag: &str) -> bool {
    match json {
        J::Object(map) => is_true(map, flag) || map.values().any(|value| mentions_flag(value, flag)),
        J::Array(list) => list.iter().any(|item| mentions_flag(item, flag)),
        _ => false,
    }
}

fn mentions_known(json: &J, known: Known) -> bool {
    match json {
        J::Object(map) => map.get("of").and_then(J::as_str) == Some(known.name()) || map.values().any(|value| mentions_known(value, known)),
        J::Array(list) => list.iter().any(|item| mentions_known(item, known)),
        _ => false,
    }
}

/// Dart's `_mentionsPaidCards`.
fn mentions_paid_cards(json: &J) -> bool {
    match json {
        J::Object(map) => is_true(map, "paid") || is_true(map, "namedAsPaid") || map.values().any(mentions_paid_cards),
        J::Array(list) => list.iter().any(mentions_paid_cards),
        _ => false,
    }
}

pub fn are_about_paid_cards(steps: &[Step]) -> bool {
    steps.iter().any(|step| mentions_paid_cards(&step.to_json()))
}

pub fn mentions_chosen(json: &J) -> bool {
    match json {
        J::Object(map) => {
            is_true(map, "chosen")
                || is_true(map, "notChosen")
                || is_true(map, "otherColorThanChosen")
                || map.get("of").and_then(J::as_str) == Some(Known::ChosenCost.name())
                || map.iter().any(|(key, value)| !chooses_again(map, key) && mentions_chosen(value))
        }
        J::Array(list) => list.iter().any(mentions_chosen),
        _ => false,
    }
}

fn times(per: &Obj, count: i64) -> Obj {
    let every = per.get("every").and_then(J::as_i64).unwrap_or(1);
    let mut json = Obj::new();
    // Dart's `~/` rounds towards zero, as Rust's `/` does.
    json.insert("times".into(), (count / every).into());
    json
}

/// `steps` once the cards `ids` are chosen: they stand for `chosen`.
pub fn with_chosen(steps: &[Step], ids: &[Iid], cost: i64, colors: &[CardColor]) -> Vec<Step> {
    if ids.is_empty() {
        return Vec::new();
    }
    let change = |json: Obj| {
        if json.get("of").and_then(J::as_str) == Some(Known::ChosenCost.name()) {
            return times(&json, cost);
        }
        let mut next = Obj::new();
        for (key, value) in json {
            if value != J::Bool(true) {
                next.insert(key, value);
                continue;
            }
            match key.as_str() {
                "chosen" => next.insert("chosenIds".into(), ids_json(ids)),
                "notChosen" => next.insert("excludedIds".into(), ids_json(ids)),
                "otherColorThanChosen" => next.insert("withoutColors".into(), colors.iter().map(|c| c.name()).collect::<Vec<_>>().into()),
                _ => next.insert(key, value),
            };
        }
        next
    };
    steps.iter().map(|step| rewritten(step, &change, Some(chooses_again))).collect()
}

fn has_chosen(json: &J, id: &str) -> bool {
    match json {
        J::Object(map) => {
            map.get("chosenIds").and_then(J::as_array).is_some_and(|ids| ids.iter().any(|other| other.as_str() == Some(id)))
                || map.values().any(|value| has_chosen(value, id))
        }
        J::Array(list) => list.iter().any(|item| has_chosen(item, id)),
        _ => false,
    }
}

/// `steps` without the chosen card `id`.
pub fn without_chosen(steps: &[Step], id: Iid) -> Vec<Step> {
    let text = id.text();
    let change = |mut json: Obj| {
        if let Some(J::Array(ids)) = json.get_mut("chosenIds") {
            ids.retain(|other| other.as_str() != Some(&text));
        }
        json
    };
    steps.iter().map(|step| if has_chosen(&step.to_json(), &text) { rewritten(step, &change, None) } else { step.clone() }).collect()
}

/// `steps` once their ability is paid for: with `count` things, the cards
/// `ids`, which have `names`.
pub fn with_paid(steps: &[Step], count: i64, ids: &[Iid], names: &[Text]) -> Vec<Step> {
    let change = |json: Obj| {
        if json.get("of").and_then(J::as_str) == Some(Known::Paid.name()) {
            return times(&json, count);
        }
        let mut next = Obj::new();
        for (key, value) in json {
            if key == "paid" && value == J::Bool(true) {
                next.insert("chosenIds".into(), ids_json(ids));
            } else if key == "namedAsPaid" && value == J::Bool(true) {
                // Without names, any name would fit.
                if names.is_empty() {
                    next.insert("chosenIds".into(), J::Array(Vec::new()));
                } else {
                    next.insert("names".into(), names.iter().map(|name| name.to_string()).collect::<Vec<_>>().into());
                }
            } else {
                next.insert(key, value);
            }
        }
        next
    };
    steps
        .iter()
        .map(|step| {
            let json = step.to_json();
            // The engine's own steps have parts that are not in their JSON.
            if mentions_known(&json, Known::Paid) || mentions_paid_cards(&json) {
                rewritten(step, &change, None)
            } else {
                step.clone()
            }
        })
        .collect()
}

/// The steps of a life trigger whose card is in the hand, not in the trash.
pub fn as_from_hand(steps: &[Step]) -> Vec<Step> {
    let change = |mut json: Obj| {
        if is_true(&json, "onlySelf") && json.get("zone").and_then(J::as_str) == Some("trash") {
            json.insert("zone".into(), "hand".into());
        }
        json
    };
    steps.iter().map(|step| rewritten(step, &change, None)).collect()
}

