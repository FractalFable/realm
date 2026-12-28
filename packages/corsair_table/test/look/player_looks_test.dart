import 'dart:convert';

import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  test('everything that was chosen is still there the next time', () {
    final storage = MemoryAppStorage();
    const look = PlayerLook(
      mine: SideLook(sleeve: DrawnDesign(.stars, .night)),
      theirs: SideLook(mat: DrawnDesign(.planks, .amber)),
      isOneMat: true,
      matStrength: 3,
      showsPlaces: false,
    );
    PlayerLooks(storage).look = look;
    expect(PlayerLooks(storage).look, look);
    PlayerLooks(storage).look = const PlayerLook();
    expect(PlayerLooks(storage).look, const PlayerLook());
  });

  test('what this version does not know looks as the app comes', () {
    final storage = MemoryAppStorage();
    storage.texts['look'] = jsonEncode({
      'mine': {
        'mat': {'pattern': 'holograms', 'color': 'ocean'},
        'sleeve': {'pattern': 'waves', 'color': 'teal'},
      },
      'theirs': 7,
      'matStrength': 99,
    });
    expect(
      PlayerLooks(storage).look,
      const PlayerLook(
        mine: SideLook(sleeve: DrawnDesign(.waves, .teal)),
        matStrength: 10,
      ),
    );
    storage.texts['look'] = '{"mine":';
    expect(PlayerLooks(storage).look, const PlayerLook());
  });

  test('says when the device has no room to keep it', () {
    final storage = MemoryAppStorage()..isFull = true;
    final looks = PlayerLooks(storage);
    const look = PlayerLook(isOneMat: true);
    expect(looks.choose(look), isFalse);
    expect(looks.look, look);
    expect(PlayerLooks(storage).look, const PlayerLook());
  });
}
