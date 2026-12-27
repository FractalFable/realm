import 'package:corsair_core/corsair_core.dart';

/// Something that plays many matches with the cards of [catalog] as fast as
/// this device can: on all cores in a browser, and elsewhere on this thread.
PairPlayer openPairPlayer(CardCatalog catalog) => LocalPairPlayer(catalog);
