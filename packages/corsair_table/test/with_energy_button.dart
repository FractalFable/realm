import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// [app] for a player who gives Energy with a button, as on a phone, and not
/// from the pool.
Widget withEnergyButton(Widget app) {
  final looks = PlayerLooks(MemoryAppStorage())
    ..look = const PlayerLook(energyGiving: .button);
  addTearDown(looks.dispose);
  return LookScope(looks: looks, child: app);
}
