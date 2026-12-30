import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  DeckList named(String name) =>
      DeckList(name: name, leaderId: 'EX01-001', mainDeck: const []);

  test('a deck is named with the number of its Leader, but only once', () {
    expect(named('Mine').nameWithLeader, 'Mine (EX01-001)');
    expect(named('Red (EX01-001)').nameWithLeader, 'Red (EX01-001)');
    expect(
      named('Red (ex01-001) (Copy)').nameWithLeader,
      'Red (ex01-001) (Copy)',
    );
    // The number of another card says nothing about the Leader.
    expect(named('Red (EX01-002)').nameWithLeader, 'Red (EX01-002) (EX01-001)');
  });

  test('two sides that look the same get a number', () {
    final deck = named('Red (EX01-001) (Copy)');
    expect(soloSideNames(deck, deck), (
      'Red (EX01-001) (Copy) #1',
      'Red (EX01-001) (Copy) #2',
    ));
    expect(soloSideNames(deck, named('Mine')), (
      'Red (EX01-001) (Copy)',
      'Mine (EX01-001)',
    ));
  });
}
