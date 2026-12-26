import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/card_lists_cubit.dart';
import '../cubit/card_lists_state.dart';

/// Says why a change was refused, or that changes wait for a connection.
/// Nothing if all is well.
class ListsNotice extends StatelessWidget {
  /// Creates the notice for [state].
  const ListsNotice({required this.state, super.key});

  /// The lists.
  final CardListsReady state;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final (text, icon, ground, ink) = switch (state) {
      CardListsReady(:final problem?) => (
        'That was not saved. $problem',
        RealmIcons.warningCircle,
        colors.dangerSoft,
        colors.onDangerSoft,
      ),
      CardListsReady(:final moveProblem?) => (
        'Some cards are only on this device. $moveProblem',
        RealmIcons.warningCircle,
        colors.emberSoft,
        colors.onEmberSoft,
      ),
      CardListsReady(isSynced: false) => (
        'Saved on this device. Your account gets the changes once you are '
            'online and signed in.',
        RealmIcons.cloudSlash,
        colors.emberSoft,
        colors.onEmberSoft,
      ),
      _ => (null, RealmIcons.check, colors.surface, colors.ink),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      child: text == null
          ? const SizedBox.shrink()
          : Container(
              key: const ValueKey('corsair_lists_notice'),
              padding: const .symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: ground,
                borderRadius: Leaf.small,
              ),
              child: Row(
                spacing: 8,
                children: [
                  Icon(icon, size: 20, color: ink),
                  Expanded(
                    child: Text(text, style: texts.small.copyWith(color: ink)),
                  ),
                  if (!state.isSynced)
                    Semantics(
                      identifier: 'corsair_lists_send',
                      child: RealmIconButton(
                        key: const ValueKey('corsair_lists_send'),
                        tooltip: 'Send now',
                        color: ink,
                        onPressed: () =>
                            unawaited(context.read<CardListsCubit>().refresh()),
                        icon: const Icon(RealmIcons.arrowCounterClockwise),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
