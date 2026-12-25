import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// What a guest has chosen and typed, but not ordered yet. Without prices,
/// because the menu can change.
class CartDraft {
  /// Creates a draft.
  const CartDraft({
    this.items = const [],
    this.note = '',
    this.pickupName = '',
    this.venueCode = '',
  });

  /// Reads what [encode] wrote. Anything unreadable counts as an empty draft.
  factory CartDraft.decode(String? text) {
    try {
      if (jsonDecode(text ?? '') case {
        'items': final List<Object?> items,
        'note': final String note,
        'pickupName': final String pickupName,
        'venueCode': final String venueCode,
      }) {
        return CartDraft(
          items: [
            for (final item in items.take(maxOrderLines))
              OrderItemRequest.fromJson(item! as Map<String, Object?>),
          ],
          note: note,
          pickupName: pickupName,
          venueCode: venueCode,
        );
      }
      // Not what this app wrote, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      // Below.
    }
    return const CartDraft();
  }

  /// What is in the cart.
  final List<OrderItemRequest> items;

  /// The note for the staff.
  final String note;

  /// Who collects the order.
  final String pickupName;

  /// The code that the guest read in the venue.
  final String venueCode;

  /// This draft as one text.
  String encode() => jsonEncode({
    'items': [for (final item in items) item.toJson()],
    'note': note,
    'pickupName': pickupName,
    'venueCode': venueCode,
  });
}
