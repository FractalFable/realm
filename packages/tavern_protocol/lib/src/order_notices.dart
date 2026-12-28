import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'orders.dart';
import 'push.dart';

/// A guest wants their browser to say when their takeaway orders are ready.
@immutable
class OrderNoticesRequest({
  required List<OrderToken> tokens,

  /// Where the browser gets its notifications.
  required final PushSubscriptionDto browser,

  /// The language that the guest reads the app in.
  required final GuestLanguage language,
}) {
  this {
    if (tokens.length > MyOrdersRequest.maxTokens) {
      throw ArgumentError.value(tokens.length, 'tokens', 'Too many.');
    }
  }

  /// Decodes an [OrderNoticesRequest] from JSON.
  factory OrderNoticesRequest.fromJson(Map<String, Object?> json) {
    final language = field<String>(json, 'language');
    return OrderNoticesRequest(
      tokens: listField(json, 'tokens', OrderToken.fromJson),
      browser: PushSubscriptionDto.fromJson(field(json, 'browser')),
      language:
          GuestLanguage.values.asNameMap()[language] ??
          (throw ArgumentError.value(language, 'language', 'Unknown.')),
    );
  }

  /// What the guest's app has kept of its orders.
  final List<OrderToken> tokens = List.unmodifiable(tokens);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tokens': [for (final token in tokens) token.toJson()],
    'browser': browser.toJson(),
    'language': language.name,
  };
}
