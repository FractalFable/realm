import 'package:web/web.dart';

/// Leaves the app for the payment [page], in the same tab, because it sends the
/// guest back here.
void openPaymentPage(Uri page) => window.location.assign('$page');
