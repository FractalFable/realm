import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'gallery.dart';

/// Shows what opens on top of the page.
class Forms extends StatefulWidget {
  /// Creates the examples.
  const Forms({super.key});

  @override
  State<Forms> createState() => _FormsState();
}

class _FormsState extends State<Forms> {
  Future<void> _ask() async {
    final toasts = RealmToasts.of(context);
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        key: const ValueKey('gallery_dialog'),
        title: const Text('Send the dragon home?'),
        content: const Text('It is asleep, and it has done nothing wrong.'),
        actions: [
          RealmButton.quiet(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Let it sleep'),
          ),
          RealmButton.danger(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send it home'),
          ),
        ],
      ),
    );
    toasts.show(isSure ?? false ? 'It flew away' : 'It sleeps on');
  }

  void _openSheet() => showRealmSheet<void>(
    context: context,
    label: 'A sheet',
    builder: (context) => Padding(
      padding: const .all(24),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          Text('A sheet', style: context.texts.heading),
          const Text('It comes up from the bottom of the screen.'),
          RealmButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
  ).ignore();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 32,
    children: [
      Section(
        title: 'On top',
        children: [
          Wrap(
            spacing: 8,
            children: [
              RealmButton.outline(
                onPressed: () => _ask().ignore(),
                child: const Text('Dialog'),
              ),
              RealmButton.outline(
                onPressed: _openSheet,
                child: const Text('Sheet'),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
