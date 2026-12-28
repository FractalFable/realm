import 'dart:convert';
import 'dart:io';

import 'package:realm_llm/realm_llm.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

class _FakeLlm(final List<LlmTurn Function(LlmRequest request)> _turns)
    implements LlmProvider {
  final List<LlmRequest> requests = [];

  @override
  Future<LlmTurn> next(LlmRequest request) async {
    requests.add(request);
    return _turns.length == 1
        ? _turns.single(request)
        : _turns.removeAt(0)(request);
  }
}

LlmTurn _says(String text) => LlmTurn(text: text, calls: const [], raw: text);

LlmTurn _calls(List<(String, Map<String, Object?>?)> calls) => LlmTurn(
  text: '',
  calls: [
    for (final (index, (name, input)) in calls.indexed)
      LlmToolCall(id: '$index', name: name, input: input),
  ],
  raw: 'raw',
);

final _clock = LocalClockDto(
  utcOffset: const Duration(hours: 1),
  dayOffsets: {DateTime.utc(2029): const Duration(hours: 1)},
);

AskAssistantRequest _question([String text = 'What is sold out?']) =>
    AskAssistantRequest([
      AssistantMessageDto(text, isQuestion: true),
    ], clock: _clock);

Matcher _hasProblem(LlmProblem problem) =>
    isA<ApiResult<AssistantAnswerDto>>().having(
      (result) => result.errorOrNull?.fieldErrors,
      'problem',
      {'assistant': problem.name},
    );

void main() {
  final tea = MenuItemDto(
    id: 'tea',
    name: LocalizedText(const {'en': 'Tea'}),
    price: Money(minorUnits: 250, currencyCode: 'EUR'),
  );
  final menu = MenuDto(
    categories: [
      MenuCategoryDto(
        id: 'drinks',
        name: LocalizedText(const {'en': 'Drinks'}),
        items: [tea],
      ),
    ],
  );
  final stock = StockListDto([
    StockItemDto(
      id: 'keg',
      name: 'Lager',
      containerMl: 50000,
      level: const StockLevel(inStock: 1),
      lowAt: 1,
      uses: const [],
    ),
  ]);

  group('AssistantService', () {
    late _FakeLlm llm;
    late List<SalesStatisticsRequest> asked;
    late List<LlmException> errors;
    late DateTime now;
    setUp(() {
      asked = [];
      errors = [];
      now = DateTime.utc(2030, 1, 1, 23, 30);
    });

    AssistantService service(
      List<LlmTurn Function(LlmRequest request)> turns, {
      String? key = 'key',
    }) {
      llm = _FakeLlm(turns);
      return AssistantService(
        loadKey: () async => key,
        open: (key) => key == 'key' ? llm : null,
        lookups: AssistantLookups(
          menu: () async => menu,
          stock: () async => stock,
          recipes: () async => RecipesDto(const []),
          bills: () async => throw StateError('Nobody asked for bills.'),
          calls: () async => throw StateError('Nobody asked for calls.'),
          sales: (request) async {
            asked.add(request);
            return SalesStatisticsDto(const []);
          },
        ),
        menu: () async => menu,
        stock: () async => stock,
        onError: errors.add,
        now: () => now,
      );
    }

    test('looks things up, and then answers', () async {
      const day = {'first_day': '2030-01-01', 'last_day': '2030-01-01'};
      final looking = _calls([
        ('look_up_sales', day),
        ('look_up_sales', {'first_day': 'today', 'last_day': 'today'}),
        ('look_up_menu', null),
        ('close_bill', {'id': '1'}),
        ('look_up_stock', {}),
      ]);
      final result = await service([(_) => looking, (_) => _says(' Nothing. ')])
          .ask(_question(), isAdmin: true);
      expect(result.valueOrNull, AssistantAnswerDto('Nothing.'));
      expect(asked.single.dayStarts.first, DateTime.utc(2030, 1, 1, 4));

      final [question, turn, last] = llm.requests.last.messages;
      final LlmToolResults(:results) = last as LlmToolResults;
      expect((question as LlmQuestion).text, 'What is sold out?');
      expect(turn, same(looking));
      expect(
        [for (final result in results) result.callId],
        [
          ...['0', '1', '2', '3', '4'],
        ],
      );
      expect(
        [for (final result in results) result.isError],
        [
          ...[false, true, true, true, false],
        ],
      );
      expect(results[1].text, contains('2030-01-31'));
      expect(results.last.text, contains('Lager'));
    });

    test('never tells a waiter what was sold', () async {
      const day = {'first_day': '2030-01-01', 'last_day': '2030-01-01'};
      await service([
        (_) => _calls([('look_up_sales', day)]),
        (_) => _says('No.'),
      ]).ask(_question(), isAdmin: false);
      expect(asked, isEmpty);
      final results = llm.requests.last.messages.last as LlmToolResults;
      expect(results.results.single.isError, isTrue);
    });

    test('tells the model the time, and what this person may see', () async {
      final assistant = service([(_) => _says('Hi.')]);
      await assistant.ask(_question(), isAdmin: true);
      final forAdmin = llm.requests.single;
      expect(forAdmin.instructions, contains('2030-01-02T00:30, a Wednesday'));
      Iterable<String> names(LlmRequest request) =>
          request.tools.map((tool) => tool.name);
      expect(names(forAdmin), contains('look_up_sales'));
      await assistant.ask(_question(), isAdmin: false);
      final forWaiter = llm.requests.last;
      expect(forWaiter.instructions, contains('is not an admin'));
      expect(names(forWaiter), isNot(contains('look_up_sales')));
      expect(names(forWaiter), contains('suggest_delivery'));
    });

    test('suggests changes with names from the data', () async {
      final result = await service([
        (_) => _calls([
          (
            'suggest_availability',
            {'menu_item_id': 'tea', 'is_available': false},
          ),
          ('suggest_delivery', {'stock_id': 'keg', 'count': 3}),
          // The model corrects itself.
          ('suggest_delivery', {'stock_id': 'keg', 'count': 2}),
        ]),
        (_) => _says(''),
      ]).ask(_question(), isAdmin: false);
      expect(result.valueOrNull!.proposals, [
        AvailabilityProposalDto(
          itemId: 'tea',
          itemName: tea.name,
          isAvailable: false,
        ),
        const DeliveryProposalDto(stockId: 'keg', stockName: 'Lager', count: 2),
      ]);
    });

    test('suggests nothing that makes no sense', () async {
      final result = await service([
        (_) => _calls([
          (
            'suggest_availability',
            {'menu_item_id': 'tea', 'is_available': true},
          ),
          (
            'suggest_availability',
            {'menu_item_id': 'cola', 'is_available': false},
          ),
          (
            'suggest_availability',
            {'menu_item_id': 'tea', 'is_available': 'no'},
          ),
          ('suggest_delivery', {'stock_id': 'keg', 'count': 0}),
          ('suggest_delivery', {'stock_id': 'keg', 'count': 1000000}),
          ('suggest_delivery', {'stock_id': 'wine', 'count': 1}),
        ]),
        (_) => _says('No.'),
      ]).ask(_question(), isAdmin: false);
      expect(result.valueOrNull, AssistantAnswerDto('No.'));
      final results = llm.requests.last.messages.last as LlmToolResults;
      expect(results.results.every((result) => result.isError), isTrue);
    });

    test('gives up after many turns, or a long time', () async {
      final looking = _calls([('look_up_menu', {})]);
      expect(
        await service([(_) => looking]).ask(_question(), isAdmin: true),
        _hasProblem(.unavailable),
      );
      expect(llm.requests, hasLength(AssistantService.maxTurns));
      expect(
        await service([
          (_) {
            now = now.add(const Duration(minutes: 1));
            return looking;
          },
        ]).ask(_question(), isAdmin: true),
        _hasProblem(.unavailable),
      );
      expect(llm.requests, hasLength(2));
    });

    test('looks up only so much for one question', () async {
      final looking = _calls([
        for (var i = 0; i <= AssistantTools.maxCalls; i++) ('look_up_menu', {}),
      ]);
      await service([(_) => looking, (_) => _says('Enough.')])
          .ask(_question(), isAdmin: true);
      final results = llm.requests.last.messages.last as LlmToolResults;
      expect(results.results, hasLength(AssistantTools.maxCalls + 1));
      expect(results.results.where((result) => result.isError), [
        same(results.results.last),
      ]);

      final tools = AssistantTools(
        lookups: AssistantLookups(
          menu: () async => menu,
          stock: () async =>
              StockListDto(List.filled(2000, stock.items.single)),
          recipes: () async => RecipesDto(const []),
          bills: () async => throw StateError('Not asked.'),
          calls: () async => throw StateError('Not asked.'),
          sales: (_) async => SalesStatisticsDto(const []),
        ),
        menu: () async => menu,
        stock: () async => stock,
        isAdmin: false,
        clock: _clock,
      );
      const call = LlmToolCall(id: '1', name: 'look_up_stock', input: {});
      var length = 0;
      for (var i = 0; i < 10; i++) {
        length += (await tools.run(call)).text.length;
      }
      expect(
        length,
        lessThan(AssistantTools.maxLength + AssistantLookups.maxLength + 2000),
      );
    });

    test('says why there is no answer', () async {
      for (final problem in LlmProblem.values) {
        expect(
          await service([(_) => throw LlmException(problem, 'Because.')])
              .ask(_question(), isAdmin: true),
          _hasProblem(problem),
        );
      }
      expect(errors, hasLength(LlmProblem.values.length));
      expect(
        await service([(_) => _says(' ')]).ask(_question(), isAdmin: true),
        _hasProblem(.unavailable),
      );
      for (final key in [null, 'besteron:1:2:3']) {
        final assistant = service([(_) => _says('Hi.')], key: key);
        expect(await assistant.isAvailable(), isFalse);
        expect(
          await assistant.ask(_question(), isAdmin: true),
          _hasProblem(.key),
        );
      }
    });

    test('takes only a proper conversation', () async {
      final assistant = service([(_) => _says('Hi.')]);
      const question = AssistantMessageDto('Hi', isQuestion: true);
      const answer = AssistantMessageDto('Hello!', isQuestion: false);
      for (final request in [
        AskAssistantRequest(const [], clock: _clock),
        AskAssistantRequest(const [question, answer], clock: _clock),
        AskAssistantRequest(const [answer, question], clock: _clock),
        AskAssistantRequest(
          List.filled(maxAssistantMessages + 1, question),
          clock: _clock,
        ),
        _question(' '),
        _question('a' * (maxAssistantQuestionLength + 1)),
      ]) {
        final result = await assistant.ask(request, isAdmin: true);
        expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
      }
      expect(llm.requests, isEmpty);
    });

    test('every answer can be a part of the next question', () async {
      final assistant = service([
        (_) => _says('🍺' * 9000),
        (_) => _says('Fine.'),
        (_) => _calls([
          ('suggest_delivery', {'stock_id': 'keg', 'count': 2}),
        ]),
        (_) => _says(''),
        (_) => _says('Fine.'),
      ]);
      for (var i = 0; i < 2; i++) {
        final answer = await assistant.ask(_question(), isAdmin: true);
        final next = await assistant.ask(
          AskAssistantRequest([
            const AssistantMessageDto('Hi', isQuestion: true),
            AssistantMessageDto(answer.valueOrNull!.text, isQuestion: false),
            const AssistantMessageDto('Go on', isQuestion: true),
          ], clock: _clock),
          isAdmin: true,
        );
        expect(next.valueOrNull, AssistantAnswerDto('Fine.'));
      }
      final before = llm.requests.last.messages[1] as LlmAnswer;
      expect(before.text, isNotEmpty); // Services refuse an empty text.
    });
  });

  group('the route', () {
    late TestPostgres postgres;
    setUpAll(() async => postgres = await TestPostgres.start());
    tearDownAll(() => postgres.stop());

    test('needs a key and a person, and uses real data', () async {
      // Asks for all items, and then reads them out.
      final offered = <String>[];
      final service = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => service.close(force: true));
      service.listen((request) async {
        final body = await utf8.decodeStream(request);
        final json = jsonDecode(body) as Map<String, Object?>;
        offered.add(jsonEncode(json['tools']));
        final messages = json['messages']! as List<Object?>;
        final last = messages.last! as Map<String, Object?>;
        request.response.write(
          jsonEncode({
            'choices': [
              if (last['role'] == 'tool')
                {
                  'finish_reason': 'stop',
                  'message': {'content': last['content']},
                }
              else
                {
                  'finish_reason': 'tool_calls',
                  'message': {
                    'role': 'assistant',
                    'tool_calls': [
                      {
                        'id': '1',
                        'type': 'function',
                        'function': {
                          'name': 'look_up_recipes',
                          'arguments': '{}',
                        },
                      },
                    ],
                  },
                },
            ],
          }),
        );
        await request.response.close();
      });

      final venue = await openVenue(
        postgres,
        environment: {
          'REALM_MASTER_KEY': base64Encode(.generate(32, (i) => i)),
        },
      );
      Future<bool> isOn() async => (await venue.guest.call(
        getVenueBootstrap,
        const EmptyPayload(),
      )).valueOrNull!.capabilities.aiAssistantEnabled;

      expect(await isOn(), isFalse);
      expect(
        await venue.waiter.call(askAssistant, _question()),
        _hasProblem(.key),
      );
      final address = Uri.encodeComponent('http://127.0.0.1:${service.port}');
      final saved = await venue.boss.call(
        saveIntegrationKey,
        SaveIntegrationKeyRequest(
          provider: .aiLlm,
          key: 'openai:$address:example-model:secret-key',
        ),
      );
      expect(saved.isOk, isTrue);
      expect(await isOn(), isTrue);

      expect(
        (await venue.guest.call(askAssistant, _question())).errorOrNull?.code,
        ApiErrorCode.unauthorized,
      );
      for (var i = 0; i < 9; i++) {
        expect(
          (await venue.waiter.call(askAssistant, _question())).valueOrNull,
          AssistantAnswerDto('There is nothing.'),
        );
      }
      expect(
        (await venue.waiter.call(askAssistant, _question())).errorOrNull?.code,
        ApiErrorCode.rateLimited,
      );
      expect(offered.join(), isNot(contains('look_up_sales')));
      offered.clear();
      expect((await venue.boss.call(askAssistant, _question())).isOk, isTrue);
      expect(offered, everyElement(contains('look_up_sales')));

      await venue.boss.call(
        deleteIntegrationKey,
        const IntegrationRequest(.aiLlm),
      );
      expect(await isOn(), isFalse);
      expect(
        await venue.boss.call(askAssistant, _question()),
        _hasProblem(.key),
      );
    });
  });
}
