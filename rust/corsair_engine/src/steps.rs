//! `EffectStep`, `AbilityCost`, and `Per` of `ability.dart`: what the JSON of a
//! card says, and the same JSON back. `to_json` writes the keys in Dart's
//! order, because steps are also rewritten as JSON, entry by entry.

use crate::ability::{CardAbility, Condition};
use crate::cards::{CardAttribute, CardColor, CardKeyword, CardType};
use crate::filter::*;
use crate::ids::Iid;
use crate::json::*;
use crate::named;

named!(CardDestination {
    Hand = "hand",
    Trash = "trash",
    DeckTop = "deckTop",
    DeckBottom = "deckBottom",
    LifeTop = "lifeTop",
    LifeBottom = "lifeBottom",
    LifeTopOrBottom = "lifeTopOrBottom",
    DeckTopOrBottom = "deckTopOrBottom",
    DeckShuffled = "deckShuffled",
});

impl CardDestination {
    pub fn ends(self) -> Option<(CardDestination, CardDestination)> {
        match self {
            CardDestination::LifeTopOrBottom => Some((CardDestination::LifeTop, CardDestination::LifeBottom)),
            CardDestination::DeckTopOrBottom => Some((CardDestination::DeckTop, CardDestination::DeckBottom)),
            _ => None,
        }
    }
    pub fn is_life(self) -> bool {
        matches!(self, CardDestination::LifeTop | CardDestination::LifeBottom | CardDestination::LifeTopOrBottom)
    }
}

named!(Known { Paid = "paid", ChosenCost = "chosenCost", Moved = "moved", AttachedToTarget = "attachedToTarget" });
named!(EmptyDeck {
    LosesAtOnce = "losesAtOnce",
    LosesOnDraw = "losesOnDraw",
    LosesAtEndOfTurn = "losesAtEndOfTurn",
    Wins = "wins",
    Nothing = "nothing",
});
named!(Forbidden { Play = "play", Block = "block", Draw = "draw", LifeToHand = "lifeToHand", SetEnergyActive = "setEnergyActive" });

impl Forbidden {
    pub fn is_of_effects(self) -> bool {
        !matches!(self, Forbidden::Play | Forbidden::Block)
    }
}

named!(LaterMoment { AtEndOfTurn = "atEndOfTurn", AtEndOfBattle = "atEndOfBattle", AtOpponentsMain = "atOpponentsMain" });
named!(CardsCostKind {
    MoveCards = "moveCards",
    RestCards = "restCards",
    KoCards = "koCards",
    RevealFromHand = "revealFromHand",
    ModifyPower = "modifyPower",
});

/// How often something counts.
#[derive(Clone, PartialEq, Debug)]
pub struct Per {
    pub of: Option<Countable>,
    pub owner: TargetOwner,
    pub filter: Option<TargetFilter>,
    pub every: i64,
    pub known: Option<Known>,
    pub times: Option<i64>,
}

impl Per {
    pub fn from_json(json: &Obj) -> Per {
        let none = Per { of: None, owner: TargetOwner::Me, filter: None, every: 1, known: None, times: None };
        if let Some(times) = opt_int(json, "times") {
            return Per { times: Some(times), ..none };
        }
        if let Some(known) = opt_str(json, "of").and_then(Known::find) {
            return Per { known: Some(known), every: opt_int(json, "every").unwrap_or(1), ..none };
        }
        Per {
            of: Countable::opt(json, "of"),
            owner: owner_of(json),
            filter: TargetFilter::opt(json, "filter"),
            every: opt_int(json, "every").unwrap_or(1),
            ..none
        }
    }

    pub fn opt(json: &Obj) -> Option<Per> {
        opt_obj(json, "per").map(Per::from_json)
    }

    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        if let Some(of) = self.of {
            json.insert("of".into(), of.name().into());
        }
        if let Some(known) = self.known {
            json.insert("of".into(), known.name().into());
        }
        if let Some(times) = self.times {
            json.insert("times".into(), times.into());
        }
        if self.owner != TargetOwner::Me {
            json.insert("owner".into(), self.owner.name().into());
        }
        if let Some(filter) = &self.filter {
            json.insert("filter".into(), filter.to_json());
        }
        if self.every != 1 {
            json.insert("every".into(), self.every.into());
        }
        J::Object(json)
    }
}

fn owner_of(json: &Obj) -> TargetOwner {
    TargetOwner::opt(json, "owner").unwrap_or(TargetOwner::Me)
}

/// Dart's `_optChooser`: whether the opponent chooses.
fn by_opponent(json: &Obj) -> bool {
    match opt_str(json, "chosenBy") {
        None | Some("self") => false,
        Some("opponent") => true,
        Some(other) => panic!("unknown chooser: {other}"),
    }
}

/// Dart's `_byChance`.
fn by_chance(json: &Obj) -> bool {
    match opt_str(json, "chosenBy") {
        Some("chance") => true,
        Some("opponent") => opt_obj(json, "target")
            .is_some_and(|target| opt_str(target, "zone") == Some("hand") && opt_str(target, "owner") == Some("self")),
        _ => false,
    }
}

/// The cards that a step is about, and how many of them.
#[derive(Clone, PartialEq, Debug)]
pub struct Aim {
    pub target: TargetFilter,
    pub max: i64,
    pub min: i64,
    pub all: bool,
}

impl Aim {
    pub fn new(target: TargetFilter, min: i64, max: i64) -> Aim {
        Aim { target, max, min, all: false }
    }

    fn read(json: &Obj, with_all: bool) -> Aim {
        Aim {
            target: TargetFilter::req(json, "target"),
            max: opt_int(json, "maxTargets").unwrap_or(1),
            min: opt_int(json, "minTargets").unwrap_or(0),
            all: with_all && opt_bool(json, "allTargets"),
        }
    }

    /// Dart's `_reach`.
    fn reach(&self, json: &mut Obj) {
        json.insert("maxTargets".into(), self.max.into());
        if self.min > 0 {
            json.insert("minTargets".into(), self.min.into());
        }
        if self.all {
            json.insert("allTargets".into(), true.into());
        }
    }
}

#[derive(Clone, PartialEq, Debug)]
pub struct ModifyStat {
    pub aim: Aim,
    pub delta: i64,
    pub duration: ModifierDuration,
    pub per: Option<Per>,
    pub value: Option<i64>,
}

impl ModifyStat {
    pub fn is_per_target(&self) -> bool {
        self.per.as_ref().is_some_and(|per| per.known == Some(Known::AttachedToTarget))
    }
    pub fn counted(&self, times: i64) -> ModifyStat {
        ModifyStat { aim: self.aim.clone(), delta: self.delta * times, duration: self.duration, per: None, value: None }
    }
}

#[derive(Clone, PartialEq, Debug)]
pub struct MoveCards {
    pub aim: Aim,
    pub to: CardDestination,
    pub face_up: bool,
    pub or_bottom: bool,
    pub by_opponent: bool,
    pub by_chance: bool,
    pub chosen_id: Option<Iid>,
    pub from_bottom: bool,
}

impl MoveCards {
    pub fn from_pile(&self) -> bool {
        matches!(self.aim.target.zone, TargetZone::Life | TargetZone::DeckTop)
    }
    pub fn each_of(&self, ids: &[Iid]) -> Vec<Step> {
        ids.iter().map(|id| Step::MoveCards(MoveCards { chosen_id: Some(*id), ..self.clone() })).collect()
    }
    pub fn placed_at(&self, to: CardDestination) -> MoveCards {
        MoveCards { to, ..self.clone() }
    }
    pub fn agreed(&self) -> MoveCards {
        let mut step = self.clone();
        step.aim.min = step.aim.max;
        step
    }
    pub fn taken_from(&self, bottom: bool) -> MoveCards {
        let mut step = self.agreed();
        step.from_bottom = bottom;
        step.or_bottom = false;
        step
    }
}

#[derive(Clone, PartialEq, Debug)]
pub struct AttachEnergy {
    pub target: TargetFilter,
    pub count: i64,
    pub from: Option<Countable>,
    pub owner: TargetOwner,
    pub min_targets: i64,
    pub target_id: Option<Iid>,
    pub source_id: Option<Iid>,
    pub is_rest: bool,
    pub up_to: bool,
}

impl AttachEnergy {
    fn read(json: &Obj, min_targets: i64, up_to: bool) -> AttachEnergy {
        AttachEnergy {
            target: TargetFilter::req(json, "target"),
            count: req_int(json, "count"),
            from: Countable::opt(json, "from"),
            owner: owner_of(json),
            min_targets,
            target_id: opt_str(json, "targetId").map(Iid::known),
            source_id: opt_str(json, "sourceId").map(Iid::known),
            is_rest: opt_bool(json, "isRest"),
            up_to,
        }
    }
    pub fn exactly(&self, count: i64) -> AttachEnergy {
        AttachEnergy { count, min_targets: 1, up_to: false, ..self.clone() }
    }
    pub fn to(&self, target_id: Iid, count: Option<i64>, source_id: Option<Iid>, is_rest: bool) -> AttachEnergy {
        AttachEnergy {
            count: count.unwrap_or(self.count),
            target_id: Some(target_id),
            source_id,
            is_rest: is_rest || self.is_rest,
            ..self.clone()
        }
    }
    fn to_json(&self) -> Obj {
        let mut json = Obj::new();
        json.insert("kind".into(), "attachEnergy".into());
        json.insert("target".into(), self.target.to_json());
        json.insert("count".into(), self.count.into());
        if let Some(from) = self.from {
            json.insert("from".into(), from.name().into());
        }
        if self.owner != TargetOwner::Me {
            json.insert("owner".into(), self.owner.name().into());
        }
        if self.min_targets > 0 {
            json.insert("minTargets".into(), self.min_targets.into());
        }
        if let Some(id) = self.target_id {
            json.insert("targetId".into(), id.text().into());
        }
        if let Some(id) = self.source_id {
            json.insert("sourceId".into(), id.text().into());
        }
        if self.is_rest {
            json.insert("isRest".into(), true.into());
        }
        if self.up_to {
            json.insert("upTo".into(), true.into());
        }
        json
    }
}

#[derive(Clone, PartialEq, Debug)]
pub struct SearchTopDeck {
    pub look_count: Option<i64>,
    pub filter: TargetFilter,
    pub max_picks: i64,
    pub play: bool,
    pub to: CardDestination,
    pub face_up: bool,
    pub rest: CardDestination,
    pub rested: bool,
    pub reveal: bool,
    pub or_trash: bool,
    /// What follows if the player takes none of them.
    pub if_none: Vec<Step>,
}

#[derive(Clone, PartialEq, Debug)]
pub struct GrantKeyword {
    pub aim: Aim,
    pub keyword: CardKeyword,
    pub duration: ModifierDuration,
    pub against: Option<TargetFilter>,
    pub attribute: Option<CardAttribute>,
    pub count: Option<i64>,
    pub ability: Option<Box<CardAbility>>,
    pub or_energy: bool,
}

#[derive(Clone, PartialEq, Debug)]
pub struct EffectOption {
    pub label: String,
    pub effects: Vec<Step>,
}

/// One thing that an ability does.
#[derive(Clone, PartialEq, Debug)]
pub enum Step {
    Draw { count: i64, per_trigger_card: bool, up_to_hand: Option<i64>, owner: TargetOwner, per: Option<Per>, up_to: bool },
    ModifyPower(ModifyStat),
    ModifyCost(ModifyStat),
    SetBasePower { aim: Aim, power: i64, duration: ModifierDuration, same_as: Option<TargetFilter>, of_base: bool },
    Forbid { what: Forbidden, duration: ModifierDuration, filter: Option<TargetFilter>, card_types: Vec<CardType>, from_hand: bool },
    GuessTopDeck { owner: TargetOwner, effects: Vec<Step>, cost: Option<i64> },
    ModifyCounter { target: TargetFilter, delta: i64, value: Option<i64> },
    AlsoNamed { names: Vec<Text> },
    AnyNumberInDeck,
    DeckLimit { filter: TargetFilter, without: bool },
    EnergyDeck { size: i64 },
    EmptyDeck { rule: EmptyDeck },
    FaceUpLife { to: CardDestination },
    DealDamage { owner: TargetOwner, count: i64, is_certain: bool },
    RevealHand { owner: TargetOwner, count: Option<i64>, filter: Option<TargetFilter>, effects: Vec<Step> },
    SwapBasePower { first: TargetFilter, second: TargetFilter, duration: ModifierDuration, first_id: Option<Iid> },
    ExtraTurn,
    WinMatch,
    PutOff { effects: Vec<Step>, at: LaterMoment },
    OpponentDoes { effects: Vec<Step> },
    UseLifeTrigger { target: TargetFilter, min_targets: i64 },
    KoTarget(Aim),
    BounceToHand(Aim),
    BottomDeck(Aim),
    RestTarget { aim: Aim, or_energy: bool },
    RestEnergyCards { count: i64, owner: TargetOwner, or_more: bool, up_to: bool },
    SetActive(Aim),
    AddEnergy { count: i64, active: bool, owner: TargetOwner, up_to: bool },
    AttachRestedEnergy { target: TargetFilter, count: i64, max_targets: i64, all_targets: bool, up_to: bool },
    AttachEnergy(AttachEnergy),
    RedirectAttack { target: TargetFilter, min_targets: i64 },
    ActivateEvent { target: TargetFilter, min_targets: i64 },
    SearchTopDeck(SearchTopDeck),
    /// `revealed_id` is not part of the JSON.
    RevealTopDeck { filter: TargetFilter, effects: Vec<Step>, to: Option<CardDestination>, revealed_id: Option<Iid>, life: bool },
    ArrangeCards { count: Option<i64>, life: bool, owner: TargetOwner, stays_on_top: bool, at_bottom: bool, first_to_deck: bool },
    /// Dart's `ArrangeCardsEffect.among`: the player puts these cards, which
    /// lie on top of the deck, all there or all at the bottom. Only the engine
    /// makes it, and as in Dart, `ids` and `by_opponent` are not part of the
    /// JSON, which Rust never reads back.
    ArrangeAmong { ids: Vec<Iid>, owner: TargetOwner, by_opponent: bool },
    TrashFaceUpLife,
    RevealFromHand(Aim),
    /// `returned` is not part of the JSON.
    ReturnEnergy { amount: i64, owner: TargetOwner, active_only: bool, or_more: bool, returned: i64, down_to_opponent: bool, detaches: bool },
    TrashTopLife { target_owner: TargetOwner, count: i64, up_to: bool },
    TrashDownTo { count: i64, life: bool, owner: TargetOwner },
    RecoverLife { count: i64, up_to: bool },
    KoAll { target: TargetFilter },
    GrantKeyword(GrantKeyword),
    ReturnFromTrash(Aim),
    PlayFromTrash { max_cost: i64, required_trait: Option<Text>, required_color: Option<CardColor> },
    DrawThenTrash { draw_count: i64, trash_count: i64, per: Option<Per> },
    MoveCards(MoveCards),
    TurnLife { face_up: bool, count: i64, all: bool, or_bottom: bool, from_bottom: bool },
    ChooseOne { options: Vec<EffectOption>, by_opponent: bool },
    MayDo { effects: Vec<Step>, if_done: Vec<Step>, otherwise: Vec<Step>, by_opponent: bool },
    PlayCard { aim: Aim, rested: bool, chosen_id: Option<Iid>, then: Vec<Step> },
    WithTarget { aim: Aim, effects: Vec<Step> },
    PayOrMore { cost: CardsCost, max_targets: i64 },
    SetEnergyActive { count: i64, up_to: bool },
    Conditional { conditions: Vec<Condition>, effects: Vec<Step>, otherwise: Vec<Step> },
    UseAbility { trigger: AbilityTrigger },
}

pub fn steps_from(json: &Obj, key: &str) -> Vec<Step> {
    opt_list(json, key).iter().map(|raw| Step::from_json(obj(raw))).collect()
}

pub fn steps_json(steps: &[Step]) -> J {
    J::Array(steps.iter().map(Step::to_json).collect())
}

impl Step {
    pub fn from_json(json: &Obj) -> Step {
        let kind = req_str(json, "kind");
        let stat = |value_key: Option<&str>| ModifyStat {
            aim: Aim::read(json, true),
            delta: if value_key.is_some() { 0 } else { req_int(json, "delta") },
            duration: ModifierDuration::of(json),
            per: if value_key.is_some() { None } else { Per::opt(json) },
            value: value_key.map(|key| req_int(json, key)),
        };
        match kind {
            "draw" => Step::Draw {
                count: if has(json, "upToHand") { 1 } else { opt_int(json, "count").unwrap_or(1) },
                per_trigger_card: opt_bool(json, "perTriggerCard"),
                up_to_hand: opt_int(json, "upToHand"),
                owner: owner_of(json),
                per: Per::opt(json),
                up_to: opt_bool(json, "upTo"),
            },
            "setPower" => Step::ModifyPower(stat(Some("power"))),
            "setCost" => Step::ModifyCost(stat(Some("cost"))),
            "modifyPower" => Step::ModifyPower(stat(None)),
            "modifyCost" => Step::ModifyCost(stat(None)),
            "setBasePower" => {
                let same = opt_obj(json, "sameAs").or(opt_obj(json, "sameBaseAs"));
                Step::SetBasePower {
                    aim: Aim::read(json, true),
                    power: if same.is_some() { 0 } else { req_int(json, "power") },
                    duration: ModifierDuration::of(json),
                    same_as: same.map(TargetFilter::from_json),
                    of_base: has(json, "sameBaseAs"),
                }
            }
            "forbidPlay" => Step::Forbid {
                what: Forbidden::Play,
                duration: ModifierDuration::from_name(req_str(json, "duration")),
                filter: Some(TargetFilter::req(json, "filter")),
                card_types: Vec::new(),
                from_hand: opt_bool(json, "fromHand"),
            },
            "forbidBlock" => Step::Forbid {
                what: Forbidden::Block,
                duration: ModifierDuration::from_name(req_str(json, "duration")),
                filter: Some(TargetFilter::req(json, "filter")),
                card_types: Vec::new(),
                from_hand: false,
            },
            "forbidEffect" => Step::Forbid {
                what: Forbidden::from_name(req_str(json, "what")),
                duration: ModifierDuration::from_name(req_str(json, "duration")),
                filter: None,
                card_types: card_types(json),
                from_hand: false,
            },
            "guessTopDeck" => Step::GuessTopDeck {
                owner: TargetOwner::opt(json, "owner").unwrap_or(TargetOwner::Opponent),
                effects: steps_from(json, "effects"),
                cost: opt_int(json, "cost"),
            },
            "modifyCounter" => Step::ModifyCounter {
                target: TargetFilter::req(json, "target"),
                delta: opt_int(json, "delta").unwrap_or(0),
                value: opt_int(json, "value"),
            },
            "alsoNamed" => Step::AlsoNamed { names: str_list(json, "names").map(Text::from).collect() },
            "anyNumberInDeck" => Step::AnyNumberInDeck,
            "deckLimit" => Step::DeckLimit { filter: TargetFilter::req(json, "filter"), without: opt_bool(json, "without") },
            "energyDeck" => Step::EnergyDeck { size: req_int(json, "size") },
            "emptyDeck" => Step::EmptyDeck { rule: EmptyDeck::from_name(req_str(json, "rule")) },
            "faceUpLife" => Step::FaceUpLife { to: CardDestination::from_name(req_str(json, "to")) },
            "dealDamage" => Step::DealDamage {
                owner: owner_of(json),
                count: opt_int(json, "count").unwrap_or(1),
                is_certain: opt_bool(json, "isCertain"),
            },
            "revealHand" => Step::RevealHand {
                owner: owner_of(json),
                count: opt_int(json, "count"),
                filter: TargetFilter::opt(json, "filter"),
                effects: steps_from(json, "effects"),
            },
            "swapBasePower" => {
                let targets = opt_list(json, "targets");
                assert!(targets.len() == 2, "swapBasePower needs two filters");
                Step::SwapBasePower {
                    first: TargetFilter::from_json(obj(&targets[0])),
                    second: TargetFilter::from_json(obj(&targets[1])),
                    duration: ModifierDuration::of(json),
                    first_id: opt_str(json, "firstId").map(Iid::known),
                }
            }
            "extraTurn" => Step::ExtraTurn,
            "winMatch" => Step::WinMatch,
            "atEndOfTurn" | "atEndOfBattle" | "atOpponentsMain" => {
                Step::PutOff { effects: steps_from(json, "effects"), at: LaterMoment::from_name(kind) }
            }
            "opponentDoes" => Step::OpponentDoes { effects: steps_from(json, "effects") },
            "useLifeTrigger" => {
                Step::UseLifeTrigger { target: TargetFilter::req(json, "target"), min_targets: opt_int(json, "minTargets").unwrap_or(0) }
            }
            "koTarget" => Step::KoTarget(Aim::read(json, false)),
            "bounceToHand" => Step::BounceToHand(Aim::read(json, false)),
            "bottomDeck" => Step::BottomDeck(Aim::read(json, false)),
            "restTarget" => Step::RestTarget { aim: Aim::read(json, true), or_energy: opt_bool(json, "orEnergy") },
            "restEnergyCards" => Step::RestEnergyCards {
                count: req_int(json, "count"),
                owner: TargetOwner::from_name(req_str(json, "owner")),
                or_more: opt_bool(json, "orMore"),
                up_to: opt_bool(json, "upTo"),
            },
            "setActive" => Step::SetActive(Aim::read(json, true)),
            "addEnergy" | "addDon" => Step::AddEnergy {
                count: req_int(json, "count"),
                active: opt_bool(json, "active"),
                owner: owner_of(json),
                up_to: opt_bool(json, "upTo"),
            },
            "attachRestedEnergy" | "attachRestedDon" => Step::AttachRestedEnergy {
                target: TargetFilter::req(json, "target"),
                count: req_int(json, "count"),
                max_targets: opt_int(json, "maxTargets").unwrap_or(1),
                all_targets: opt_bool(json, "allTargets"),
                up_to: opt_bool(json, "upTo"),
            },
            "attachEnergy" => Step::AttachEnergy(AttachEnergy::read(json, opt_int(json, "minTargets").unwrap_or(0), opt_bool(json, "upTo"))),
            "redirectAttack" => {
                Step::RedirectAttack { target: TargetFilter::req(json, "target"), min_targets: opt_int(json, "minTargets").unwrap_or(0) }
            }
            "activateEvent" => {
                Step::ActivateEvent { target: TargetFilter::req(json, "target"), min_targets: opt_int(json, "minTargets").unwrap_or(0) }
            }
            "searchDeck" | "searchTopDeck" => Step::SearchTopDeck(SearchTopDeck {
                look_count: if kind == "searchDeck" { None } else { Some(req_int(json, "lookCount")) },
                filter: TargetFilter::req(json, "filter"),
                max_picks: opt_int(json, "maxPicks").unwrap_or(1),
                play: opt_str(json, "to") == Some("play"),
                to: match opt_str(json, "to") {
                    None | Some("play") => CardDestination::Hand,
                    Some(to) => CardDestination::from_name(to),
                },
                face_up: opt_bool(json, "faceUp"),
                rest: CardDestination::opt(json, "rest").unwrap_or(CardDestination::DeckBottom),
                rested: opt_bool(json, "rested"),
                reveal: opt_bool(json, "reveal"),
                or_trash: opt_bool(json, "orTrash"),
                if_none: steps_from(json, "ifNone"),
            }),
            "revealTopLife" => Step::RevealTopDeck {
                filter: TargetFilter::req(json, "filter"),
                effects: steps_from(json, "effects"),
                to: None,
                revealed_id: None,
                life: true,
            },
            "revealTopDeck" => Step::RevealTopDeck {
                filter: TargetFilter::req(json, "filter"),
                effects: steps_from(json, "effects"),
                to: CardDestination::opt(json, "to"),
                revealed_id: None,
                life: false,
            },
            "arrangeTopDeck" => Step::ArrangeCards {
                count: Some(req_int(json, "count")),
                life: false,
                owner: owner_of(json),
                stays_on_top: has(json, "to"),
                at_bottom: opt_bool(json, "atBottom"),
                first_to_deck: false,
            },
            "arrangeTopLife" => Step::ArrangeCards {
                count: Some(req_int(json, "count")),
                life: true,
                owner: owner_of(json),
                stays_on_top: false,
                at_bottom: false,
                first_to_deck: false,
            },
            "arrangeLife" => Step::ArrangeCards {
                count: None,
                life: true,
                owner: owner_of(json),
                stays_on_top: false,
                at_bottom: false,
                first_to_deck: opt_bool(json, "firstToDeck"),
            },
            "trashFaceUpLife" => Step::TrashFaceUpLife,
            "revealFromHand" => Step::RevealFromHand(Aim::read(json, false)),
            "returnEnergy" => Step::ReturnEnergy {
                amount: opt_int(json, "amount").unwrap_or(0),
                owner: owner_of(json),
                active_only: opt_bool(json, "activeOnly"),
                or_more: opt_bool(json, "orMore"),
                returned: 0,
                down_to_opponent: has(json, "downTo"),
                detaches: false,
            },
            "detachEnergy" => Step::ReturnEnergy {
                amount: req_int(json, "amount"),
                owner: TargetOwner::Me,
                active_only: false,
                or_more: false,
                returned: 0,
                down_to_opponent: false,
                detaches: true,
            },
            "trashTopLife" => Step::TrashTopLife {
                target_owner: TargetOwner::from_name(req_str(json, "targetOwner")),
                count: req_int(json, "count"),
                up_to: opt_bool(json, "upTo"),
            },
            "trashLifeDownTo" | "discardDownTo" => {
                Step::TrashDownTo { count: req_int(json, "count"), life: kind == "trashLifeDownTo", owner: owner_of(json) }
            }
            "recoverLife" => Step::RecoverLife { count: req_int(json, "count"), up_to: opt_bool(json, "upTo") },
            "koAll" => Step::KoAll { target: TargetFilter::req(json, "target") },
            "grantKeyword" => Step::GrantKeyword(GrantKeyword {
                aim: Aim::read(json, true),
                keyword: CardKeyword::from_name(req_str(json, "keyword")),
                duration: ModifierDuration::of(json),
                against: TargetFilter::opt(json, "against"),
                attribute: CardAttribute::opt(json, "attribute"),
                count: opt_int(json, "count"),
                ability: opt_obj(json, "ability").map(|ability| Box::new(CardAbility::from_json(ability))),
                or_energy: opt_bool(json, "orEnergy"),
            }),
            "returnFromTrash" => Step::ReturnFromTrash(Aim::read(json, false)),
            "playFromTrash" => Step::PlayFromTrash {
                max_cost: req_int(json, "maxCost"),
                required_trait: opt_str(json, "requiredTrait").map(Text::from),
                required_color: CardColor::opt(json, "requiredColor"),
            },
            "drawThenTrash" => {
                Step::DrawThenTrash { draw_count: req_int(json, "drawCount"), trash_count: req_int(json, "trashCount"), per: Per::opt(json) }
            }
            "moveCards" => Step::MoveCards(MoveCards {
                aim: Aim::read(json, true),
                to: CardDestination::from_name(req_str(json, "to")),
                face_up: opt_bool(json, "faceUp"),
                or_bottom: opt_bool(json, "orBottom"),
                by_opponent: !by_chance(json) && by_opponent(json),
                by_chance: by_chance(json),
                chosen_id: opt_str(json, "chosenId").map(Iid::known),
                from_bottom: opt_bool(json, "fromBottom"),
            }),
            "turnLife" => Step::TurnLife {
                face_up: opt_bool(json, "faceUp"),
                count: opt_int(json, "count").unwrap_or(1),
                all: opt_bool(json, "all"),
                or_bottom: opt_bool(json, "orBottom"),
                from_bottom: opt_bool(json, "fromBottom"),
            },
            "chooseOne" => Step::ChooseOne {
                options: opt_list(json, "options")
                    .iter()
                    .map(|raw| EffectOption { label: req_str(obj(raw), "label").to_string(), effects: steps_from(obj(raw), "effects") })
                    .collect(),
                by_opponent: by_opponent(json),
            },
            "mayDo" => Step::MayDo {
                effects: steps_from(json, "effects"),
                if_done: steps_from(json, "ifDone"),
                otherwise: steps_from(json, "otherwise"),
                by_opponent: by_opponent(json),
            },
            "playCard" => Step::PlayCard {
                aim: Aim::read(json, false),
                rested: opt_bool(json, "rested"),
                chosen_id: opt_str(json, "chosenId").map(Iid::known),
                then: steps_from(json, "then"),
            },
            "withTarget" => Step::WithTarget { aim: Aim::read(json, true), effects: steps_from(json, "effects") },
            "payOrMore" => match Cost::from_json(opt_obj(json, "cost").expect("payOrMore needs a cost")) {
                Cost::Cards(cost) => Step::PayOrMore { cost, max_targets: req_int(json, "maxTargets") },
                _ => panic!("payOrMore needs a cost of cards"),
            },
            "setEnergyActive" => Step::SetEnergyActive { count: req_int(json, "count"), up_to: opt_bool(json, "upTo") },
            "conditional" => Step::Conditional {
                conditions: opt_list(json, "conditions").iter().map(|raw| Condition::from_json(obj(raw))).collect(),
                effects: steps_from(json, "effects"),
                otherwise: steps_from(json, "otherwise"),
            },
            "useAbility" => Step::UseAbility { trigger: AbilityTrigger::from_name(req_str(json, "trigger")) },
            other => panic!("unknown effect step: {other}"),
        }
    }

    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        macro_rules! put {
            ($key:literal, $value:expr) => {
                json.insert($key.into(), $value.into())
            };
        }
        macro_rules! flag {
            ($key:literal, $value:expr) => {
                if $value {
                    json.insert($key.into(), true.into());
                }
            };
        }
        macro_rules! opt {
            ($key:literal, $value:expr) => {
                if let Some(value) = $value {
                    json.insert($key.into(), value.into());
                }
            };
        }
        macro_rules! owner {
            ($owner:expr) => {
                if *$owner != TargetOwner::Me {
                    json.insert("owner".into(), $owner.name().into());
                }
            };
        }
        let aimed = |json: &mut Obj, kind: &str, aim: &Aim| {
            json.insert("kind".into(), kind.into());
            json.insert("target".into(), aim.target.to_json());
            aim.reach(json);
        };
        let stat = |json: &mut Obj, stat: &ModifyStat, kinds: (&str, &str), value_key: &str| {
            json.insert("kind".into(), if stat.value.is_none() { kinds.0 } else { kinds.1 }.into());
            json.insert("target".into(), stat.aim.target.to_json());
            match stat.value {
                None => json.insert("delta".into(), stat.delta.into()),
                Some(value) => json.insert(value_key.into(), value.into()),
            };
            json.insert("duration".into(), stat.duration.name().into());
            stat.aim.reach(json);
            if let Some(per) = &stat.per {
                json.insert("per".into(), per.to_json());
            }
        };
        match self {
            Step::Draw { count, per_trigger_card, up_to_hand, owner, per, up_to } => {
                put!("kind", "draw");
                if up_to_hand.is_none() {
                    put!("count", *count);
                }
                flag!("perTriggerCard", *per_trigger_card);
                opt!("upToHand", *up_to_hand);
                owner!(owner);
                opt!("per", per.as_ref().map(Per::to_json));
                flag!("upTo", *up_to);
            }
            Step::ModifyPower(step) => stat(&mut json, step, ("modifyPower", "setPower"), "power"),
            Step::ModifyCost(step) => stat(&mut json, step, ("modifyCost", "setCost"), "cost"),
            Step::SetBasePower { aim, power, duration, same_as, of_base } => {
                put!("kind", "setBasePower");
                put!("target", aim.target.to_json());
                if same_as.is_none() {
                    put!("power", *power);
                }
                put!("duration", duration.name());
                aim.reach(&mut json);
                if let Some(same) = same_as {
                    json.insert(if *of_base { "sameBaseAs" } else { "sameAs" }.into(), same.to_json());
                }
            }
            Step::Forbid { what, duration, filter, card_types, from_hand } => {
                put!(
                    "kind",
                    match what {
                        Forbidden::Play => "forbidPlay",
                        Forbidden::Block => "forbidBlock",
                        _ => "forbidEffect",
                    }
                );
                if what.is_of_effects() {
                    put!("what", what.name());
                }
                opt!("filter", filter.as_ref().map(TargetFilter::to_json));
                put!("duration", duration.name());
                if !card_types.is_empty() {
                    put!("cardTypes", card_types.iter().map(|t| t.name()).collect::<Vec<_>>());
                }
                flag!("fromHand", *from_hand);
            }
            Step::GuessTopDeck { owner, effects, cost } => {
                put!("kind", "guessTopDeck");
                put!("owner", owner.name());
                put!("effects", steps_json(effects));
                opt!("cost", *cost);
            }
            Step::ModifyCounter { target, delta, value } => {
                put!("kind", "modifyCounter");
                put!("target", target.to_json());
                if *delta != 0 {
                    put!("delta", *delta);
                }
                opt!("value", *value);
            }
            Step::AlsoNamed { names } => {
                put!("kind", "alsoNamed");
                put!("names", names.iter().map(|name| name.to_string()).collect::<Vec<_>>());
            }
            Step::AnyNumberInDeck => {
                put!("kind", "anyNumberInDeck");
            }
            Step::DeckLimit { filter, without } => {
                put!("kind", "deckLimit");
                put!("filter", filter.to_json());
                flag!("without", *without);
            }
            Step::EnergyDeck { size } => {
                put!("kind", "energyDeck");
                put!("size", *size);
            }
            Step::EmptyDeck { rule } => {
                put!("kind", "emptyDeck");
                put!("rule", rule.name());
            }
            Step::FaceUpLife { to } => {
                put!("kind", "faceUpLife");
                put!("to", to.name());
            }
            Step::DealDamage { owner, count, is_certain } => {
                put!("kind", "dealDamage");
                put!("owner", owner.name());
                put!("count", *count);
                flag!("isCertain", *is_certain);
            }
            Step::RevealHand { owner, count, filter, effects } => {
                put!("kind", "revealHand");
                put!("owner", owner.name());
                opt!("count", *count);
                opt!("filter", filter.as_ref().map(TargetFilter::to_json));
                if !effects.is_empty() {
                    put!("effects", steps_json(effects));
                }
            }
            Step::SwapBasePower { first, second, duration, first_id } => {
                put!("kind", "swapBasePower");
                put!("targets", vec![first.to_json(), second.to_json()]);
                put!("duration", duration.name());
                opt!("firstId", first_id.map(Iid::text));
            }
            Step::ExtraTurn => {
                put!("kind", "extraTurn");
            }
            Step::WinMatch => {
                put!("kind", "winMatch");
            }
            Step::PutOff { effects, at } => {
                put!("kind", at.name());
                put!("effects", steps_json(effects));
            }
            Step::OpponentDoes { effects } => {
                put!("kind", "opponentDoes");
                put!("effects", steps_json(effects));
            }
            Step::UseLifeTrigger { target, min_targets } => {
                put!("kind", "useLifeTrigger");
                put!("target", target.to_json());
                if *min_targets != 0 {
                    put!("minTargets", *min_targets);
                }
            }
            Step::KoTarget(aim) => aimed(&mut json, "koTarget", aim),
            Step::BounceToHand(aim) => aimed(&mut json, "bounceToHand", aim),
            Step::BottomDeck(aim) => aimed(&mut json, "bottomDeck", aim),
            Step::RestTarget { aim, or_energy } => {
                aimed(&mut json, "restTarget", aim);
                flag!("orEnergy", *or_energy);
            }
            Step::RestEnergyCards { count, owner, or_more, up_to } => {
                put!("kind", "restEnergyCards");
                put!("owner", owner.name());
                put!("count", *count);
                flag!("orMore", *or_more);
                flag!("upTo", *up_to);
            }
            Step::SetActive(aim) => aimed(&mut json, "setActive", aim),
            Step::AddEnergy { count, active, owner, up_to } => {
                put!("kind", "addEnergy");
                put!("count", *count);
                put!("active", *active);
                owner!(owner);
                flag!("upTo", *up_to);
            }
            Step::AttachRestedEnergy { target, count, max_targets, all_targets, up_to } => {
                put!("kind", "attachRestedEnergy");
                put!("target", target.to_json());
                put!("count", *count);
                if *max_targets != 1 {
                    put!("maxTargets", *max_targets);
                }
                flag!("allTargets", *all_targets);
                flag!("upTo", *up_to);
            }
            Step::AttachEnergy(step) => json = step.to_json(),
            Step::RedirectAttack { target, min_targets } | Step::ActivateEvent { target, min_targets } => {
                put!("kind", if matches!(self, Step::RedirectAttack { .. }) { "redirectAttack" } else { "activateEvent" });
                put!("target", target.to_json());
                if *min_targets > 0 {
                    put!("minTargets", *min_targets);
                }
            }
            Step::SearchTopDeck(step) => {
                put!("kind", if step.look_count.is_none() { "searchDeck" } else { "searchTopDeck" });
                opt!("lookCount", step.look_count);
                put!("filter", step.filter.to_json());
                if step.max_picks != 1 {
                    put!("maxPicks", step.max_picks);
                }
                if step.play {
                    put!("to", "play");
                } else if step.to != CardDestination::Hand {
                    put!("to", step.to.name());
                }
                flag!("faceUp", step.face_up);
                if step.rest != CardDestination::DeckBottom {
                    put!("rest", step.rest.name());
                }
                flag!("rested", step.rested);
                flag!("reveal", step.reveal);
                flag!("orTrash", step.or_trash);
                if !step.if_none.is_empty() {
                    put!("ifNone", steps_json(&step.if_none));
                }
            }
            Step::RevealTopDeck { filter, effects, to, life, .. } => {
                put!("kind", if *life { "revealTopLife" } else { "revealTopDeck" });
                put!("filter", filter.to_json());
                if !effects.is_empty() {
                    put!("effects", steps_json(effects));
                }
                opt!("to", to.map(|to| to.name()));
            }
            Step::ArrangeCards { count, life, owner, stays_on_top, at_bottom, first_to_deck } => {
                put!(
                    "kind",
                    if !life {
                        "arrangeTopDeck"
                    } else if count.is_none() {
                        "arrangeLife"
                    } else {
                        "arrangeTopLife"
                    }
                );
                opt!("count", *count);
                if *stays_on_top {
                    put!("to", "deckTop");
                }
                flag!("atBottom", *at_bottom);
                flag!("firstToDeck", *first_to_deck);
                owner!(owner);
            }
            Step::ArrangeAmong { owner, .. } => {
                put!("kind", "arrangeTopDeck");
                owner!(owner);
            }
            Step::TrashFaceUpLife => {
                put!("kind", "trashFaceUpLife");
            }
            Step::RevealFromHand(aim) => aimed(&mut json, "revealFromHand", aim),
            Step::ReturnEnergy { amount, owner, active_only, or_more, down_to_opponent, detaches, .. } => {
                put!("kind", if *detaches { "detachEnergy" } else { "returnEnergy" });
                if *down_to_opponent {
                    put!("downTo", "opponent");
                } else {
                    put!("amount", *amount);
                }
                owner!(owner);
                flag!("activeOnly", *active_only);
                flag!("orMore", *or_more);
            }
            Step::TrashTopLife { target_owner, count, up_to } => {
                put!("kind", "trashTopLife");
                put!("targetOwner", target_owner.name());
                put!("count", *count);
                flag!("upTo", *up_to);
            }
            Step::TrashDownTo { count, life, owner } => {
                put!("kind", if *life { "trashLifeDownTo" } else { "discardDownTo" });
                put!("count", *count);
                owner!(owner);
            }
            Step::RecoverLife { count, up_to } => {
                put!("kind", "recoverLife");
                put!("count", *count);
                flag!("upTo", *up_to);
            }
            Step::KoAll { target } => {
                put!("kind", "koAll");
                put!("target", target.to_json());
            }
            Step::GrantKeyword(step) => {
                put!("kind", "grantKeyword");
                put!("target", step.aim.target.to_json());
                put!("keyword", step.keyword.name());
                put!("duration", step.duration.name());
                step.aim.reach(&mut json);
                opt!("against", step.against.as_ref().map(TargetFilter::to_json));
                opt!("attribute", step.attribute.map(|a| a.name()));
                opt!("count", step.count);
                opt!("ability", step.ability.as_ref().map(|ability| ability.to_json()));
                flag!("orEnergy", step.or_energy);
            }
            Step::ReturnFromTrash(aim) => aimed(&mut json, "returnFromTrash", aim),
            Step::PlayFromTrash { max_cost, required_trait, required_color } => {
                put!("kind", "playFromTrash");
                put!("maxCost", *max_cost);
                opt!("requiredTrait", required_trait.as_ref().map(|t| t.to_string()));
                opt!("requiredColor", required_color.map(|c| c.name()));
            }
            Step::DrawThenTrash { draw_count, trash_count, per } => {
                put!("kind", "drawThenTrash");
                put!("drawCount", *draw_count);
                put!("trashCount", *trash_count);
                opt!("per", per.as_ref().map(Per::to_json));
            }
            Step::MoveCards(step) => {
                put!("kind", "moveCards");
                put!("target", step.aim.target.to_json());
                put!("to", step.to.name());
                step.aim.reach(&mut json);
                flag!("faceUp", step.face_up);
                flag!("orBottom", step.or_bottom);
                if step.by_opponent {
                    put!("chosenBy", "opponent");
                }
                if step.by_chance {
                    put!("chosenBy", "chance");
                }
                flag!("fromBottom", step.from_bottom);
                opt!("chosenId", step.chosen_id.map(Iid::text));
            }
            Step::TurnLife { face_up, count, all, or_bottom, from_bottom } => {
                put!("kind", "turnLife");
                if *all {
                    put!("all", true);
                } else {
                    put!("count", *count);
                }
                put!("faceUp", *face_up);
                flag!("orBottom", *or_bottom);
                flag!("fromBottom", *from_bottom);
            }
            Step::ChooseOne { options, by_opponent } => {
                put!("kind", "chooseOne");
                let options = options.iter().map(|option| serde_json::json!({"label": option.label, "effects": steps_json(&option.effects)}));
                put!("options", options.collect::<Vec<_>>());
                if *by_opponent {
                    put!("chosenBy", "opponent");
                }
            }
            Step::MayDo { effects, if_done, otherwise, by_opponent } => {
                put!("kind", "mayDo");
                put!("effects", steps_json(effects));
                if !if_done.is_empty() {
                    put!("ifDone", steps_json(if_done));
                }
                if !otherwise.is_empty() {
                    put!("otherwise", steps_json(otherwise));
                }
                if *by_opponent {
                    put!("chosenBy", "opponent");
                }
            }
            Step::PlayCard { aim, rested, chosen_id, then } => {
                put!("kind", "playCard");
                put!("target", aim.target.to_json());
                flag!("rested", *rested);
                aim.reach(&mut json);
                opt!("chosenId", chosen_id.map(Iid::text));
                if !then.is_empty() {
                    put!("then", steps_json(then));
                }
            }
            Step::WithTarget { aim, effects } => {
                aimed(&mut json, "withTarget", aim);
                put!("effects", steps_json(effects));
            }
            Step::PayOrMore { cost, max_targets } => {
                put!("kind", "payOrMore");
                put!("cost", cost.to_json());
                put!("maxTargets", *max_targets);
            }
            Step::SetEnergyActive { count, up_to } => {
                put!("kind", "setEnergyActive");
                put!("count", *count);
                flag!("upTo", *up_to);
            }
            Step::Conditional { conditions, effects, otherwise } => {
                put!("kind", "conditional");
                put!("conditions", conditions.iter().map(Condition::to_json).collect::<Vec<_>>());
                put!("effects", steps_json(effects));
                if !otherwise.is_empty() {
                    put!("otherwise", steps_json(otherwise));
                }
            }
            Step::UseAbility { trigger } => {
                put!("kind", "useAbility");
                put!("trigger", trigger.name());
            }
        }
        J::Object(json)
    }
}

fn card_types(json: &Obj) -> Vec<CardType> {
    let mut all = Vec::new();
    for name in str_list(json, "cardTypes") {
        let value = CardType::from_name(name);
        if !all.contains(&value) {
            all.push(value);
        }
    }
    all
}

/// A cost that is paid with cards.
#[derive(Clone, PartialEq, Debug)]
pub struct CardsCost {
    pub kind: CardsCostKind,
    pub target: TargetFilter,
    pub count: i64,
    pub to: Option<CardDestination>,
    pub delta: i64,
    pub duration: ModifierDuration,
    pub or_energy: bool,
    pub or_more: bool,
    pub face_up: bool,
}

impl CardsCost {
    /// Dart's `on`. It leaves out `orEnergy`, as Dart does.
    pub fn on(&self, target: TargetFilter) -> CardsCost {
        CardsCost { target, or_energy: false, ..self.clone() }
    }

    pub fn paid_with(&self, ids: &[Iid]) -> Step {
        let mut target = TargetFilter::new(self.target.owner, self.target.zone);
        target.or_zone = self.target.or_zone;
        let mut only = Vec::new();
        for id in ids {
            if !only.contains(id) {
                only.push(*id);
            }
        }
        target.only_ids = Some(only);
        CardsCost { count: ids.len() as i64, or_energy: false, or_more: false, ..self.clone() }.step_on(target)
    }

    pub fn step(&self) -> Step {
        self.step_on(self.target.clone())
    }

    pub fn step_on(&self, target: TargetFilter) -> Step {
        let aim = Aim::new(target, self.count, self.count);
        match self.kind {
            CardsCostKind::MoveCards => Step::MoveCards(MoveCards {
                aim,
                to: self.to.unwrap_or(CardDestination::Trash),
                face_up: self.face_up,
                or_bottom: false,
                by_opponent: false,
                by_chance: false,
                chosen_id: None,
                from_bottom: false,
            }),
            CardsCostKind::RestCards => Step::RestTarget { aim, or_energy: self.or_energy },
            CardsCostKind::KoCards => Step::KoTarget(aim),
            CardsCostKind::RevealFromHand => Step::RevealFromHand(aim),
            CardsCostKind::ModifyPower => Step::ModifyPower(ModifyStat { aim, delta: self.delta, duration: self.duration, per: None, value: None }),
        }
    }

    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        json.insert("kind".into(), self.kind.name().into());
        json.insert(if self.kind == CardsCostKind::RevealFromHand { "filter" } else { "target" }.into(), self.target.to_json());
        json.insert("count".into(), self.count.into());
        if let Some(to) = self.to {
            json.insert("to".into(), to.name().into());
        }
        if self.or_energy {
            json.insert("orEnergy".into(), true.into());
        }
        if self.or_more {
            json.insert("orMore".into(), true.into());
        }
        if self.face_up {
            json.insert("faceUp".into(), true.into());
        }
        if self.kind == CardsCostKind::ModifyPower {
            json.insert("delta".into(), self.delta.into());
            json.insert("duration".into(), self.duration.name().into());
        }
        J::Object(json)
    }
}

/// What an ability costs.
#[derive(Clone, PartialEq, Debug)]
pub enum Cost {
    RestEnergy { amount: i64, or_more: bool },
    RestSelf,
    TrashFromHand { count: i64, filter: Option<TargetFilter>, or_more: bool },
    ReturnEnergy { amount: i64, choice: bool, active_only: bool, or_more: bool, detaches: bool },
    Cards(CardsCost),
    TrashSelf,
    TakeLife { count: i64, all: bool, or_bottom: bool },
    TrashLife { count: i64, all: bool, or_bottom: bool },
    AttachEnergy(AttachEnergy),
    TurnLife { count: i64, face_up: bool, or_bottom: bool },
}

impl Cost {
    pub fn from_json(json: &Obj) -> Cost {
        let kind = req_str(json, "kind");
        let cards = |kind: CardsCostKind, target_key: &str| CardsCost {
            kind,
            target: TargetFilter::req(json, target_key),
            count: req_int(json, "count"),
            to: CardDestination::opt(json, "to"),
            delta: 0,
            duration: ModifierDuration::ThisTurn,
            or_energy: opt_bool(json, "orEnergy"),
            or_more: opt_bool(json, "orMore"),
            face_up: opt_bool(json, "faceUp"),
        };
        match kind {
            "restEnergy" | "restDon" => Cost::RestEnergy { amount: req_int(json, "amount"), or_more: opt_bool(json, "orMore") },
            "restSelf" => Cost::RestSelf,
            "trashFromHand" => {
                Cost::TrashFromHand { count: req_int(json, "count"), filter: TargetFilter::opt(json, "filter"), or_more: opt_bool(json, "orMore") }
            }
            "returnEnergy" | "donMinus" => Cost::ReturnEnergy {
                amount: req_int(json, "amount"),
                choice: opt_bool(json, "choice"),
                active_only: opt_bool(json, "activeOnly"),
                or_more: opt_bool(json, "orMore"),
                detaches: false,
            },
            "detachEnergy" => {
                Cost::ReturnEnergy { amount: req_int(json, "amount"), choice: false, active_only: false, or_more: false, detaches: true }
            }
            "moveCards" | "restCards" | "koCards" => Cost::Cards(cards(CardsCostKind::from_name(kind), "target")),
            "revealFromHand" => Cost::Cards(CardsCost {
                to: None,
                or_energy: false,
                face_up: false,
                ..cards(CardsCostKind::RevealFromHand, "filter")
            }),
            "modifyPower" => Cost::Cards(CardsCost {
                kind: CardsCostKind::ModifyPower,
                target: TargetFilter::req(json, "target"),
                count: opt_int(json, "count").unwrap_or(1),
                to: None,
                delta: req_int(json, "delta"),
                duration: ModifierDuration::from_name(req_str(json, "duration")),
                or_energy: false,
                or_more: false,
                face_up: false,
            }),
            "trashSelf" => Cost::TrashSelf,
            "takeLife" => {
                Cost::TakeLife { count: opt_int(json, "count").unwrap_or(1), all: opt_bool(json, "all"), or_bottom: opt_bool(json, "orBottom") }
            }
            "trashLife" => {
                Cost::TrashLife { count: opt_int(json, "count").unwrap_or(1), all: opt_bool(json, "all"), or_bottom: opt_bool(json, "orBottom") }
            }
            "turnLife" => {
                Cost::TurnLife { count: req_int(json, "count"), face_up: opt_bool(json, "faceUp"), or_bottom: opt_bool(json, "orBottom") }
            }
            "attachEnergy" => Cost::AttachEnergy(AttachEnergy::read(json, 1, false)),
            other => panic!("unknown cost: {other}"),
        }
    }

    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        macro_rules! put {
            ($key:literal, $value:expr) => {
                json.insert($key.into(), $value.into())
            };
        }
        macro_rules! flag {
            ($key:literal, $value:expr) => {
                if $value {
                    json.insert($key.into(), true.into());
                }
            };
        }
        match self {
            Cost::RestEnergy { amount, or_more } => {
                put!("kind", "restEnergy");
                put!("amount", *amount);
                flag!("orMore", *or_more);
            }
            Cost::RestSelf => {
                put!("kind", "restSelf");
            }
            Cost::TrashFromHand { count, filter, or_more } => {
                put!("kind", "trashFromHand");
                put!("count", *count);
                if let Some(filter) = filter {
                    put!("filter", filter.to_json());
                }
                flag!("orMore", *or_more);
            }
            Cost::ReturnEnergy { amount, choice, active_only, or_more, detaches } => {
                put!("kind", if *detaches { "detachEnergy" } else { "returnEnergy" });
                put!("amount", *amount);
                flag!("choice", *choice);
                flag!("activeOnly", *active_only);
                flag!("orMore", *or_more);
            }
            Cost::Cards(cost) => return cost.to_json(),
            Cost::TrashSelf => {
                put!("kind", "trashSelf");
            }
            Cost::TakeLife { count, all, or_bottom } | Cost::TrashLife { count, all, or_bottom } => {
                put!("kind", if matches!(self, Cost::TakeLife { .. }) { "takeLife" } else { "trashLife" });
                if *all {
                    put!("all", true);
                } else {
                    put!("count", *count);
                }
                flag!("orBottom", *or_bottom);
            }
            Cost::AttachEnergy(step) => {
                let mut json = step.to_json();
                json.shift_remove("minTargets");
                return J::Object(json);
            }
            Cost::TurnLife { count, face_up, or_bottom } => {
                put!("kind", "turnLife");
                put!("count", *count);
                put!("faceUp", *face_up);
                flag!("orBottom", *or_bottom);
            }
        }
        J::Object(json)
    }
}

impl Cost {
    /// Dart's `ReturnEnergyCost.isChosen`.
    pub fn energy_is_chosen(&self) -> bool {
        match self {
            Cost::ReturnEnergy { choice, active_only, or_more, detaches, .. } => *or_more || *detaches || *choice && !*active_only,
            _ => false,
        }
    }
}

/// What Dart's `TargetedEffect` says of a step.
pub struct Targeted<'a> {
    pub target: &'a TargetFilter,
    pub max: i64,
    pub min: i64,
    pub all: bool,
}

impl Step {
    /// The cards that this step is about, if it is one of Dart's
    /// `TargetedEffect`.
    pub fn targeted(&self) -> Option<Targeted<'_>> {
        fn of(aim: &Aim) -> Targeted<'_> {
            Targeted { target: &aim.target, max: aim.max, min: aim.min, all: aim.all }
        }
        fn one(target: &TargetFilter, min: i64) -> Targeted<'_> {
            Targeted { target, max: 1, min, all: false }
        }
        Some(match self {
            Step::MoveCards(MoveCards { aim, .. })
            | Step::PlayCard { aim, .. }
            | Step::WithTarget { aim, .. }
            | Step::SetBasePower { aim, .. }
            | Step::ModifyPower(ModifyStat { aim, .. })
            | Step::ModifyCost(ModifyStat { aim, .. })
            | Step::KoTarget(aim)
            | Step::BounceToHand(aim)
            | Step::BottomDeck(aim)
            | Step::RestTarget { aim, .. }
            | Step::SetActive(aim)
            | Step::RevealFromHand(aim)
            | Step::GrantKeyword(GrantKeyword { aim, .. })
            | Step::ReturnFromTrash(aim) => of(aim),
            Step::PayOrMore { cost, max_targets } => Targeted { target: &cost.target, max: *max_targets, min: cost.count, all: false },
            Step::SwapBasePower { first, second, first_id, .. } => match first_id {
                None => one(first, 0),
                Some(_) => one(second, 1),
            },
            Step::UseLifeTrigger { target, min_targets } | Step::RedirectAttack { target, min_targets } | Step::ActivateEvent { target, min_targets } => {
                one(target, *min_targets)
            }
            _ => return None,
        })
    }
}
