# packages/tavern_stock

- **Purpose**: What a Tavern venue has in stock: kegs, bottles and other things that staff count.
- **Allowed deps**: `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_stock.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/tavern_stock`.
- **Invariants**: The server decides who may do what and what is left, and `isAdmin` only hides what it would refuse; levels are estimates and can be negative, and nothing here stops a sale; old numbers stay on the screen when a fetch fails, and it says so; the form shows what choices and extras use only if the menu has any, and otherwise leaves it as it is; a shopping list is only what is low in the stock right now, nothing remembers that it was ordered, and `lib/src/shopping_list.dart` alone groups it by supplier, without regard to capital letters; volumes are millilitres in code and litres on the screen; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
