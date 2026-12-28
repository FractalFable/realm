/// Pure-Dart resource-based card battle catalog, deck validator, rules engine,
/// hidden-information projector, replay runner, starter pack, solo bot, and
/// meta simulator.
library;

export 'src/ability.dart';
export 'src/bot_network.dart';
export 'src/bot_style.dart';
export 'src/bot_thoughts.dart';
export 'src/card_catalog.dart';
export 'src/card_facts.dart';
export 'src/card_fit.dart';
export 'src/card_lists.dart';
export 'src/deck.dart';
export 'src/deck_forge.dart';
export 'src/ex02_pack.dart';
export 'src/game_engine.dart';
export 'src/game_rules.dart';
export 'src/game_state.dart' hide StateNotes;
export 'src/game_words.dart';
export 'src/json_fields.dart';
export 'src/learning/built_in_paths.dart';
export 'src/learning/learning_idea.dart';
export 'src/learning/learning_path.dart';
export 'src/learning/learning_progress.dart';
export 'src/match_log_review.dart';
export 'src/match_record.dart';
export 'src/match_review.dart';
export 'src/match_rules.dart';
export 'src/match_terms.dart';
export 'src/planning_bot.dart';
export 'src/played_result.dart';
export 'src/projector.dart';
export 'src/rng.dart';
export 'src/simulation/bot_trainer.dart';
export 'src/simulation/deck_improver.dart';
export 'src/simulation/match_simulation.dart';
export 'src/simulation/meta_evolution.dart';
export 'src/simulation/meta_simulator.dart' hide checkMetaDecks;
export 'src/simulation/pair_player.dart';
export 'src/simulation/real_results.dart';
export 'src/solo_bot.dart';
export 'src/starter_pack.dart';
export 'src/voyage/card_upgrade.dart';
export 'src/voyage/voyage_content.dart';
export 'src/voyage/voyage_engine.dart';
export 'src/voyage/voyage_map.dart';
export 'src/voyage/voyage_progress.dart';
export 'src/voyage/voyage_run.dart';
