import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_learning/corsair_learning.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final course = LearningCourse(catalog, buildLearningPaths());
  late MemoryAppStorage storage;

  setUp(() => storage = MemoryAppStorage());

  LearningCubit open() {
    final cubit = LearningCubit(course: course, store: LearningStore(storage));
    addTearDown(cubit.close);
    return cubit;
  }

  LearningOnPath onPath(LearningCubit cubit) => cubit.state as LearningOnPath;

  void play(LearningCubit cubit, {required bool won}) =>
      cubit.matchEnded(cubit.match()!.name, won: won);

  test('a player chooses, wins, and goes on after a restart', () {
    final cubit = open();
    expect(cubit.state, isA<LearningChoosing>());
    expect(cubit.match(), isNull);

    cubit.choosePath('blue');
    expect(onPath(cubit).stepIndex, 0);
    play(cubit, won: true);
    expect(onPath(cubit).stepIndex, 1);
    expect(onPath(cubit).news, LearningNews.won);

    final again = open();
    expect(onPath(again).plan.path.id, 'blue');
    expect(onPath(again).stepIndex, 1);
    expect(onPath(again).news, isNull);
  });

  test('help is offered after two losses in a row, until a win', () {
    final cubit = open()..choosePath('red');
    play(cubit, won: false);
    expect(onPath(cubit).news, LearningNews.lost);
    expect(onPath(cubit).offersHelp, isFalse);
    play(cubit, won: false);
    expect(onPath(cubit).offersHelp, isTrue);
    expect(cubit.match(hasHelp: true)!.extraCards, helpCards);
    play(cubit, won: true);
    expect(onPath(cubit).offersHelp, isFalse);
  });

  test('a result counts once', () {
    final cubit = open()..choosePath('red');
    final name = cubit.match()!.name;
    cubit
      ..matchEnded(name, won: true)
      ..matchEnded(name, won: true)
      ..matchEnded(name, won: false);
    expect(onPath(cubit).progress.stepsWon, 1);
    expect(onPath(cubit).progress.losses, 0);
  });

  test('locked steps stay closed, and old ones can be played again', () {
    final cubit = open()
      ..choosePath('red')
      ..showStep(1);
    expect(onPath(cubit).stepIndex, 0);
    play(cubit, won: true);
    cubit.showStep(0);
    expect(onPath(cubit).stepIndex, 0);
    expect(onPath(cubit).isStepWon, isTrue);
    play(cubit, won: true);
    expect(onPath(cubit).stepIndex, 0);
    expect(onPath(cubit).news, isNull);
    expect(onPath(cubit).progress.stepsWon, 1);
  });

  test('all steps can be won, and then the deck is legal', () {
    for (final plan in course.plans) {
      final cubit = open()..choosePath(plan.path.id);
      for (var i = 0; i < plan.steps.length; i++) {
        expect(onPath(cubit).stepIndex, i);
        play(cubit, won: true);
      }
      expect(onPath(cubit).news, LearningNews.finished);
      expect(onPath(cubit).isFinished, isTrue);
      expect(onPath(cubit).isDeckComplete, isTrue);
      expect(validateDeck(onPath(cubit).deck, catalog), isEmpty);
    }
  });

  test('an upgrade can be left out and taken again', () {
    final plan = course.planOf('red')!;
    LearningStore(storage).save(
      LearningProgress(
        pathId: 'red',
        paths: {'red': PathProgress(stepsWon: plan.growingSteps)},
      ),
    );
    final cubit = open();
    bool hasNewCard() =>
        onPath(cubit).deck.mainDeck.any((entry) => entry.cardId == 'EX02-003');
    expect(hasNewCard(), isTrue);
    cubit.setUpgrade(isTaken: false);
    expect(hasNewCard(), isFalse);
    expect(onPath(cubit).stepIndex, plan.growingSteps);
    cubit.setUpgrade(isTaken: true);
    expect(hasNewCard(), isTrue);
  });

  test('each path keeps its progress', () {
    final cubit = open()..choosePath('red');
    play(cubit, won: true);
    cubit
      ..leavePath()
      ..choosePath('green');
    expect(onPath(cubit).stepIndex, 0);
    cubit.choosePath('red');
    expect(onPath(cubit).stepIndex, 1);
  });

  test('a card pack with the same path has progress of its own', () {
    final cubit = open()..choosePath('red');
    play(cubit, won: true);
    final pack = LearningStore(storage, packId: 'mine');
    expect(pack.load().hasStarted('red'), isFalse);
    pack.save(LearningProgress(pathId: 'blue'));
    expect(LearningStore(storage).load()['red'].stepsWon, 1);
  });

  test('two tabs do not undo each other', () {
    final one = open()..choosePath('red');
    final two = open();
    final match = one.match()!.name;
    play(one, won: true);
    two.matchEnded(match, won: false);
    expect(LearningStore(storage).load()['red'].stepsWon, 1);
    expect(LearningStore(storage).load()['red'].losses, 0);
  });

  test('a tab stays on its own path', () {
    final one = open()..choosePath('red');
    final match = one.match()!.name;
    open().choosePath('blue');
    one.matchEnded(match, won: true);
    expect(onPath(one).plan.path.id, 'red');
    expect(onPath(one).news, LearningNews.won);

    open().choosePath('blue');
    one.showStep(0);
    expect(onPath(one).plan.path.id, 'red');
    expect(LearningStore(storage).load().pathId, 'blue');
    one.setUpgrade(isTaken: false);
    expect(onPath(one).progress.declined, isEmpty, reason: 'no upgrade here');
  });

  test('without room on the device, progress lasts until the app closes', () {
    final cubit = open();
    storage.isFull = true;
    cubit.choosePath('red');
    play(cubit, won: true);
    expect(onPath(cubit).isSaved, isFalse);
    play(cubit, won: true);
    expect(onPath(cubit).progress.stepsWon, 2);
    storage.isFull = false;
    play(cubit, won: true);
    expect(onPath(cubit).isSaved, isTrue);
    expect(onPath(open()).progress.stepsWon, 3);
  });

  test('damaged progress and other cards do not break the screen', () {
    storage.write('learning_progress', '{"paths": 3}');
    expect(open().state, isA<LearningChoosing>());

    LearningStore(storage).save(
      LearningProgress(
        pathId: 'red',
        paths: {'red': PathProgress(stepsWon: -1)},
      ),
    );
    expect(open().state, isA<LearningChoosing>());

    LearningStore(storage).save(LearningProgress(pathId: 'gone'));
    expect(open().state, isA<LearningChoosing>());

    // A path that has become shorter is done.
    LearningStore(storage).save(
      LearningProgress(
        pathId: 'red',
        paths: {'red': PathProgress(stepsWon: 99)},
      ),
    );
    expect(onPath(open()).isFinished, isTrue);

    final nothing = LearningCubit(
      course: LearningCourse(catalog, const []),
      store: LearningStore(storage),
    );
    addTearDown(nothing.close);
    expect(nothing.state, isA<LearningUnavailable>());
  });
}
