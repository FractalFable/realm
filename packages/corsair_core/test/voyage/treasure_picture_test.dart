import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();

  Map<String, Object?> hat({String color = '#FF0000'}) => {
    'treasures': [
      {
        'id': 'hat',
        'name': 'Hat',
        'text': 'Start each fight with 1 Energy.',
        'extraEnergy': 1,
        'picture': [
          {'color': '#00FF00', 'path': 'M-1 0L1 0L0 1Z'},
          {'color': color, 'path': 'M0 0L.5 -.25', 'stroke': 0.1},
        ],
      },
    ],
  };

  test('each built-in treasure has a picture of its own', () {
    final treasures = VoyageEngine(catalog).content.treasures;
    final seen = <String>{};
    for (final treasure in treasures) {
      expect(treasure.picture, isNotEmpty, reason: treasure.id);
      expect(
        seen.add(
          [for (final s in treasure.picture) '${s.color} ${s.path}'].join(),
        ),
        isTrue,
        reason: treasure.id,
      );
      final numbers = [
        for (final shape in treasure.picture)
          for (final step in shape.path) ...step.points,
      ];
      expect(
        numbers.every((number) => number.abs() <= 1.24),
        isTrue,
        reason: '${treasure.id} is cut off',
      );
    }
  });

  test('a pack draws its own, and says where a mistake is', () {
    final content = VoyageContent.fromJson(hat());
    final [land, line] = content.treasures.single.picture;
    expect((land.color, land.stroke), (0xFF00FF00, 0));
    expect((line.color, line.stroke), (0xFFFF0000, 0.1));
    // It is still there with the word that the pack has for Energy.
    final shown = VoyageEngine(catalog, content: content).treasure('hat');
    expect(shown.picture, same(content.treasures.single.picture));

    expect(
      () => VoyageContent.fromJson(hat(color: 'red')),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('voyage.treasures[0].picture[1]'),
        ),
      ),
    );
  });

  test('one from another device gets the picture of the cards here', () {
    Treasure sent(String id) => Treasure(id: id, name: 'Sent', text: 'Sent.');
    final compass = sent('compass').picturedIn(catalog);
    expect(compass.picture, isNotEmpty);
    expect(compass.name, 'Sent');
    expect(sent('unknown').picturedIn(catalog).picture, isEmpty);

    final content = VoyageContent.fromJson(hat());
    CardPackManifest pack(String id, VoyageContent voyage) => CardPackManifest(
      packId: id,
      name: id,
      version: '1',
      cards: [
        CardDefinition(
          id: '${id.toUpperCase()}-001',
          name: id,
          type: .character,
          colors: const {.red},
          cost: 1,
          power: 1000,
        ),
      ],
      voyage: voyage,
    );
    final packed = CardCatalog.merge([pack('own', content)]);
    expect(
      sent('hat').picturedIn(packed).picture,
      same(content.treasures.single.picture),
    );
    expect(sent('compass').picturedIn(packed).picture, isEmpty);

    // Only the first pack with a voyage counts, as for the voyage itself.
    final two = CardCatalog.merge([
      pack('one', const VoyageContent()),
      pack('two', content),
    ]);
    expect(sent('compass').picturedIn(two).picture, isNotEmpty);
    expect(sent('hat').picturedIn(two).picture, isEmpty);
  });
}
