import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../activity/staff_changes.dart';

/// What the activity log needs to know about something on the menu: its
/// `name`, its `price` if it has one, and the rest of [ChangedPart].
typedef MenuSnapshot = Map<String, Object?>;

/// Something on the menu whose changes are in the activity log.
enum MenuThing(
  final ActivityKind _added,
  final ActivityKind _changed,
  final ActivityKind _deleted,
  final String _select,
) {
  item(.menuItemAdded, .menuItemChanged, .menuItemDeleted, '''
SELECT jsonb_build_object(
  'name', name, 'description', description, 'category', category_id,
  'price', jsonb_build_object(
    'minorUnits', price_minor_units, 'currencyCode', currency_code),
  'allergens', (SELECT jsonb_agg(a ORDER BY a) FROM unnest(allergens) a),
  'choices', (SELECT jsonb_agg(group_id ORDER BY position, group_id)
    FROM menu_item_option_groups WHERE item_id = menu_items.id))
FROM menu_items'''),
  category(.menuCategoryAdded, .menuCategoryChanged, .menuCategoryDeleted, '''
SELECT jsonb_build_object('name', name, 'station', station,
  'hours', (SELECT jsonb_agg(jsonb_build_array(weekdays, starts_at, ends_at)
    ORDER BY h.position)
    FROM menu_category_hours h WHERE category_id = menu_categories.id))
FROM menu_categories'''),
  optionGroup(.optionGroupAdded, .optionGroupChanged, .optionGroupDeleted, '''
SELECT jsonb_build_object(
  'name', name, 'range', jsonb_build_array(min_choices, max_choices),
  'options', (SELECT jsonb_agg(jsonb_build_array(o.name, price_minor_units,
      (SELECT jsonb_agg(a ORDER BY a) FROM unnest(allergens) a))
    ORDER BY o.position, o.id)
    FROM menu_options o WHERE group_id = menu_option_groups.id))
FROM menu_option_groups''');

  /// How the one with this [id] is now, or `null` if there is none.
  Future<MenuSnapshot?> look(TxSession tx, String? id) async {
    if (id == null) {
      return null;
    }
    final rows = await tx.execute(
      Sql.named('$_select WHERE id = @id'),
      parameters: {'id': id},
    );
    return rows.firstOrNull?.single as MenuSnapshot?;
  }

  /// Notes what is different [before] and [after], if anything is.
  Future<void> note(
    TxSession tx, {
    required MenuSnapshot? before,
    required MenuSnapshot? after,
    required String by,
  }) async {
    switch ((before, after)) {
      case (null, null):
        return;
      case (null, final after?):
        final change = ActivityChangeDto(
          item: _name(after),
          price: _price(after),
        );
        await noteChange(tx, _added, change, by: by);
      case (final before?, null):
        final change = ActivityChangeDto(item: _name(before));
        await noteChange(tx, _deleted, change, by: by);
      case (final before?, final after?):
        final parts = {
          for (final part in ChangedPart.values)
            // Postgres always writes the same JSON in the same way.
            if (jsonEncode(before[part.name]) != jsonEncode(after[part.name]))
              part,
        };
        if (parts.isEmpty) {
          return; // Somebody saved a form as it was.
        }
        final hasPrice = parts.contains(ChangedPart.price);
        final change = ActivityChangeDto(
          item: _name(after),
          oldItem: parts.contains(ChangedPart.name) ? _name(before) : null,
          price: hasPrice ? _price(after) : null,
          oldPrice: hasPrice ? _price(before) : null,
          parts: parts,
        );
        await noteChange(tx, _changed, change, by: by);
    }
  }

  static LocalizedText _name(MenuSnapshot snapshot) =>
      LocalizedText.fromJson(snapshot['name']! as Map<String, Object?>);

  static Money? _price(MenuSnapshot snapshot) => switch (snapshot['price']) {
    final Map<String, Object?> price => Money.fromJson(price),
    _ => null,
  };
}
