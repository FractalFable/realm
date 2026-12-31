import 'package:realm_web_worker/worker.dart';

import 'scan_job.dart';

/// The program of a web worker that reads one picture.
void main() => runAsWorker(readPicture);
