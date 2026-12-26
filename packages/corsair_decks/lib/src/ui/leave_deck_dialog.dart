import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_builder_cubit.dart';
import '../cubit/deck_builder_state.dart';

/// Asks what to do with unsaved changes before something replaces the open
/// deck. Returns whether to go on: at once if there is nothing to lose, or when
/// the player has saved the deck or gives the changes up.
///
/// Needs a [DeckBuilderCubit] above [context].
Future<bool> confirmLeavingDeck(BuildContext context) async {
  final cubit = context.read<DeckBuilderCubit>();
  if (!cubit.hasWorkToLose) {
    return true;
  }
  final mayLeave = await showRealmDialog<bool>(
    context: context,
    builder: (_) => _LeaveDeckDialog(cubit: cubit),
  );
  return mayLeave ?? false;
}

class _LeaveDeckDialog extends StatefulWidget {
  const _LeaveDeckDialog({required this.cubit});

  final DeckBuilderCubit cubit;

  @override
  State<_LeaveDeckDialog> createState() => _LeaveDeckDialogState();
}

class _LeaveDeckDialogState extends State<_LeaveDeckDialog> {
  late final String _name = switch (widget.cubit.openDeck?.draftName.trim()) {
    final name? when name.isNotEmpty => '"$name"',
    _ => 'This deck',
  };
  bool _isSaving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _isSaving = true;
      _error = null;
    });
    final isSaved = await widget.cubit.saveActiveDeck();
    if (!mounted) {
      return;
    }
    if (isSaved) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _isSaving = false;
      _error =
          widget.cubit.openDeck?.statusMessage ??
          'The deck could not be saved.';
    });
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<DeckBuilderCubit, DeckBuilderState>(
        bloc: widget.cubit,
        builder: _build,
      );

  Widget _build(BuildContext context, DeckBuilderState state) => PopScope(
    canPop: !_isSaving,
    child: RealmDialog(
      key: const ValueKey('corsair_decks_leave_dialog'),
      title: const Text('Save your changes?'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 12,
        children: [
          Text(
            '$_name has changes that are not saved. They are lost if you go on '
            'without saving.',
          ),
          if (state is! DeckBuilderReady)
            const Text(
              'Your saved decks are not loaded, so this one cannot be saved '
              'right now.',
              key: ValueKey('corsair_decks_leave_not_loaded'),
            )
          else if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                key: const ValueKey('corsair_decks_leave_error'),
                style: TextStyle(color: context.colors.danger),
              ),
            ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_decks_leave_cancel',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_decks_leave_cancel'),
            onPressed: _isSaving
                ? null
                : () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
        ),
        Semantics(
          identifier: 'corsair_decks_leave_discard',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_decks_leave_discard'),
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(true),
            child: const Text('Don’t Save'),
          ),
        ),
        Semantics(
          identifier: 'corsair_decks_leave_save',
          child: RealmButton(
            key: const ValueKey('corsair_decks_leave_save'),
            autofocus: true,
            // It can be saving already, from before the player wanted to leave.
            onPressed: switch (state) {
              DeckBuilderReady(isSaving: false) when !_isSaving =>
                () => unawaited(_save()),
              _ => null,
            },
            child: Text(switch (state) {
              DeckBuilderReady(isSaving: true) => 'Saving...',
              _ => 'Save',
            }),
          ),
        ),
      ],
    ),
  );
}
