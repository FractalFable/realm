import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

/// Starts the app once the server has said what it is called and offers.
class BootstrapGate extends StatefulWidget {
  /// Creates a gate in front of the app that [builder] makes.
  const BootstrapGate({required this.api, required this.builder, super.key});

  /// Reaches the server.
  final ApiClient api;

  /// Builds the whole app, including its [RealmApp].
  final Widget Function(AppBootstrap bootstrap) builder;

  @override
  State<BootstrapGate> createState() => _BootstrapGateState();
}

class _BootstrapGateState extends State<BootstrapGate> {
  /// The answer of the server, or `null` until it comes.
  ApiResult<AppBootstrap>? _answer;

  @override
  void initState() {
    super.initState();
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final answer = await widget.api.call(
      getGrimoireBootstrap,
      const EmptyPayload(),
    );
    if (mounted) {
      setState(() => _answer = answer);
    }
  }

  void _retry() {
    setState(() => _answer = null);
    unawaited(_ask());
  }

  @override
  Widget build(BuildContext context) => switch (_answer) {
    Ok(:final value) => widget.builder(value),
    null => _still(const RealmSpinner(semanticsLabel: 'Loading')),
    Err() => _still(
      Column(
        mainAxisSize: .min,
        spacing: 16,
        children: [
          const Text('We could not reach the server.', textAlign: .center),
          Semantics(
            identifier: 'grimoire_start_retry_button',
            child: RealmButton(
              key: const ValueKey('grimoire_start_retry_button'),
              onPressed: _retry,
              child: const Text('Try again'),
            ),
          ),
        ],
      ),
    ),
  };

  /// Without pages, because those would replace the address that the app needs,
  /// such as an invite link.
  static Widget _still(Widget child) => RealmApp.still(
    still: RealmPage(
      child: Center(
        child: Padding(padding: const EdgeInsets.all(24), child: child),
      ),
    ),
  );
}
