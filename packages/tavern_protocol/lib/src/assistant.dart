import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// Something that was said in a conversation with the assistant.
@immutable
class const AssistantMessageDto(
  final String text, {

  /// Whether a staff member wrote it, and not the assistant.
  required final bool isQuestion,
}) {
  /// Decodes an [AssistantMessageDto] from JSON.
  factory AssistantMessageDto.fromJson(Map<String, Object?> json) =>
      AssistantMessageDto(
        field(json, 'text'),
        isQuestion: field(json, 'isQuestion'),
      );

  /// Serializes this message to JSON.
  Map<String, Object?> toJson() => {'text': text, 'isQuestion': isQuestion};

  @override
  bool operator ==(Object other) =>
      other is AssistantMessageDto &&
      other.text == text &&
      other.isQuestion == isQuestion;

  @override
  int get hashCode => Object.hash(text, isQuestion);
}

/// How far the clock of a person is ahead of UTC, now and on past days. Only
/// their device knows the time zone.
@immutable
class LocalClockDto({
  /// Now.
  required final Duration utcOffset,
  required Map<DateTime, Duration> dayOffsets,
}) {
  this {
    if (this.dayOffsets.isEmpty || this.dayOffsets.length > 50) {
      throw ArgumentError.value(dayOffsets, 'dayOffsets', 'Out of range.');
    }
    final offsets = [...this.dayOffsets.values, utcOffset];
    for (final (index, offset) in offsets.indexed) {
      final before = offsets[index == 0 ? 0 : index - 1];
      if (offset.abs() > _maxOffset || (offset - before).abs() > _maxChange) {
        throw ArgumentError.value(offset, 'offset', 'No clock does this.');
      }
    }
  }

  /// The clock of this device at [now], as far back as [maxDays].
  factory LocalClockDto.ofDevice(
    DateTime now, {
    Duration Function(DateTime localTime) offsetOf = _deviceOffset,
  }) {
    final days = <DateTime, Duration>{};
    for (var i = maxDays; i >= 0; i--) {
      final day = DateTime.utc(now.year, now.month, now.day - i);
      final offset = offsetOf(
        DateTime(day.year, day.month, day.day, dayStartHour),
      );
      if (days.values.lastOrNull != offset) {
        days[day] = offset;
      }
    }
    return LocalClockDto(utcOffset: offsetOf(now), dayOffsets: days);
  }

  /// Decodes a [LocalClockDto] from JSON.
  factory LocalClockDto.fromJson(Map<String, Object?> json) => LocalClockDto(
    utcOffset: _offset(json),
    dayOffsets: _dayOffsets(listField(json, 'dayOffsets', _dayOffset)),
  );

  /// The local hour in which a working day starts, so that the hours after
  /// midnight belong to the evening before. The statistics use the same.
  static const dayStartHour = 5;

  /// How many days back a device tells.
  static const maxDays = 800;

  /// The offset at [dayStartHour] on a date, as midnight UTC, and on all days
  /// after it until the next one in here.
  final Map<DateTime, Duration> dayOffsets = Map.unmodifiable(
    Map.fromEntries(
      dayOffsets.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    ),
  );

  /// When the working day on the date [day] (midnight UTC) starts, or `null` if
  /// it is too long ago to know.
  DateTime? startOf(DateTime day) {
    final offset = dayOffsets.entries
        .where((entry) => !entry.key.isAfter(day))
        .lastOrNull
        ?.value;
    return offset == null
        ? null
        : day.add(const Duration(hours: dayStartHour)).subtract(offset);
  }

  /// Serializes this clock to JSON.
  Map<String, Object?> toJson() => {
    'utcOffsetMinutes': utcOffset.inMinutes,
    'dayOffsets': [
      for (final MapEntry(:key, :value) in dayOffsets.entries)
        {'from': dateText(key), 'utcOffsetMinutes': value.inMinutes},
    ],
  };

  static const _maxOffset = Duration(hours: 14);
  static const _maxChange = Duration(hours: 4);

  static (DateTime, Duration) _dayOffset(Map<String, Object?> json) =>
      (dateField(json, 'from'), _offset(json));

  static Duration _offset(Map<String, Object?> json) {
    final minutes = field<int>(json, 'utcOffsetMinutes');
    // Before a [Duration] of it can overflow.
    return minutes >= -_maxOffset.inMinutes && minutes <= _maxOffset.inMinutes
        ? Duration(minutes: minutes)
        : throw ArgumentError.value(minutes, 'utcOffsetMinutes', 'Too far.');
  }

  static Map<DateTime, Duration> _dayOffsets(List<(DateTime, Duration)> days) {
    final offsets = {for (final (day, offset) in days) day: offset};
    return offsets.length == days.length
        ? offsets
        : throw ArgumentError.value(days, 'dayOffsets', 'A day comes twice.');
  }

  static Duration _deviceOffset(DateTime time) => time.timeZoneOffset;
}

/// Asks the assistant something. The server remembers no conversations, so all
/// of it comes along.
@immutable
class AskAssistantRequest(
  List<AssistantMessageDto> messages, {

  /// Of the person who asks, for words like "today".
  required final LocalClockDto clock,
}) {
  /// Decodes an [AskAssistantRequest] from JSON.
  factory AskAssistantRequest.fromJson(Map<String, Object?> json) =>
      AskAssistantRequest(
        listField(json, 'messages', AssistantMessageDto.fromJson),
        clock: LocalClockDto.fromJson(field(json, 'clock')),
      );

  /// Oldest first. The last one is the question.
  final List<AssistantMessageDto> messages = List.unmodifiable(messages);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'messages': [for (final message in messages) message.toJson()],
    'clock': clock.toJson(),
  };
}

/// A change that the assistant suggests. Nothing happens until the person
/// confirms it, and then their app makes the change as if they had done it by
/// hand. The names come from the server's data and not from the model.
@immutable
sealed class const AssistantProposalDto() {
  /// Decodes an [AssistantProposalDto] from JSON.
  factory AssistantProposalDto.fromJson(Map<String, Object?> json) =>
      switch (json['type']) {
        'availability' => AvailabilityProposalDto(
          itemId: field(json, 'itemId'),
          itemName: LocalizedText.fromJson(field(json, 'itemName')),
          isAvailable: field(json, 'isAvailable'),
        ),
        'delivery' => DeliveryProposalDto(
          stockId: field(json, 'stockId'),
          stockName: field(json, 'stockName'),
          count: field(json, 'count'),
        ),
        final other => throw ArgumentError.value(
          other,
          'type',
          'Unknown proposal.',
        ),
      };

  /// Serializes this proposal to JSON.
  Map<String, Object?> toJson();
}

/// Marks an item on the menu as sold out, or as available again.
final class const AvailabilityProposalDto({
  required final String itemId,
  required final LocalizedText itemName,
  required final bool isAvailable,
}) extends AssistantProposalDto {
  @override
  Map<String, Object?> toJson() => {
    'type': 'availability',
    'itemId': itemId,
    'itemName': itemName.toJson(),
    'isAvailable': isAvailable,
  };

  @override
  bool operator ==(Object other) =>
      other is AvailabilityProposalDto &&
      other.itemId == itemId &&
      other.itemName == itemName &&
      other.isAvailable == isAvailable;

  @override
  int get hashCode => Object.hash(itemId, itemName, isAvailable);
}

/// Adds what was delivered to the stock.
final class const DeliveryProposalDto({
  required final String stockId,
  required final String stockName,

  /// How many pieces or full containers came.
  required final int count,
}) extends AssistantProposalDto {
  @override
  Map<String, Object?> toJson() => {
    'type': 'delivery',
    'stockId': stockId,
    'stockName': stockName,
    'count': count,
  };

  @override
  bool operator ==(Object other) =>
      other is DeliveryProposalDto &&
      other.stockId == stockId &&
      other.stockName == stockName &&
      other.count == count;

  @override
  int get hashCode => Object.hash(stockId, stockName, count);
}

/// What the assistant says to a question.
@immutable
class AssistantAnswerDto(
  /// Plain text. Can be empty if there are [proposals].
  final String text, {
  List<AssistantProposalDto> proposals = const [],
}) {
  /// Decodes an [AssistantAnswerDto] from JSON.
  factory AssistantAnswerDto.fromJson(Map<String, Object?> json) =>
      AssistantAnswerDto(
        field(json, 'text'),
        proposals: listField(json, 'proposals', AssistantProposalDto.fromJson),
      );

  /// The changes that it suggests, to confirm one by one.
  final List<AssistantProposalDto> proposals = List.unmodifiable(proposals);

  /// Serializes this answer to JSON.
  Map<String, Object?> toJson() => {
    'text': text,
    'proposals': [for (final proposal in proposals) proposal.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is AssistantAnswerDto &&
      other.text == text &&
      listEquals(other.proposals, proposals);

  @override
  int get hashCode => Object.hash(text, Object.hashAll(proposals));
}
