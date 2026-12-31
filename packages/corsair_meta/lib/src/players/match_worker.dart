import 'package:realm_web_worker/worker.dart';

import 'play_pairs.dart';

/// The program of a web worker.
void main() => runAsWorker(playPairs);
