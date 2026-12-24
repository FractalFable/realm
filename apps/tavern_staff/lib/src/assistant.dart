import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_assistant/tavern_assistant.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';

/// Keeps the conversation with the assistant while the person looks at other
/// screens, and until somebody else or nobody is signed in.
///
/// It belongs above the router: the displays of the bar and the kitchen take the
/// place of everything below it.
class AssistantKeeper extends StatefulWidget {
  /// Creates a keeper around [child]. It needs an [AssistantRepository] and a
  /// [SessionCubit] above it.
  const AssistantKeeper({required this.child, super.key});

  /// What can show the conversation.
  final Widget child;

  @override
  State<AssistantKeeper> createState() => _AssistantKeeperState();
}

class _AssistantKeeperState extends State<AssistantKeeper> {
  late AssistantCubit _conversation = _start();

  AssistantCubit _start() {
    // Answers can come after the person has signed out.
    final sessions = context.read<SessionCubit>();
    return AssistantCubit(
      context.read<AssistantRepository>(),
      onRefused: () => unawaited(sessions.refresh()),
    );
  }

  void _startAgain() {
    unawaited(_conversation.close());
    setState(() => _conversation = _start());
  }

  @override
  void dispose() {
    unawaited(_conversation.close());
    super.dispose();
  }

  static String? _person(SessionState state) =>
      state is SignedIn ? state.session.accountId : null;

  @override
  Widget build(BuildContext context) =>
      BlocListener<SessionCubit, SessionState>(
        listenWhen: (before, now) => _person(before) != _person(now),
        listener: (_, _) => _startAgain(),
        child: BlocProvider.value(value: _conversation, child: widget.child),
      );
}
