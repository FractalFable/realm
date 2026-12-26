import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'gallery.dart';

/// Shows what people tap on, and what says how it goes.
class Controls extends StatefulWidget {
  /// Creates the examples.
  const Controls({super.key});

  @override
  State<Controls> createState() => _ControlsState();
}

class _ControlsState extends State<Controls> {
  final _allergens = {'Gluten'};
  bool _isOn = true;
  bool _isTicked = true;
  String _size = 'Small';
  int _days = 7;
  int _step = 2;

  static void _nothing() {}

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 32,
    children: [
      _texts(context),
      _buttons(),
      _chips(),
      _rows(),
      _places(),
      _progress(),
    ],
  );

  Widget _texts(BuildContext context) => Section(
    title: 'Words',
    children: [
      Text('The title of a page', style: context.texts.title),
      Text('The name of a row', style: context.texts.name),
      const Text('Text, with čšž, ß, and €1,234.50.'),
      Text('A remark below something', style: context.texts.small),
      Text('A tiny label', style: context.texts.tiny),
    ],
  );

  Widget _buttons() => const Section(
    title: 'Buttons',
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          RealmButton(
            onPressed: _nothing,
            icon: Icon(RealmIcons.send),
            child: Text('Send'),
          ),
          RealmButton.soft(onPressed: _nothing, child: Text('Soft')),
          RealmButton.outline(onPressed: _nothing, child: Text('Outline')),
          RealmButton.quiet(onPressed: _nothing, child: Text('Quiet')),
          RealmButton.danger(onPressed: _nothing, child: Text('Delete')),
          RealmButton(onPressed: null, child: Text('Not now')),
          RealmButton.outline(onPressed: null, child: Text('Not now')),
        ],
      ),
      Wrap(
        spacing: 4,
        children: [
          RealmIconButton(
            icon: Icon(RealmIcons.edit),
            tooltip: 'Edit',
            onPressed: _nothing,
          ),
          RealmIconButton.main(
            icon: Icon(RealmIcons.add),
            tooltip: 'Add',
            onPressed: _nothing,
          ),
          RealmIconButton(
            icon: Icon(RealmIcons.delete),
            tooltip: 'Delete',
            onPressed: null,
          ),
        ],
      ),
    ],
  );

  Widget _chips() => Section(
    title: 'Choices',
    children: [
      Wrap(
        spacing: 8,
        children: [
          for (final name in const ['Gluten', 'Milk', 'Celery'])
            RealmChip(
              selected: _allergens.contains(name),
              onSelected: (isOn) => setState(
                () => isOn ? _allergens.add(name) : _allergens.remove(name),
              ),
              child: Text(name),
            ),
          const RealmChip.action(
            onPressed: _nothing,
            icon: Icon(RealmIcons.magicWand),
            child: Text('Suggest'),
          ),
        ],
      ),
      RealmSegments(
        segments: const [
          RealmSegment(value: 1, child: Text('Day')),
          RealmSegment(value: 7, child: Text('Week')),
          RealmSegment(value: 30, child: Text('Month')),
        ],
        selected: _days,
        onSelected: (days) => setState(() => _days = days),
      ),
      const RealmSegments(
        segments: [
          RealmSegment(value: true, child: Text('Closed')),
          RealmSegment(value: false, child: Text('Open')),
        ],
        selected: true,
        onSelected: null,
      ),
      const RealmChip(selected: true, onSelected: null, child: Text('Always')),
      const Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          RealmTag(child: Text('Calm')),
          RealmTag(tone: .brand, child: Text('Brand')),
          RealmTag(
            tone: .good,
            icon: Icon(RealmIcons.leaf),
            child: Text('Ready'),
          ),
          RealmTag(tone: .attention, child: Text('Waiting')),
          RealmTag(tone: .bad, child: Text('Late')),
        ],
      ),
    ],
  );

  Widget _rows() => Section(
    title: 'Cards and rows',
    children: [
      const RealmCard(
        onPressed: _nothing,
        padding: .all(16),
        child: SizedBox(width: double.infinity, child: Text('A card to tap')),
      ),
      const RealmCard(
        selected: true,
        padding: .all(16),
        child: SizedBox(
          height: 24,
          child: Row(
            children: [
              Flexible(child: Text('Chosen')),
              RealmDivider.vertical(space: 24),
              Flexible(child: Text('A card')),
            ],
          ),
        ),
      ),
      const RealmCard(
        padding: .all(24),
        child: Column(
          spacing: 12,
          children: [
            SleepingDragon(),
            SizedBox(
              width: double.infinity,
              child: Text('No orders. All is quiet.', textAlign: .center),
            ),
          ],
        ),
      ),
      RealmCard(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            const RealmTile(
              leading: Icon(RealmIcons.beerStein),
              title: Text('House lager'),
              subtitle: Text('Crisp and light'),
              trailing: Text('€3.80'),
              onPressed: _nothing,
            ),
            const RealmDivider(),
            const RealmTile(
              title: Text('The one that is open'),
              selected: true,
            ),
            const RealmDivider(),
            Semantics(
              identifier: 'gallery_switch',
              child: RealmSwitchTile(
                key: const ValueKey('gallery_switch'),
                title: const Text('Events'),
                subtitle: Text(
                  _isOn ? 'The switch is on' : 'The switch is off',
                ),
                value: _isOn,
                onChanged: (isOn) => setState(() => _isOn = isOn),
              ),
            ),
            RealmCheckTile(
              title: const Text('Mint'),
              value: _isTicked,
              onChanged: (isOn) => setState(() => _isTicked = isOn),
            ),
            RadioGroup<String>(
              groupValue: _size,
              onChanged: (size) => setState(() => _size = size ?? _size),
              child: Column(
                children: [
                  for (final size in const ['Small', 'Large'])
                    RealmRadioTile(value: size, title: Text(size)),
                ],
              ),
            ),
            const RealmDivider(),
            const RealmExpansion(
              title: Text('More'),
              children: [RealmTile(title: Text('Here it is'))],
            ),
          ],
        ),
      ),
    ],
  );

  Widget _places() => Section(
    title: 'Where it is',
    children: [
      RealmSlider(
        label: 'Step',
        value: _step,
        max: 5,
        onChanged: (step) => setState(() => _step = step),
      ),
      const RealmSlider(label: 'Not now', value: 0, max: 0, onChanged: null),
      Text('Step $_step of 5'),
      const SizedBox(
        height: 120,
        child: RealmTabs(
          tabs: [
            RealmTab(
              label: 'Cards',
              child: Center(child: Text('All cards')),
            ),
            RealmTab(
              label: 'Deck',
              child: Center(child: Text('One deck')),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _progress() => const Section(
    title: 'How it goes',
    children: [
      Wrap(
        spacing: 24,
        runSpacing: 24,
        crossAxisAlignment: .center,
        children: [
          RealmSpinner(semanticsLabel: 'Loading'),
          SizedBox(
            width: 200,
            child: RealmProgressBar(value: 0.6, semanticsLabel: 'Keg'),
          ),
          RealmBadge(count: 3, child: Icon(RealmIcons.bell)),
        ],
      ),
    ],
  );
}
