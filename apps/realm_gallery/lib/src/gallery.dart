import 'package:flutter/widgets.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'controls.dart';
import 'forms.dart';

/// The colors to try. The last ones are hard to read as they are.
const brands = [
  ('Moss', 0xFF2E6B4A),
  ('Plum', 0xFF6B2D5C),
  ('Lake', 0xFF1D4ED8),
  ('Lemon', 0xFFFFEE58),
  ('Coal', 0xFF101010),
];

/// Shows everything that `realm_ui` has.
class Gallery extends StatefulWidget {
  /// Creates the gallery.
  const Gallery({
    super.key,
    this.brightness,
    this.brand = 0,
    this.finish = .leaf,
  });

  /// Light or dark to start with, or `null` to follow the device.
  final Brightness? brightness;

  /// Which of the [brands] to start with.
  final int brand;

  /// What everything is made of to start with.
  final RealmFinish finish;

  @override
  State<Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<Gallery> {
  late int _brand = widget.brand;
  late Brightness? _brightness = widget.brightness;
  late RealmFinish _finish = widget.finish;

  @override
  Widget build(BuildContext context) => RealmApp(
    title: 'Realm gallery',
    branding: AppBranding(
      name: 'Example Realm',
      primaryColorArgb: brands[_brand].$2,
    ),
    brightness: _brightness,
    finish: _finish,
    home: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    const destinations = [
      RealmDestination(icon: Icon(RealmIcons.leaf), label: 'Components'),
      RealmDestination(
        icon: RealmBadge(count: 2, child: Icon(RealmIcons.scroll)),
        label: 'Nothing here',
      ),
    ];
    final isWide = MediaQuery.sizeOf(context).width >= 900;
    return RealmPage(
      topBar: const RealmTopBar(title: Text('Realm gallery')),
      bottomBar: isWide
          ? null
          : RealmNavBar(
              destinations: destinations,
              selected: 0,
              onSelected: (_) {},
            ),
      child: Row(
        crossAxisAlignment: .stretch,
        children: [
          if (isWide)
            RealmNavRail(
              destinations: destinations,
              selected: 0,
              onSelected: (_) {},
            ),
          Expanded(child: _components()),
        ],
      ),
    );
  }

  Widget _components() => ListView(
    padding: const .only(bottom: 32),
    children: [
      const _Hero(),
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: const .all(16),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 32,
              children: [
                _Look(
                  brand: _brand,
                  brightness: _brightness,
                  finish: _finish,
                  onFinish: (finish) => setState(() => _finish = finish),
                  onBrand: (brand) => setState(() => _brand = brand),
                  onBrightness: (brightness) =>
                      setState(() => _brightness = brightness),
                ),
                const Controls(),
                const Forms(),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 300,
    child: ForestScene(
      child: Align(
        alignment: const Alignment(-0.8, -0.6),
        child: Padding(
          padding: const .symmetric(horizontal: 16),
          child: Semantics(
            header: true,
            child: Text('Realm', style: context.texts.display),
          ),
        ),
      ),
    ),
  );
}

class _Look extends StatelessWidget {
  const _Look({
    required this.brand,
    required this.brightness,
    required this.finish,
    required this.onBrand,
    required this.onBrightness,
    required this.onFinish,
  });

  final int brand;
  final Brightness? brightness;
  final RealmFinish finish;
  final ValueChanged<int> onBrand;
  final ValueChanged<Brightness?> onBrightness;
  final ValueChanged<RealmFinish> onFinish;

  @override
  Widget build(BuildContext context) => Section(
    title: 'Whose app is it?',
    children: [
      RealmSegments(
        segments: const [
          RealmSegment(value: null, child: Text('Device')),
          RealmSegment(
            value: Brightness.light,
            icon: Icon(RealmIcons.sun),
            child: Text('Light'),
          ),
          RealmSegment(
            value: Brightness.dark,
            icon: Icon(RealmIcons.moon),
            child: Text('Dark'),
          ),
        ],
        selected: brightness,
        onSelected: onBrightness,
      ),
      RealmSegments(
        segments: const [
          RealmSegment(value: RealmFinish.leaf, child: Text('Leaves')),
          RealmSegment(value: RealmFinish.ink, child: Text('Ink')),
        ],
        selected: finish,
        onSelected: onFinish,
      ),
      if (finish == .ink) const InkTitle(child: Text('A title on paper')),
      Wrap(
        spacing: 8,
        children: [
          for (final (index, (name, _)) in brands.indexed)
            Semantics(
              identifier: 'gallery_brand_$index',
              child: RealmChip(
                key: ValueKey('gallery_brand_$index'),
                selected: index == brand,
                onSelected: (_) => onBrand(index),
                child: Text(name),
              ),
            ),
        ],
      ),
    ],
  );
}

/// A part of the gallery.
class Section extends StatelessWidget {
  /// Creates a part with its [children] below each other.
  const Section({required this.title, required this.children, super.key});

  /// What is shown here.
  final String title;

  /// The examples.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    spacing: 12,
    children: [
      Semantics(header: true, child: Text(title, style: context.texts.heading)),
      ...children,
    ],
  );
}
