import 'package:realm_web_worker/worker.dart';

import '../thread/think.dart';

/// The program of a web worker, for reviews, the coach, and the bot.
void main() => runAsWorker(think);
