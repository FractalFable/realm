import 'package:corsair_core/corsair_core.dart';

/// What a step about [topic] is called. [resource] is what the cards call
/// Energy.
String topicTitle(LearningTopic topic, {String resource = 'Energy'}) =>
    switch (topic) {
      .basics => 'Your first match',
      .defense => 'Defend yourself',
      .onPlay => 'Cards that do something at once',
      .attack => 'Stronger attacks',
      .events => 'Events',
      .removal => 'Deal with their Characters',
      .energy => 'More $resource, bigger plays',
      .abilities => 'Abilities that you start',
      .life => 'Your Life helps you',
      .tricks => 'Clever tricks',
    };

/// What the step at [index] of [plan] is called. No two steps of a plan have
/// the same name: an upgrade is named after its cards, and a topic with several
/// steps has parts.
String stepTitle(LearningPlan plan, int index, {String resource = 'Energy'}) {
  final step = plan.steps[index];
  if (step.upgrade != null) return 'Upgrade: ${_names(plan, step)}';
  final title = topicTitle(step.topic, resource: resource);
  final part = plan.steps
      .take(index + 1)
      .where((other) => other.upgrade == null && other.topic == step.topic)
      .length;
  return part == 1 ? title : '$title, part $part';
}

/// What a player gets from the step at [index] of [plan], in one line below its
/// [stepTitle].
String stepSummary(LearningPlan plan, int index, {String resource = 'Energy'}) {
  final step = plan.steps[index];
  if (step.upgrade == null) return _names(plan, step);
  if (step.newIdeas.isEmpty) return 'Stronger cards of a kind that you know';
  return [
    for (final idea in step.newIdeas) ideaText(idea, resource: resource).title,
  ].join(', ');
}

String _names(LearningPlan plan, LearningStep step) =>
    step.newCards.map((card) => card.nameWithId).join(', ');

/// The colors of [card], such as `Red and Green`.
String colorsOf(CardDefinition card) => [
  for (final CardColor(:name) in card.colors)
    '${name[0].toUpperCase()}${name.substring(1)}',
].join(' and ');

/// Name and explanation of [idea], for somebody who has never heard of it.
/// [resource] is what the cards call Energy, and [words] has the names of the
/// keywords.
({String title, String text}) ideaText(
  LearningIdea idea, {
  String resource = 'Energy',
  GameWords words = const GameWords(),
}) {
  final (title, text) = switch (idea) {
    .turn => (
      'Your turn',
      'You draw a card and get 2 $resource. Only the very first turn of a '
          'match has no card and 1 $resource. Each card costs $resource to '
          'play. When you have done all you want, end your turn.',
    ),
    .attackLeader => (
      'Attack to win',
      'Attack the Leader of your opponent. Each hit takes one of their Life '
          'cards, and a hit with none left wins the match. Your attack hits '
          'if its power is at least as high as theirs. Nobody attacks in '
          'their first turn, and a new Character waits until your next one.',
    ),
    .attachEnergy => (
      'Give $resource to a fighter',
      'Attach $resource to your Leader or a Character. Each one gives +1000 '
          'power for this turn, and you get it back at your next one.',
    ),
    .counterFromHand => (
      'Counter from your hand',
      'Many Characters show a Counter number. While you are attacked, you can '
          'trash such a card from your hand to add that much power to the '
          'defender. Early hits are fine to take: the lost Life card goes to '
          'your hand.',
    ),
    .blocker => (
      'Blocker',
      'When your opponent attacks, you can turn a Blocker sideways, and it '
          'takes the attack instead. It must be upright, so do not attack '
          'with it if you want to block.',
    ),
    .leaderAbility => (
      'The text on your Leader',
      'Your Leader has an ability of its own that is always there. Now is a '
          'good time to read it and use it in every turn that you can.',
    ),
    .onPlay => (
      'On Play',
      'This happens once, at the moment you play the card. Wait for the right '
          'moment, because playing it into nothing wastes it.',
    ),
    .searchDeck => (
      'Search your deck',
      'You look at the top cards of your deck and may take one that fits. '
          'Play these cards early, so that you find what you need later.',
    ),
    .rush => (
      'Rush',
      'This Character can attack in the turn you play it. Your opponent '
          'cannot see that attack coming.',
    ),
    .doubleAttack => (
      'Double Attack',
      'If it hits the Leader, it takes 2 Life cards instead of one.',
    ),
    .banish => (
      'Banish',
      'If it hits the Leader, the Life card goes to the trash. Your opponent '
          'neither gets it nor uses its Trigger.',
    ),
    .whenAttacking => (
      'When Attacking',
      'This happens each time the card attacks, whether it hits or not.',
    ),
    .mainEvent => (
      'Events in your turn',
      'An Event does what it says and goes to the trash. [Main] means that '
          'you play it in your own turn.',
    ),
    .counterEvent => (
      'Events that defend',
      '[Counter] means that you play it while you are attacked. It costs '
          '$resource, so leave some unused at the end of your turn.',
    ),
    .knockOut => (
      'K.O. without a fight',
      'This removes a Character of your opponent. Check which ones it can '
          'reach, and save it for one that really bothers you.',
    ),
    .rest => (
      'Rest a Character',
      'A Character turned sideways cannot block, and you can attack it. Use '
          'this before you attack.',
    ),
    .sendAway => (
      'Send a Character away',
      'It goes back to the hand or into the deck. That is best against '
          'expensive ones, because your opponent paid for them.',
    ),
    .weaken => (
      'Make a Character weaker',
      'Less power makes it easier to beat, and less cost brings it into the '
          'reach of cards that only hit cheap Characters. Use this first, '
          'then the other card.',
    ),
    .gainEnergy => (
      'Extra $resource',
      'You get $resource earlier than usual, so you can play big cards before '
          'your opponent can.',
    ),
    .returnEnergy => (
      'Pay by giving $resource back',
      '$resource -1 means that you put one back into its deck. You are one '
          'short until you gain it again, so make it count.',
    ),
    .playForFree => (
      'Play a card for free',
      'An effect puts another card into play, and you do not pay for it. Keep '
          'an expensive one that fits for this moment.',
    ),
    .activate => (
      'Activate',
      'You decide when to use this in your turn. If there is a price, it '
          'stands before the colon. Once Per Turn means what it says.',
    ),
    .needsEnergy => (
      'Abilities that need $resource',
      '$resource x1 in front of an ability means that the card needs that '
          'much $resource attached to it.',
    ),
    .alwaysOn => (
      'Always on',
      'Some texts have no key word such as On Play in front. They count all '
          'the time while the card is in play, and you do nothing for it.',
    ),
    .stage => (
      'Stages',
      'A Stage stays next to your Leader and helps you every turn. It cannot '
          'be attacked, and you can have one at a time.',
    ),
    .lifeTrigger => (
      'Trigger',
      'If you lose this card from your Life, you can use its Trigger for free '
          'instead of taking it into your hand.',
    ),
    .changeLife => (
      'Change the Life cards',
      'Some cards add Life or take it away without an attack. One more Life '
          'is one more hit that you survive.',
    ),
    .evasive => (
      'Cannot be blocked',
      '[${words.keyword(.evasive)}]: nobody can block its attack. That makes it good for the last hits.',
    ),
    .steadfast => (
      'Hard to get rid of',
      '[${words.keyword(.steadfast)}] means that effects cannot K.O. it. Other '
          'cards survive every battle, or your opponent cannot K.O. them with '
          'effects, or cannot remove them at all. Everything else still works, '
          'so their power can go down.',
    ),
    .fromTrash => (
      'Back from the trash',
      'Used cards are not gone. This brings one back, so it is better later '
          'in a match, when your trash has something good.',
    ),
    .drawAndTrash => (
      'Draw, then trash',
      'You swap a card that you do not need for a new one. Trash what is too '
          'expensive or too late.',
    ),
    .onKo => (
      'On K.O.',
      'This happens when the card is knocked out, so losing it hurts less.',
    ),
    .condition => (
      'Only if…',
      'The effect works only if something is true, such as few cards in your '
          'hand. Check it before you play the card.',
    ),
  };
  return (title: title, text: text);
}

/// How well the opponent of a step plays.
String opponentLevel(BotDifficulty difficulty) => switch (difficulty) {
  .novice => 'makes beginner mistakes',
  .standard => 'plays well',
  .tactical => 'plans ahead',
  .planning => 'plans whole turns',
};

/// What the teacher does in the match of a step, for the page before it.
String teacherText(LessonHelp help) => switch (help) {
  .fromTheStart =>
    'You need no rules for this one. The bot sits beside you, explains each '
        'thing when it happens, and shows you which move it would make and why.',
  .showsMoves =>
    'The bot sits beside you again. It shows you which move it would make and '
        'why, and explains what is new.',
  .letsThink =>
    'Now you think first. The bot tells you its move when you ask, and says '
        'what it thinks of yours.',
};
