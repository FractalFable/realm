import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  final answer = AssistantAnswerDto(
    'Shall I?',
    proposals: [
      AvailabilityProposalDto(
        itemId: 'tea',
        itemName: LocalizedText(const {'en': 'Tea', 'sl': 'Čaj'}),
        isAvailable: false,
      ),
      const DeliveryProposalDto(stockId: '1', stockName: 'Lager', count: 2),
    ],
  );

  // As in most of Europe.
  final clock = LocalClockDto.ofDevice(
    DateTime(2030, 12, 24, 20),
    offsetOf: (time) => Duration(
      hours:
          switch (time.year) {
            2029 =>
              !time.isBefore(DateTime(2029, 3, 25, 3)) &&
                  time.isBefore(DateTime(2029, 10, 28, 3)),
            2030 =>
              !time.isBefore(DateTime(2030, 3, 31, 3)) &&
                  time.isBefore(DateTime(2030, 10, 27, 3)),
            // It starts in October 2028, two weeks before that change.
            _ => time.isBefore(DateTime(2028, 10, 29, 3)),
          }
          ? 2
          : 1,
    ),
  );

  test('an answer survives the wire', () {
    final decoded = AssistantAnswerDto.fromJson(_wire(answer.toJson()));
    expect(decoded, answer);
    expect(decoded.hashCode, answer.hashCode);
    expect(decoded, isNot(AssistantAnswerDto('Shall I?')));
  });

  test('a question survives the wire', () {
    final decoded = AskAssistantRequest.fromJson(
      _wire(
        AskAssistantRequest(const [
          AssistantMessageDto('Hi', isQuestion: true),
          AssistantMessageDto('Hello!', isQuestion: false),
        ], clock: clock).toJson(),
      ),
    );
    expect(decoded.messages, const [
      AssistantMessageDto('Hi', isQuestion: true),
      AssistantMessageDto('Hello!', isQuestion: false),
    ]);
    expect(decoded.clock.utcOffset, const Duration(hours: 1));
    expect(decoded.clock.dayOffsets, clock.dayOffsets);
  });

  test('a clock knows when the clocks changed', () {
    expect(clock.utcOffset, const Duration(hours: 1));
    expect(clock.dayOffsets.keys.skip(1), [
      for (final (year, month, day) in [
        (2028, 10, 29),
        ...[(2029, 3, 25), (2029, 10, 28), (2030, 3, 31), (2030, 10, 27)],
      ])
        DateTime.utc(year, month, day),
    ]);
    for (final (day, start) in [
      (DateTime.utc(2030, 7, 10), DateTime.utc(2030, 7, 10, 3)),
      (DateTime.utc(2030, 10, 26), DateTime.utc(2030, 10, 26, 3)),
      (DateTime.utc(2030, 10, 27), DateTime.utc(2030, 10, 27, 4)),
      (DateTime.utc(2030, 12, 24), DateTime.utc(2030, 12, 24, 4)),
      (DateTime.utc(2031), DateTime.utc(2031, 1, 1, 4)),
      (DateTime.utc(2020), null),
    ]) {
      expect(clock.startOf(day), start);
    }
    // Whatever time zone the tests run in.
    final now = DateTime(2030, 12, 24, 20);
    final device = LocalClockDto.ofDevice(now);
    expect(device.utcOffset, now.timeZoneOffset);
    for (final day in [DateTime(2030, 7, 10, 5), DateTime(2030, 1, 10, 5)]) {
      final date = DateTime.utc(day.year, day.month, day.day);
      expect(device.startOf(date), day.toUtc());
    }
  });

  test('refuses a clock that cannot be', () {
    for (final json in <Map<String, Object?>>[
      {'utcOffsetMinutes': 60, 'dayOffsets': <Object?>[]},
      {
        'utcOffsetMinutes': 900,
        'dayOffsets': [
          {'from': '2030-01-01', 'utcOffsetMinutes': 60},
        ],
      },
      {
        'utcOffsetMinutes': 60,
        'dayOffsets': [
          {'from': '2030-02-30', 'utcOffsetMinutes': 60},
        ],
      },
      {
        'utcOffsetMinutes': 60,
        'dayOffsets': [
          for (var i = 10; i < 61; i++)
            {'from': '20$i-01-01', 'utcOffsetMinutes': 60},
        ],
      },
      for (final days in [
        [('2030-01-01', 60), ('2030-01-01', 120)], // Twice.
        [('2030-01-01', -120), ('2030-06-01', 180)], // Jumps.
        [('2030-01-01', 1 << 56)],
        [('2030-01-01', 1 << 55)],
      ])
        {
          'utcOffsetMinutes': 60,
          'dayOffsets': [
            for (final (from, minutes) in days)
              {'from': from, 'utcOffsetMinutes': minutes},
          ],
        },
    ]) {
      expect(() => LocalClockDto.fromJson(json), throwsArgumentError);
    }
  });

  test('refuses bad data', () {
    for (final json in <Map<String, Object?>>[
      {'text': 'Hi'},
      {'text': 1, 'proposals': <Object?>[]},
      {
        'text': 'Hi',
        'proposals': [
          {'type': 'closeBill'},
        ],
      },
      {
        'text': 'Hi',
        'proposals': [
          {'type': 'delivery', 'stockId': '1', 'stockName': 'x', 'count': '2'},
        ],
      },
    ]) {
      expect(() => AssistantAnswerDto.fromJson(json), throwsArgumentError);
    }
    expect(
      () => AskAssistantRequest.fromJson(const {'messages': <Object?>[]}),
      throwsArgumentError,
    );
  });
}
