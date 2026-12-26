import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'tables_strings.dart';

/// Asks whether to do [action], after saying in [text] what that does.
Future<bool> confirmAction(
  BuildContext context, {
  required String action,
  required String name,
  required String text,
}) async {
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('tavern_tables_confirm_dialog'),
      scrollable: true,
      title: Text('$action: $name'),
      content: Text(text),
      actions: [
        _CancelButton(onPressed: () => Navigator.pop(context)),
        Semantics(
          identifier: 'tavern_tables_confirm_button',
          child: FilledButton(
            key: const ValueKey('tavern_tables_confirm_button'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ),
      ],
    ),
  );
  return isSure ?? false;
}

/// Asks for the name and zone of [table], or of a new one, and saves them with
/// [send]. It stays open until that has worked, so that nobody types twice.
Future<void> editTable(
  BuildContext context, {
  required TableDto? table,
  required List<String> zones,
  required Future<ApiResult<void>> Function(SaveTableRequest request) send,
}) => showDialog(
  context: context,
  barrierDismissible: false, // A stray tap would lose what is typed.
  builder: (_) => _TableDialog(table: table, zones: zones, send: send),
);

class _CancelButton extends StatelessWidget {
  const _CancelButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_tables_cancel_button',
    child: TextButton(
      key: const ValueKey('tavern_tables_cancel_button'),
      onPressed: onPressed,
      child: Text(TablesStrings.of(context).cancel),
    ),
  );
}

class _TableDialog extends StatefulWidget {
  const _TableDialog({
    required this.table,
    required this.zones,
    required this.send,
  });

  final TableDto? table;
  final List<String> zones;
  final Future<ApiResult<void>> Function(SaveTableRequest request) send;

  @override
  State<_TableDialog> createState() => _TableDialogState();
}

class _TableDialogState extends State<_TableDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.table?.name);
  late final _zone = TextEditingController(text: widget.table?.zone);
  bool _isBusy = false;
  ApiError? _error;

  @override
  void dispose() {
    _name.dispose();
    _zone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final zone = _zone.text.trim();
    final result = await widget.send(
      .new(
        id: widget.table?.id,
        name: _name.text.trim(),
        zone: zone.isEmpty ? null : zone,
      ),
    );
    if (!mounted) {
      return;
    }
    final isRefused = switch (result.errorOrNull?.code) {
      .unauthorized || .forbidden => true,
      _ => false,
    };
    // Someone who is no longer an admin has nothing to save here.
    if (result.isOk || isRefused) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _error = result.errorOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = TablesStrings.of(context);
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_tables_edit_dialog'),
        scrollable: true,
        title: Text(widget.table == null ? strings.add : strings.edit),
        content: SizedBox(
          width: 400,
          child: Form(
            key: _formKey,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy,
              child: AbsorbPointer(
                absorbing: _isBusy,
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    _field('name', strings.name, _name, isOptional: false),
                    _field('zone', strings.zone, _zone, isOptional: true),
                    if (widget.zones.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final zone in widget.zones)
                            ActionChip(
                              key: ValueKey('tavern_tables_zone_$zone'),
                              label: Text(zone),
                              onPressed: () => _zone.text = zone,
                            ),
                        ],
                      ),
                    if (error != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          strings.explain(error),
                          key: const ValueKey('tavern_tables_error'),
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
          _CancelButton(
            onPressed: _isBusy ? null : () => Navigator.pop(context),
          ),
          Semantics(
            identifier: 'tavern_tables_save_button',
            child: FilledButton(
              key: const ValueKey('tavern_tables_save_button'),
              onPressed: _isBusy ? null : _save,
              child: Text(_isBusy ? strings.loading : strings.save),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    String id,
    String label,
    TextEditingController controller, {
    required bool isOptional,
  }) => Semantics(
    identifier: 'tavern_tables_${id}_field',
    child: TextFormField(
      key: ValueKey('tavern_tables_${id}_field'),
      controller: controller,
      autofocus: id == 'name',
      textCapitalization: .sentences,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        errorMaxLines: 3,
      ),
      onFieldSubmitted: (_) => _save(),
      validator: (text) {
        final isEmpty = text == null || text.trim().isEmpty;
        return isEmpty && isOptional || normalizeTableName(text ?? '') != null
            ? null
            : TablesStrings.of(context).invalidName;
      },
    ),
  );
}
