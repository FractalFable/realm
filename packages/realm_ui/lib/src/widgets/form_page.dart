import 'package:flutter/widgets.dart';

import '../art/forest.dart';
import 'card.dart';

/// Puts a form in the middle of the screen, also on a phone with its keyboard
/// open.
class RealmFormPage extends StatelessWidget {
  /// Creates a card with [child] in front of a forest.
  const RealmFormPage({required this.child, super.key});

  /// The form.
  final Widget child;

  @override
  Widget build(BuildContext context) => ForestScene(
    child: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: RealmCard(
              child: Padding(padding: const EdgeInsets.all(20), child: child),
            ),
          ),
        ),
      ),
    ),
  );
}
