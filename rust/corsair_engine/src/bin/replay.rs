//! Replays what `packages/corsair_core/tool/record_matches.dart` wrote, and
//! says where this engine differs from Dart. See `PARITY.md`.

use std::io::{BufRead, BufReader};

use corsair_engine::ability::CardAbility;
use corsair_engine::json::*;

fn main() {
    let path = std::env::args().nth(1).expect("usage: replay <matches.jsonl>");
    let file = BufReader::new(std::fs::File::open(&path).expect("cannot open the file"));
    let mut lines = file.lines();
    let head: J = serde_json::from_str(&lines.next().expect("empty file").unwrap()).unwrap();
    let catalog = obj(&obj(&head)["catalog"]);

    // Every ability must come back as the JSON that Dart wrote.
    let (mut abilities, mut wrong) = (0, 0);
    for pack in opt_list(catalog, "packs") {
        for card in opt_list(obj(pack), "cards") {
            for raw in opt_list(obj(card), "abilities") {
                abilities += 1;
                let back = CardAbility::from_json(obj(raw)).to_json();
                if &back != raw {
                    wrong += 1;
                    if wrong <= 5 {
                        println!("{}: ability differs\n  dart: {raw}\n  rust: {back}", req_str(obj(card), "id"));
                    }
                }
            }
        }
    }
    println!("abilities read and written back: {abilities}, different: {wrong}");
}
