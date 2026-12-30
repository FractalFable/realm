//! Which abilities and steps of the cards a replay has reached, so that the
//! comparison with Dart can say what it has not seen. Only built with the
//! feature `coverage`: a match that is played for real pays nothing for it.

#[cfg(feature = "coverage")]
mod on {
    use std::cell::RefCell;
    use std::collections::{BTreeMap, BTreeSet};

    #[derive(Default)]
    pub struct Coverage {
        /// The ID of a card and of one of its abilities.
        pub abilities: BTreeSet<(String, String)>,
        /// How often each kind of step, cost and condition was reached.
        pub parts: BTreeMap<String, usize>,
    }

    thread_local! {
        static SEEN: RefCell<Coverage> = RefCell::new(Coverage::default());
    }

    pub fn ability(card: &str, ability: &str) {
        SEEN.with(|seen| {
            let mut seen = seen.borrow_mut();
            if !seen.abilities.contains(&(card.to_string(), ability.to_string())) {
                seen.abilities.insert((card.to_string(), ability.to_string()));
            }
        });
    }

    pub fn part(group: &str, json: &serde_json::Value) {
        let kind = json.get("kind").and_then(|kind| kind.as_str()).unwrap_or("?");
        SEEN.with(|seen| *seen.borrow_mut().parts.entry(format!("{group} {kind}")).or_default() += 1);
    }

    pub fn take() -> Coverage {
        SEEN.with(|seen| std::mem::take(&mut *seen.borrow_mut()))
    }
}

#[cfg(feature = "coverage")]
pub use on::*;

/// Notes that the ability `$ability` of the card `$card` has happened.
#[macro_export]
macro_rules! seen_ability {
    ($card:expr, $ability:expr) => {
        #[cfg(feature = "coverage")]
        $crate::coverage::ability(&$card, &$ability);
    };
}

/// Notes that a step, cost or condition was reached. `$json` is only worked
/// out with the feature.
#[macro_export]
macro_rules! seen_part {
    ($group:expr, $json:expr) => {
        #[cfg(feature = "coverage")]
        $crate::coverage::part($group, &$json);
    };
}
