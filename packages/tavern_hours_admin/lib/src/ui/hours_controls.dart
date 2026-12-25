import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../cubit/hours_admin_cubit.dart';
import 'hours_admin_strings.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget hoursControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_hours_admin_$id',
  child: build(ValueKey('tavern_hours_admin_$id')),
);

/// A form in a dialog. It stays open until the server has saved it, so that a
/// lost connection loses nobody's typing. It closes too when the server no
/// longer accepts the person, because the app then takes them elsewhere.
class HoursDialog extends StatefulWidget {
  /// Creates a dialog with [fields].
  const HoursDialog({
    required this.title,
    required this.fields,
    required this.check,
    required this.send,
    this.saveLabel,
    super.key,
  });

  /// What the form does.
  final String title;

  /// The form itself.
  final List<Widget> fields;

  /// Says what is wrong with the form as a whole, once each field is fine.
  final String? Function() check;

  /// Sends the form, which is valid now.
  final Future<ApiResult<void>> Function() send;

  /// What the button says, if not "Save".
  final String? saveLabel;

  @override
  State<HoursDialog> createState() => _HoursDialogState();
}

class _HoursDialogState extends State<HoursDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _isBusy = false;
  bool _wasInvalid = false;
  String? _problem;

  Future<void> _save() async {
    if (_isBusy) {
      return;
    }
    if (!_formKey.currentState!.validate()) {
      setState(() => _wasInvalid = true);
      return;
    }
    final problem = widget.check();
    setState(() {
      _isBusy = problem == null;
      _problem = problem;
    });
    if (problem != null) {
      return;
    }
    final strings = HoursAdminStrings.of(context);
    final result = await widget.send();
    if (!mounted) {
      return;
    }
    // Someone who is no longer an admin has nothing to do here either.
    if (result.isOk || isRefusal(result.errorOrNull)) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _problem = strings.explain(result.errorOrNull!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = HoursAdminStrings.of(context);
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_hours_admin_dialog'),
        scrollable: true,
        title: Text(widget.title),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _formKey,
            // From then on, a mark goes as soon as the text is right.
            autovalidateMode: _wasInvalid ? .onUserInteraction : .disabled,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy,
              child: AbsorbPointer(
                absorbing: _isBusy,
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    ...widget.fields,
                    if (_problem case final problem?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          problem,
                          key: const ValueKey('tavern_hours_admin_error'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          hoursControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          hoursControl(
            'save_button',
            (key) => FilledButton(
              key: key,
              onPressed: _isBusy ? null : _save,
              child: Text(
                _isBusy ? strings.loading : widget.saveLabel ?? strings.save,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
