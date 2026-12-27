import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'gallery.dart';

/// Shows what people fill in, and what opens on top of the page.
class Forms extends StatefulWidget {
  /// Creates the examples.
  const Forms({super.key});

  @override
  State<Forms> createState() => _FormsState();
}

class _FormsState extends State<Forms> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  int? _table;
  DateTime? _day;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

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

  Future<void> _pickDay() async {
    final day = await showRealmDatePicker(
      context: context,
      first: DateTime(2026),
      last: DateTime(2028),
      initial: _day ?? DateTime(2026, 12, 25),
    );
    if (day != null && mounted) {
      setState(() => _day = day);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 32,
    children: [
      Form(
        key: _form,
        child: Section(
          title: 'Fields',
          children: [
            RealmTextField(
              key: const ValueKey('gallery_name'),
              controller: _name,
              label: 'Name',
              hint: 'House lager',
              helper: 'What guests see on the menu',
              validator: (name) =>
                  name!.trim().isEmpty ? 'Please give it a name.' : null,
            ),
            const RealmTextField(
              label: 'Price',
              keyboardType: TextInputType.number,
              suffix: Text('EUR'),
              error: 'This is not a price.',
            ),
            const RealmTextField(label: 'Notes', minLines: 3, maxLines: 6),
            const RealmTextField(label: 'Not now', enabled: false),
            RealmSelect<int>(
              key: const ValueKey('gallery_table'),
              label: 'Table',
              value: _table,
              options: [
                for (final table in const [1, 2, 3])
                  RealmOption(value: table, child: Text('Table $table')),
              ],
              onChanged: (table) => setState(() => _table = table),
              validator: (table) => table == null ? 'Choose a table.' : null,
            ),
            RealmButton(
              key: const ValueKey('gallery_check'),
              onPressed: () => _form.currentState!.validate(),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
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
              RealmButton.outline(
                key: const ValueKey('gallery_day'),
                onPressed: () => _pickDay().ignore(),
                child: Text(switch (_day) {
                  final day? => '${day.day}. ${day.month}. ${day.year}',
                  null => 'Pick a day',
                }),
              ),
              RealmMenuButton<String>(
                tooltip: 'What to do',
                options: const [
                  RealmOption(
                    value: 'Edited',
                    icon: Icon(RealmIcons.edit),
                    child: Text('Edit'),
                  ),
                  RealmOption(
                    value: 'Deleted',
                    icon: Icon(RealmIcons.delete),
                    child: Text('Delete'),
                  ),
                ],
                onSelected: RealmToasts.of(context).show,
              ),
            ],
          ),
          const RealmSelectableText('A text to select and copy'),
          const RealmSelectionArea(
            child: Column(
              crossAxisAlignment: .start,
              children: [Text('Two lines to select'), Text('and copy at once')],
            ),
          ),
        ],
      ),
    ],
  );
}
