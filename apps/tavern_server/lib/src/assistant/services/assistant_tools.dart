import 'package:realm_llm/realm_llm.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../lookups/assistant_lookups.dart';

/// What the model can use while it answers one question. It can look things up,
/// and collect [proposals]. Nothing here changes anything.
class AssistantTools({
  required final AssistantLookups _lookups,
  required final bool _isAdmin,
  required final LocalClockDto _clock,
  required final Future<MenuDto> Function() _menu,
  required final Future<StockListDto> Function() _stock,
}) {
  /// The most changes that one answer can suggest.
  static const maxProposals = 10;

  /// How often the model can use a tool for one question.
  static const maxCalls = 20;

  /// The most characters in all results together. They cost the venue money,
  /// again with every turn.
  static const maxLength = 200000;

  final Map<(Type, String), AssistantProposalDto> _proposals = {};
  int _calls = 0;
  int _length = 0;

  /// The changes that the model suggests, at most one of a kind for each item.
  List<AssistantProposalDto> get proposals => [..._proposals.values];

  /// Describes the tools to the model.
  late final List<LlmTool> list = [
    ...AssistantLookups.tools(isAdmin: _isAdmin),
    ..._suggesting,
  ];

  static const _suggesting = [
    LlmTool(
      name: 'suggest_availability',
      description:
          'Suggests to mark an item on the menu as sold out, or as available '
          'again. The person sees a button and decides. Use it only when they '
          'ask for the change. Look up the id first.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'menu_item_id': {'type': 'string'},
          'is_available': {
            'type': 'boolean',
            'description': 'false to mark it as sold out',
          },
        },
        'required': ['menu_item_id', 'is_available'],
      },
    ),
    LlmTool(
      name: 'suggest_delivery',
      description:
          'Suggests to add a delivery to the stock. The person sees a button '
          'and decides. Use it only when they say that something has arrived. '
          'Look up the id first.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'stock_id': {'type': 'string'},
          'count': {
            'type': 'integer',
            'description': 'how many pieces, or full kegs or bottles, came',
          },
        },
        'required': ['stock_id', 'count'],
      },
    ),
  ];

  /// Does what the model asks for in [call], and says how it went.
  Future<LlmToolResult> run(LlmToolCall call) async {
    try {
      if (++_calls > maxCalls || _length > maxLength) {
        throw const AssistantLookupException(
          'That is all for this question. Answer with what you have.',
        );
      }
      final result = LlmToolResult(call.id, await switch ((
        call.name,
        call.input,
      )) {
        (
          'suggest_availability',
          {
            'menu_item_id': final String id,
            'is_available': final bool isAvailable,
          },
        ) =>
          _suggestAvailability(id, isAvailable: isAvailable),
        (
          'suggest_delivery',
          {'stock_id': final String id, 'count': final int count},
        ) =>
          _suggestDelivery(id, count),
        ('suggest_availability' || 'suggest_delivery', _) =>
          throw const AssistantLookupException('The input is wrong.'),
        _ => _lookups.run(call, isAdmin: _isAdmin, clock: _clock),
      });
      _length += result.text.length;
      return result;
    } on AssistantLookupException catch (e) {
      return LlmToolResult(call.id, e.message, isError: true);
    }
  }

  Future<String> _suggestAvailability(
    String id, {
    required bool isAvailable,
  }) async {
    final menu = await _menu();
    for (final category in menu.categories) {
      for (final item in category.items) {
        if (item.id == id) {
          if (item.isAvailable == isAvailable) {
            throw AssistantLookupException(
              'It is already ${isAvailable ? 'available' : 'sold out'}.',
            );
          }
          return _suggest(
            id,
            AvailabilityProposalDto(
              itemId: id,
              itemName: item.name,
              isAvailable: isAvailable,
            ),
          );
        }
      }
    }
    throw const AssistantLookupException('No item on the menu has this id.');
  }

  Future<String> _suggestDelivery(String id, int count) async {
    if (count < 1 || !isStockCount(count)) {
      throw const AssistantLookupException('This is not a possible count.');
    }
    for (final item in (await _stock()).items) {
      if (item.id == id) {
        return _suggest(
          id,
          DeliveryProposalDto(stockId: id, stockName: item.name, count: count),
        );
      }
    }
    throw const AssistantLookupException('Nothing in stock has this id.');
  }

  String _suggest(String id, AssistantProposalDto proposal) {
    final key = (proposal.runtimeType, id);
    if (_proposals.length == maxProposals && !_proposals.containsKey(key)) {
      throw const AssistantLookupException(
        'There are already $maxProposals suggestions. Leave the rest for the '
        'next question.',
      );
    }
    _proposals[key] = proposal;
    return 'The person will see a button for this under your answer. Nothing '
        'has changed yet, so do not say that it has.';
  }
}
