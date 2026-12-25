import 'dart:async';

import 'package:flutter/widgets.dart';

/// Builds again every minute. Guests leave the app open, also until an event is
/// over, and past midnight.
mixin EveryMinute<T extends StatefulWidget> on State<T> {
  late final Timer _everyMinute;

  @override
  void initState() {
    super.initState();
    _everyMinute = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _everyMinute.cancel();
    super.dispose();
  }
}
