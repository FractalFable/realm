//! Whether a deck may be played: Dart's `validateDeck` of `deck.dart` and
//! `validateFreeDeck` of `match_terms.dart`, with the same issues in the same
//! order and the same words. Formats are not here: a match asks for none.

use crate::cards::CardType;
use crate::catalog::{CardDef, Catalog};
use crate::engine::DeckList;
use crate::filter::TargetFilter;
use crate::steps::Step;

/// Dart's `minFreeDeckSize`.
pub const MIN_FREE_DECK_SIZE: i64 = 20;

/// What is wrong with a deck. Dart's `DeckValidationIssue`, with the name of
/// its `DeckIssueCode`.
#[derive(Clone, PartialEq, Eq, Debug)]
pub struct DeckIssue {
    pub code: &'static str,
    pub message: String,
    pub card: Option<String>,
}

fn issue(code: &'static str, card: Option<&str>, message: String) -> DeckIssue {
    DeckIssue { code, message, card: card.map(str::to_string) }
}

/// Dart's `normalizeBaseCardId`.
pub fn base_id(id: &str) -> String {
    let trimmed = id.trim().to_uppercase();
    match trimmed.find('_') {
        Some(at) => trimmed[..at].to_string(),
        None => trimmed,
    }
}

/// Dart's `CardCatalog[]`: the card with this ID, however it is written.
fn lookup<'a>(catalog: &'a Catalog, id: &str) -> Option<&'a CardDef> {
    catalog.find(id).or_else(|| catalog.find(&id.trim().to_uppercase()))
}

fn is_within(value: Option<i64>, min: Option<i64>, max: Option<i64>) -> bool {
    min.is_none() && max.is_none() || value.is_some_and(|value| value >= min.unwrap_or(value) && value <= max.unwrap_or(value))
}

/// Whether the card is printed as `filter` says, also its power.
fn is_printed_as(card: &CardDef, filter: &TargetFilter) -> bool {
    card.fits(filter, &[])
        && is_within(card.power, filter.min_base_power, filter.max_base_power)
        && (filter.any_of.is_empty() || filter.any_of.iter().any(|one| is_printed_as(card, one)))
}

impl Catalog {
    /// How many copies of the card with the base ID `base` a deck may have.
    pub fn max_copies_for(&self, base: &str) -> i64 {
        let normalized = base_id(base);
        if self.banned.contains(&normalized) {
            return 0;
        }
        self.restricted.get(&normalized).copied().unwrap_or_else(|| {
            let is_unlimited = lookup(self, &normalized).is_some_and(|card| card.rules().any(|rule| matches!(rule, Step::AnyNumberInDeck)));
            if is_unlimited {
                self.rules.max_deck_size
            } else {
                self.rules.copies
            }
        })
    }

    /// Whether a deck may only have `card` if its colors are those of
    /// `leader`.
    pub fn allows_colors(&self, card: &CardDef, leader: &CardDef) -> bool {
        !self.rules.leader_colors || card.colors.iter().all(|color| leader.colors.contains(color))
    }
}

/// Whether the deck of the Leader `leader` may hold `card`, whatever its
/// colors.
fn allows_in_deck(leader: &CardDef, card: &CardDef) -> bool {
    leader.rules().all(|rule| match rule {
        Step::DeckLimit { filter, without } => is_printed_as(card, filter) != *without,
        _ => true,
    })
}

/// What keeps `deck` from being played by the rules of the game.
pub fn validate_deck(deck: &DeckList, catalog: &Catalog) -> Vec<DeckIssue> {
    let word = &catalog.rules.leader_word;
    let mut issues = Vec::new();
    let leader = lookup(catalog, &deck.leader_id);
    match leader {
        None => issues.push(issue("unknownCard", Some(&deck.leader_id), format!("{word} \"{}\" does not exist in catalog.", deck.leader_id))),
        Some(leader) if leader.ctype != CardType::Leader => {
            issues.push(issue("invalidLeaderType", Some(&deck.leader_id), format!("\"{}\" is not a {word} card.", deck.leader_id)));
        }
        Some(leader) => {
            if catalog.max_copies_for(&base_id(&leader.id)) == 0 {
                issues.push(issue("bannedCard", Some(&leader.id), format!("{word} \"{}\" is banned.", leader.id)));
            }
        }
    }
    let mut total = 0;
    let mut copies: Vec<(String, i64)> = Vec::new();
    for (id, count) in &deck.main_deck {
        if *count <= 0 {
            issues.push(issue("nonPositiveCount", Some(id), format!("Entry count for \"{id}\" must be positive.")));
            continue;
        }
        total += count;
        let Some(card) = lookup(catalog, id) else {
            issues.push(issue("unknownCard", Some(id), format!("Card \"{id}\" does not exist in catalog.")));
            continue;
        };
        if card.ctype == CardType::Leader {
            issues.push(issue("leaderInMainDeck", Some(&card.id), format!("{word} \"{}\" cannot be placed in the main deck.", card.id)));
        }
        if let Some(leader) = leader {
            if leader.ctype == CardType::Leader && !catalog.allows_colors(card, leader) {
                issues.push(issue("colorMismatch", Some(&card.id), format!("\"{}\" color(s) do not match {word} \"{}\".", card.id, leader.id)));
            }
            if !allows_in_deck(leader, card) {
                issues.push(issue("notAllowedByLeader", Some(&card.id), format!("{word} \"{}\" does not allow \"{}\" in its deck.", leader.id, card.id)));
            }
        }
        let base = base_id(&card.id);
        match copies.iter_mut().find(|(known, _)| *known == base) {
            Some((_, sum)) => *sum += count,
            None => copies.push((base, *count)),
        }
    }
    for (base, found) in &copies {
        let most = catalog.max_copies_for(base);
        if most == 0 {
            issues.push(issue("bannedCard", Some(base), format!("Card \"{base}\" is banned.")));
        } else if *found > most {
            issues.push(issue("copyLimitExceeded", Some(base), format!("Card \"{base}\" has {found} copies (max {most} allowed).")));
        }
    }
    let (least, most) = (catalog.rules.min_deck_size, catalog.rules.max_deck_size);
    if total < least || total > most {
        let size = if least == most { least.to_string() } else { format!("{least} to {most}") };
        issues.push(issue("wrongMainDeckSize", None, format!("Main deck has {total} cards (must be {size}).")));
    } else if let Some(life) = leader.and_then(|leader| leader.life) {
        let dealt = catalog.rules.dealt(life);
        if dealt >= total {
            issues.push(issue(
                "wrongMainDeckSize",
                Some(&deck.leader_id),
                format!("Main deck has {total} cards, but a player with {word} \"{}\" gets {dealt} before the first turn.", deck.leader_id),
            ));
        }
    }
    issues
}

/// What keeps `deck` from being played where any cards may be together
/// (`MatchTerms.freeDecks`).
pub fn validate_free_deck(deck: &DeckList, catalog: &Catalog) -> Vec<DeckIssue> {
    const ONLY_FOR_FULL_DECKS: [&str; 5] = ["wrongMainDeckSize", "colorMismatch", "notAllowedByLeader", "copyLimitExceeded", "bannedCard"];
    let size = deck.main_deck_count();
    let least = MIN_FREE_DECK_SIZE.min(catalog.rules.min_deck_size);
    let dealt = catalog.rules.dealt(lookup(catalog, &deck.leader_id).and_then(|leader| leader.life).unwrap_or(0));
    let mut issues: Vec<DeckIssue> = validate_deck(deck, catalog).into_iter().filter(|issue| !ONLY_FOR_FULL_DECKS.contains(&issue.code)).collect();
    if size < least {
        issues.push(issue("wrongMainDeckSize", None, format!("Main deck has {size} cards (must be at least {least}).")));
    } else if size <= dealt {
        issues.push(issue("wrongMainDeckSize", None, format!("Main deck has {size} cards, but a player gets {dealt} before the first turn.")));
    }
    issues
}
