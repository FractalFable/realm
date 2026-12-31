/// Builds a deck from a picture of one: reads it on the device, and lets the
/// player check what was unclear.
library;

export 'src/reading/scan_job.dart' show ScanJob;
export 'src/reading/start_scan.dart' show RunningScan, StartScan;
export 'src/repositories/card_print_repository.dart';
export 'src/ui/deck_scan_dialog.dart' show PickPicture, showDeckScanDialog;
export 'src/ui/scan_parts.dart' show ScanArtBuilder;
