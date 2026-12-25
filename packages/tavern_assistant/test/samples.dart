import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

const delivery = DeliveryProposalDto(
  stockId: 'keg',
  stockName: 'Lager',
  count: 2,
);

/// An answer with both kinds of changes.
final ApiResult<AssistantAnswerDto> suggesting = Ok(
  AssistantAnswerDto(
    'Shall I?',
    proposals: [
      AvailabilityProposalDto(
        itemId: 'tea',
        itemName: LocalizedText(const {'en': 'Tea', 'sl': 'Čaj'}),
        isAvailable: false,
      ),
      delivery,
    ],
  ),
);

final offline = ApiError(code: .networkError, message: 'Offline.');
final gone = ApiError(code: .notFound, message: 'Gone.');
final refused = ApiError(code: .unauthorized, message: 'Sign in.');
