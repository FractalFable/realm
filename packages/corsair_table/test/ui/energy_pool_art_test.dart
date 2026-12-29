import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/energy_pool_art.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final look in EnergyGiving.values.where((look) => look.hasPool)) {
    testWidgets('the ${look.name} is drawn with any amount', (tester) async {
      final amounts = [
        (0, 0),
        (-1, 5),
        for (final total in [5, 10, 24])
          for (var count = 0; count <= total; count++) (count, total),
      ];
      for (final (count, total) in amounts) {
        for (final size in const [Size(132, 88), Size(72, 44), Size(20, 90)]) {
          await tester.pumpWidget(
            Center(
              child: SizedBox.fromSize(
                size: size,
                child: EnergyPoolArt(look: look, count: count, total: total),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          // Each piece that is taken starts inside the picture.
          for (var i = 0; i < count; i++) {
            expect(
              (Offset.zero & size).contains(energyPieceIn(look, size, i)),
              isTrue,
            );
          }
        }
      }
      for (var i = 0; i < 24; i++) {
        await tester.pumpWidget(EnergyPieceArt(look: look, index: i));
      }
      await tester.pumpWidget(const EnergyBurstArt());
      expect(tester.takeException(), isNull);
    });
  }
}
