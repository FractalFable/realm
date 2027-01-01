//! `CardDefinition` and `CardCatalog` of `card_catalog.dart`, as far as a
//! match needs them. Dart has checked the cards.

use std::collections::HashMap;
use std::rc::Rc;

use crate::ability::{CardAbility, ContinuousStep, TurnEvent};
use crate::cards::*;
use crate::filter::*;
use crate::json::*;
use crate::rules::GameRules;
use crate::steps::{CardDestination, EmptyDeck, Step};

/// A card of the catalog by its place in it.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug, PartialOrd, Ord)]
pub struct CardId(pub u16);

#[derive(Debug)]
pub struct CardDef {
    pub index: CardId,
    pub id: Text,
    pub name: Text,
    pub name_with_id: String,
    /// The ID as it is printed, without what tells printings apart.
    pub printed_id: String,
    pub ctype: CardType,
    pub colors: Vec<CardColor>,
    pub cost: Option<i64>,
    pub power: Option<i64>,
    pub life: Option<i64>,
    pub counter: i64,
    pub attributes: Vec<CardAttribute>,
    pub traits: Vec<Text>,
    pub keywords: Vec<CardKeyword>,
    keyword_bits: u64,
    pub abilities: Vec<Rc<CardAbility>>,
    /// The name, and those of `alsoNamed`.
    pub names: Vec<Text>,
    pub has_life_trigger: bool,
    pub has_effect: bool,
    abilities_for: Vec<Vec<Rc<CardAbility>>>,
    pub continuous_abilities: Vec<Rc<CardAbility>>,
    /// The same by [`ContinuousStep`]. One that changes costs and something
    /// else is in two of them.
    pub continuous_by_steps: Vec<Vec<Rc<CardAbility>>>,
}

fn within(value: Option<i64>, min: Option<i64>, max: Option<i64>) -> bool {
    min.is_none() && max.is_none() || value.is_some_and(|value| value >= min.unwrap_or(value) && value <= max.unwrap_or(value))
}

impl CardDef {
    fn from_json(json: &Obj, index: CardId) -> CardDef {
        let id: Text = req_str(json, "id").trim().to_uppercase().into();
        let name: Text = req_str(json, "name").trim().into();
        let ctype = CardType::from_name(req_str(json, "type"));
        let keywords: Vec<CardKeyword> = str_list(json, "keywords").map(CardKeyword::from_name).collect();
        let abilities: Vec<Rc<CardAbility>> =
            opt_list(json, "abilities").iter().map(|raw| Rc::new(CardAbility::from_json(obj(raw)))).collect();
        let effect_text = opt_str(json, "effectText").unwrap_or("");
        let trigger_text = opt_str(json, "triggerText").unwrap_or("");
        let abilities_for: Vec<Vec<Rc<CardAbility>>> = AbilityTrigger::ALL
            .iter()
            .map(|trigger| {
                let mut found = Vec::new();
                for ability in &abilities {
                    if ability.trigger == *trigger {
                        found.push(ability.clone());
                    }
                    if ability.or_trigger == Some(*trigger) {
                        found.push(Rc::new(ability.other().unwrap()));
                    }
                }
                found
            })
            .collect();
        let mut names = vec![name.clone()];
        for ability in &abilities {
            for effect in &ability.effects {
                if let Step::AlsoNamed { names: more } = effect {
                    names.extend(more.iter().cloned());
                }
            }
        }
        let continuous_abilities: Vec<Rc<CardAbility>> =
            abilities.iter().filter(|ability| ability.trigger == AbilityTrigger::Continuous).cloned().collect();
        let printed_id = id.split('+').next().unwrap().to_string();
        CardDef {
            index,
            name_with_id: format!("{name} ({printed_id})"),
            printed_id,
            id,
            name,
            ctype,
            colors: str_list(json, "colors").map(|color| CardColor::from_name(&color.trim().to_lowercase())).collect(),
            cost: opt_int(json, "cost"),
            power: opt_int(json, "power"),
            life: opt_int(json, "life"),
            counter: opt_int(json, "counter").unwrap_or(0),
            attributes: str_list(json, "attributes").map(CardAttribute::from_name).collect(),
            traits: str_list(json, "traits").map(Text::from).collect(),
            keyword_bits: keywords.iter().fold(0, |bits, keyword| bits | keyword.bit()),
            keywords,
            names,
            has_life_trigger: !trigger_text.trim().is_empty() || !abilities_for[AbilityTrigger::LifeTrigger as usize].is_empty(),
            has_effect: !effect_text.trim().is_empty()
                || keyword_count(json) > 0
                || abilities.iter().any(|ability| ability.trigger != AbilityTrigger::LifeTrigger),
            continuous_by_steps: ContinuousStep::ALL
                .iter()
                .map(|step| continuous_abilities.iter().filter(|ability| ability.continuous_steps().contains(step)).cloned().collect())
                .collect(),
            continuous_abilities,
            abilities_for,
            abilities,
        }
    }

    pub fn has_keyword(&self, keyword: CardKeyword) -> bool {
        self.keyword_bits & keyword.bit() != 0
    }

    pub fn abilities_for(&self, trigger: AbilityTrigger) -> &[Rc<CardAbility>] {
        &self.abilities_for[trigger as usize]
    }

    pub fn has_ability_for(&self, trigger: AbilityTrigger) -> bool {
        self.abilities.iter().any(|ability| ability.trigger == trigger || ability.or_trigger == Some(trigger))
    }

    /// The rules that the card itself brings, such as another name.
    pub fn rules(&self) -> impl Iterator<Item = &Step> {
        self.abilities.iter().flat_map(|ability| &ability.effects).filter(|effect| {
            matches!(
                effect,
                Step::AlsoNamed { .. }
                    | Step::AnyNumberInDeck
                    | Step::DeckLimit { .. }
                    | Step::EnergyDeck { .. }
                    | Step::EmptyDeck { .. }
                    | Step::FaceUpLife { .. }
            )
        })
    }

    fn has_trait_with(&self, text: &str) -> bool {
        self.traits.iter().any(|t| t.contains(text))
    }

    /// Whether what is printed on the card fits `filter`.
    pub fn fits(&self, filter: &TargetFilter, more_attributes: &[CardAttribute]) -> bool {
        let has_attribute = |attribute: CardAttribute| self.attributes.contains(&attribute) || more_attributes.contains(&attribute);
        if !filter.card_types.is_empty() && !filter.card_types.contains(&self.ctype)
            || filter.required_color.is_some_and(|color| !self.colors.contains(&color))
            || filter.required_trait.as_ref().is_some_and(|wanted| !self.traits.contains(wanted))
            || !filter.any_traits.is_empty() && !self.traits.iter().any(|t| filter.any_traits.contains(t))
            || !filter.names.is_empty() && !self.names.iter().any(|name| filter.names.contains(name))
            || !filter.excluded_names.is_empty() && self.names.iter().any(|name| filter.excluded_names.contains(name))
            || !filter.without_colors.is_empty() && filter.without_colors.iter().any(|color| self.colors.contains(color))
            || filter.required_attribute.is_some_and(|attribute| !has_attribute(attribute))
            || filter.has_life_trigger.is_some_and(|wanted| self.has_life_trigger != wanted)
            || filter.without_effect && self.has_effect
            || filter.without_counter && self.counter > 0
            || filter.without_trigger.is_some_and(|trigger| !self.abilities_for(trigger).is_empty())
            || filter.without_attribute.is_some_and(has_attribute)
            || filter.multicolored && self.colors.len() < 2
        {
            return false;
        }
        if filter.trait_contains.as_ref().is_some_and(|text| !self.has_trait_with(text)) {
            return false;
        }
        if filter.without_trait_contains.as_ref().is_some_and(|text| self.has_trait_with(text)) {
            return false;
        }
        within(self.cost, filter.min_base_cost, filter.max_base_cost)
    }
}

fn keyword_count(json: &Obj) -> usize {
    opt_list(json, "keywords").len()
}

pub struct Catalog {
    /// The base IDs of cards that no deck may have, and of those that it may
    /// have fewer of, with how many.
    pub banned: std::collections::HashSet<String>,
    pub restricted: HashMap<String, i64>,
    pub cards: Vec<CardDef>,
    by_id: HashMap<String, CardId>,
    pub rules: GameRules,
    /// Whether any card asks whether a hand was trashed this turn.
    pub remembers_trashed_hands: bool,
    /// What of a turn any card asks for.
    pub remembers: Vec<TurnEvent>,
    pub has_continuous_abilities: bool,
    /// The keywords that cards have or can give, as bits.
    keywords_in_use: u64,
    /// The triggers that abilities have, as bits.
    triggers_in_use: u64,
}

/// `steps` and all steps within them. Dart's `CardDefinition.allSteps`.
pub fn all_steps<'a>(steps: &'a [Step], found: &mut Vec<&'a Step>) {
    for step in steps {
        found.push(step);
        match step {
            Step::Conditional { effects, otherwise, .. } => {
                all_steps(effects, found);
                all_steps(otherwise, found);
            }
            Step::ChooseOne { options, .. } => options.iter().for_each(|option| all_steps(&option.effects, found)),
            Step::RevealTopDeck { effects, .. }
            | Step::GuessTopDeck { effects, .. }
            | Step::RevealHand { effects, .. }
            | Step::PutOff { effects, .. }
            | Step::OpponentDoes { effects }
            | Step::WithTarget { effects, .. } => all_steps(effects, found),
            Step::SearchTopDeck(search) => all_steps(&search.if_none, found),
            Step::PlayCard { then, .. } => all_steps(then, found),
            Step::MayDo { effects, if_done, otherwise, .. } => {
                all_steps(effects, found);
                all_steps(if_done, found);
                all_steps(otherwise, found);
            }
            _ => {}
        }
    }
}

fn turn_events_in(json: &J, found: &mut Vec<TurnEvent>) {
    match json {
        J::Object(map) => {
            if let (Some("happenedThisTurn"), Some(what)) = (map.get("kind").and_then(J::as_str), map.get("what").and_then(J::as_str)) {
                let event = TurnEvent::from_name(what);
                if !found.contains(&event) {
                    found.push(event);
                }
            } else {
                map.values().for_each(|value| turn_events_in(value, found));
            }
        }
        J::Array(list) => list.iter().for_each(|item| turn_events_in(item, found)),
        _ => {}
    }
}

impl Catalog {
    /// Reads what `CardCatalog.toJson` wrote, with the rules.
    pub fn from_json(json: &Obj) -> Catalog {
        let mut cards = Vec::new();
        let mut by_id = HashMap::new();
        let mut remembers = Vec::new();
        let mut remembers_trashed_hands = false;
        let mut banned = std::collections::HashSet::new();
        let mut restricted: HashMap<String, i64> = HashMap::new();
        for pack in opt_list(json, "packs") {
            banned.extend(str_list(obj(pack), "bannedBaseIds").map(crate::deck::base_id));
            for (id, most) in opt_obj(obj(pack), "restrictedBaseIds").into_iter().flatten() {
                let most = most.as_i64().expect("a number of copies");
                let known = restricted.entry(crate::deck::base_id(id)).or_insert(most);
                *known = most.min(*known);
            }
            for raw in opt_list(obj(pack), "cards") {
                let card = CardDef::from_json(obj(raw), CardId(cards.len() as u16));
                let abilities = &obj(raw).get("abilities").cloned().unwrap_or(J::Null);
                turn_events_in(abilities, &mut remembers);
                remembers_trashed_hands |= abilities.to_string().contains("\"handTrashedThisTurn\"");
                by_id.insert(card.id.to_string(), card.index);
                cards.push(card);
            }
        }
        let (mut keywords_in_use, mut triggers_in_use) = (0, 0);
        for card in &cards {
            keywords_in_use |= card.keyword_bits;
            for ability in &card.abilities {
                triggers_in_use |= ability.trigger.bit() | ability.or_trigger.map_or(0, |trigger| trigger.bit());
                let mut steps = Vec::new();
                all_steps(&ability.effects, &mut steps);
                for step in steps {
                    if let Step::GrantKeyword(grant) = step {
                        keywords_in_use |= grant.keyword.bit();
                        triggers_in_use |= grant.ability.as_ref().map_or(0, |given| given.trigger.bit());
                    }
                }
            }
        }
        Catalog {
            banned,
            restricted,
            has_continuous_abilities: cards.iter().any(|card| !card.continuous_abilities.is_empty()),
            cards,
            by_id,
            rules: {
                let mut rules = GameRules::from_json(obj(&json["rules"]));
                // Dart's `GameWords.withEnergy`: the pack's word wins.
                if let Some(label) = opt_str(json, "resourceLabel") {
                    rules.energy_word = label.to_string();
                }
                rules
            },
            remembers_trashed_hands,
            remembers,
            keywords_in_use,
            triggers_in_use,
        }
    }

    pub fn find(&self, id: &str) -> Option<&CardDef> {
        self.by_id.get(id).map(|index| &self.cards[index.0 as usize])
    }

    pub fn require(&self, id: &str) -> &CardDef {
        self.find(id).unwrap_or_else(|| panic!("unknown card: {id}"))
    }

    pub fn card(&self, index: CardId) -> &CardDef {
        &self.cards[index.0 as usize]
    }

    /// The costs that cards here have, from the lowest.
    pub fn costs(&self) -> Vec<i64> {
        let mut costs: Vec<i64> = self.cards.iter().filter_map(|card| card.cost).collect();
        costs.sort();
        costs.dedup();
        costs
    }

    pub fn uses_keyword(&self, keyword: CardKeyword) -> bool {
        self.keywords_in_use & keyword.bit() != 0
    }

    pub fn can_silence(&self) -> bool {
        self.uses_keyword(CardKeyword::Silenced)
    }

    pub fn uses_trigger(&self, trigger: AbilityTrigger) -> bool {
        self.triggers_in_use & trigger.bit() != 0
    }

    pub fn energy_of(&self, leader: &CardDef) -> i64 {
        leader.rules().find_map(|rule| if let Step::EnergyDeck { size } = rule { Some(*size) } else { None }).unwrap_or(self.rules.max_energy)
    }

    pub fn empty_deck_of(&self, leader: &CardDef) -> EmptyDeck {
        leader.rules().find_map(|rule| if let Step::EmptyDeck { rule } = rule { Some(*rule) } else { None }).unwrap_or(self.rules.empty_deck)
    }

    pub fn hand_from_face_up_life(&self, leader: &CardDef) -> CardDestination {
        leader.rules().find_map(|rule| if let Step::FaceUpLife { to } = rule { Some(*to) } else { None }).unwrap_or(CardDestination::Hand)
    }
}
