import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../cubit/venue_code_cubit.dart';
import 'venue_code_strings.dart';

/// Shows staff the code that guests need, and lets them change it. Needs a
/// [VenueCodeCubit] above it.
class VenueCodeBar extends StatelessWidget {
  /// Creates the bar.
  const VenueCodeBar({super.key});

  Future<void> _change(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => _RenewDialog(cubit: context.read()),
  );

  @override
  Widget build(BuildContext context) {
    final strings = VenueCodeStrings.of(context);
    final cubit = context.watch<VenueCodeCubit>();
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 16,
          children: switch (cubit.state) {
            VenueCodeLoading() => [
              Text(strings.title, style: textTheme.titleSmall),
              SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: strings.loading,
                ),
              ),
            ],
            VenueCodeFailure(:final error) => [
              Semantics(
                liveRegion: true,
                child: Text(
                  '${strings.title}: ${strings.explain(error)}',
                  style: TextStyle(color: colorScheme.error),
                ),
              ),
              _button('retry_button', strings.retry, cubit.retry),
            ],
            VenueCodeReady(:final code) => [
              Column(
                mainAxisSize: .min,
                crossAxisAlignment: .start,
                children: [
                  Text(strings.title, style: textTheme.titleSmall),
                  Text(strings.hint, style: textTheme.bodySmall),
                ],
              ),
              Row(
                mainAxisSize: .min,
                spacing: 8,
                children: [
                  Semantics(
                    identifier: 'tavern_venue_code',
                    child: Text(
                      code.value,
                      key: const ValueKey('tavern_venue_code'),
                      style: textTheme.headlineSmall?.copyWith(
                        fontWeight: .bold,
                        letterSpacing: 4,
                      ),
                    ),
                  ),
                  _button(
                    'change_button',
                    strings.change,
                    () => _change(context),
                  ),
                ],
              ),
            ],
          },
        ),
      ),
    );
  }
}

class _RenewDialog extends StatefulWidget {
  const _RenewDialog({required this.cubit});

  final VenueCodeCubit cubit;

  @override
  State<_RenewDialog> createState() => _RenewDialogState();
}

class _RenewDialogState extends State<_RenewDialog> {
  bool _isSending = false;
  ApiError? _error;

  Future<void> _renew() async {
    setState(() {
      _isSending = true;
      _error = null;
    });
    final error = await widget.cubit.renew();
    if (!mounted) {
      return;
    }
    if (error == null) {
      // Somebody may have closed it just now, and then this would close more.
      if (ModalRoute.isCurrentOf(context) ?? false) {
        Navigator.of(context).pop();
      }
      return;
    }
    setState(() {
      _isSending = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = VenueCodeStrings.of(context);
    return AlertDialog(
      key: const ValueKey('tavern_venue_code_dialog'),
      scrollable: true,
      title: Text(strings.question),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 12,
        children: [
          Text(strings.warning),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                strings.explain(error),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        _button(
          'cancel_button',
          strings.cancel,
          () => Navigator.of(context).pop(),
        ),
        Semantics(
          identifier: 'tavern_venue_code_confirm_button',
          child: FilledButton(
            key: const ValueKey('tavern_venue_code_confirm_button'),
            onPressed: _isSending ? null : _renew,
            child: Text(strings.confirm),
          ),
        ),
      ],
    );
  }
}

Widget _button(String name, String label, void Function() onPressed) =>
    Semantics(
      identifier: 'tavern_venue_code_$name',
      child: TextButton(
        key: ValueKey('tavern_venue_code_$name'),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
