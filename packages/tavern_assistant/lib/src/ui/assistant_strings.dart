import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/conversation.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum AssistantStrings {
  en(
    title: 'Assistant',
    intro:
        'Ask about the menu, allergens, stock, recipes and open tables. It '
        'can also suggest marking something as sold out, or adding a '
        'delivery. Nothing changes until you confirm it.',
    privacy:
        'Your questions, and what it looks up, go to the AI service that the '
        'venue has chosen. Do not write anything about guests or colleagues.',
    examples: [
      'What is sold out?',
      'What is running low?',
      'What has nuts in it?',
    ],
    adminExample: 'What sold best yesterday?',
    field: 'Your question',
    send: 'Ask',
    waiting: 'Looking it up',
    startAgain: 'New conversation',
    you: 'You',
    warning: 'It can be wrong. Always check allergens with the kitchen.',
    soldOut: 'Mark as sold out',
    available: 'Mark as available again',
    deliver: 'Add to the stock',
    confirm: 'Confirm',
    dismiss: 'No',
    sending: 'Saving',
    done: 'Done',
    dismissed: 'Not changed',
    unclear:
        'We do not know if this was saved. Look at the stock before you add '
        'it again.',
    held:
        'Not saved. Another delivery of this may already be counted. Look at '
        'the stock, and add it there.',
    gone: 'This is not there any more. Nothing has changed.',
    notChanged: 'This did not work. Nothing has changed.',
    maybe: 'We do not know if this was saved. You can safely try again.',
    retry: 'Try again',
    unreachable: 'We could not reach the server.',
    unavailable: 'The AI service gave no answer. Try again in a moment.',
    limit:
        'The AI service refuses more questions for now. The account there may '
        'have reached its limit.',
    key:
        'The AI service does not accept the key of the venue. An admin can '
        'change it in the settings.',
    request:
        'The AI service did not accept the question. The model in the '
        'settings may be wrong.',
    declined: 'The AI service does not want to answer this.',
    tooMany: 'That was a lot of questions. Wait a minute.',
    failed: 'Something went wrong.',
  ),
  sl(
    title: 'Pomočnik',
    intro:
        'Vprašajte o meniju, alergenih, zalogi, receptih in odprtih mizah. '
        'Predlaga lahko tudi, da nekaj označite kot razprodano ali dodate '
        'dostavo. Nič se ne spremeni, dokler tega ne potrdite.',
    privacy:
        'Vaša vprašanja in podatki, ki jih poišče, gredo storitvi UI, ki jo '
        'je izbral lokal. Ne pišite ničesar o gostih ali sodelavcih.',
    examples: ['Kaj je razprodano?', 'Česa zmanjkuje?', 'Kaj vsebuje oreščke?'],
    adminExample: 'Kaj se je včeraj najbolje prodajalo?',
    field: 'Vaše vprašanje',
    send: 'Vprašaj',
    waiting: 'Iskanje odgovora',
    startAgain: 'Nov pogovor',
    you: 'Vi',
    warning: 'Lahko se zmoti. Alergene vedno preverite v kuhinji.',
    soldOut: 'Označi kot razprodano',
    available: 'Označi, da je spet na voljo',
    deliver: 'Dodaj v zalogo',
    confirm: 'Potrdi',
    dismiss: 'Ne',
    sending: 'Shranjevanje',
    done: 'Urejeno',
    dismissed: 'Ni spremenjeno',
    unclear:
        'Ne vemo, ali je to shranjeno. Preden znova dodate, poglejte zalogo.',
    held:
        'Ni shranjeno. Druga dostava tega je morda že všteta. Poglejte zalogo '
        'in jo dodajte tam.',
    gone: 'Tega ni več. Nič se ni spremenilo.',
    notChanged: 'To ni uspelo. Nič se ni spremenilo.',
    maybe: 'Ne vemo, ali je to shranjeno. Brez skrbi lahko poskusite znova.',
    retry: 'Poskusi znova',
    unreachable: 'Strežnik ni dosegljiv.',
    unavailable: 'Storitev UI ni odgovorila. Poskusite znova čez nekaj časa.',
    limit:
        'Storitev UI trenutno zavrača nova vprašanja. Morda je račun dosegel '
        'omejitev.',
    key:
        'Storitev UI ne sprejme ključa lokala. Skrbnik ga lahko zamenja v '
        'nastavitvah.',
    request:
        'Storitev UI ni sprejela vprašanja. Morda je model v nastavitvah '
        'napačen.',
    declined: 'Storitev UI na to ne želi odgovoriti.',
    tooMany: 'To je bilo veliko vprašanj. Počakajte minuto.',
    failed: 'Nekaj je šlo narobe.',
  );

  const AssistantStrings({
    required this.title,
    required this.intro,
    required this.privacy,
    required this.examples,
    required this.adminExample,
    required this.field,
    required this.send,
    required this.waiting,
    required this.startAgain,
    required this.you,
    required this.warning,
    required this.soldOut,
    required this.available,
    required this.deliver,
    required this.confirm,
    required this.dismiss,
    required this.sending,
    required this.done,
    required this.dismissed,
    required this.unclear,
    required this.held,
    required this.gone,
    required this.notChanged,
    required this.maybe,
    required this.retry,
    required this.unreachable,
    required this.unavailable,
    required this.limit,
    required this.key,
    required this.request,
    required this.declined,
    required this.tooMany,
    required this.failed,
  });

  final String title;
  final String intro;
  final String privacy;
  final List<String> examples;
  final String adminExample;
  final String field;
  final String send;
  final String waiting;
  final String startAgain;
  final String you;
  final String warning;
  final String soldOut;
  final String available;
  final String deliver;
  final String confirm;
  final String dismiss;
  final String sending;
  final String done;
  final String dismissed;
  final String unclear;
  final String held;
  final String gone;
  final String notChanged;
  final String maybe;
  final String retry;
  final String unreachable;
  final String unavailable;
  final String limit;
  final String key;
  final String request;
  final String declined;
  final String tooMany;
  final String failed;

  /// The texts in the language of the device, or in English.
  static AssistantStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// What [proposal] would do.
  String describe(AssistantProposalDto proposal) => switch (proposal) {
    AvailabilityProposalDto(:final itemName, :final isAvailable) =>
      '${isAvailable ? available : soldOut}: ${itemName.resolve(name)}',
    DeliveryProposalDto(:final stockName, :final count) =>
      '$deliver: $count × $stockName',
  };

  /// What became of [change], or `null` if nothing has yet.
  String? outcome(SuggestedChange change) => switch (change.status) {
    .open => null,
    .sending => sending,
    .done => done,
    .dismissed => dismissed,
    .unclear => unclear,
    .held => held,
    .failed => switch (change.error) {
      ApiError(code: .notFound) => gone,
      final error? when !isDefiniteRefusal(error) => maybe,
      _ => notChanged,
    },
  };

  /// Why a question has no answer.
  String explain(ApiError error) => switch (error) {
    ApiError(fieldErrors: {'assistant': 'key'}) => key,
    ApiError(fieldErrors: {'assistant': 'request'}) => request,
    ApiError(fieldErrors: {'assistant': 'limit'}) => limit,
    ApiError(fieldErrors: {'assistant': 'declined'}) => declined,
    ApiError(fieldErrors: {'assistant': _}) => unavailable,
    ApiError(code: .networkError || .serviceUnavailable) => unreachable,
    ApiError(code: .rateLimited) => tooMany,
    _ => failed,
  };
}
