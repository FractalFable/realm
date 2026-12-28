import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

RealmPressable _control(String name, {bool isOn = true}) => RealmPressable(
  key: ValueKey(name),
  onPressed: isOn ? () {} : null,
  child: SizedBox(width: 100, height: 48, child: Text(name)),
);

void main() {
  Future<List<String>> missed(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF1565C0,
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
    return await controlsOutOfReach(tester.pumpAndSettle);
  }

  testWidgets('scrolls to what is below the edge', (tester) async {
    final page = SingleChildScrollView(
      child: Column(
        children: [_control('a'), const SizedBox(height: 2000), _control('b')],
      ),
    );
    expect(await missed(tester, page), isEmpty);
  });

  testWidgets('names what is outside of a page that does not scroll', (
    tester,
  ) async {
    final page = Stack(
      children: [
        Positioned(top: 580, left: 0, child: _control('cut')),
        Positioned(top: 0, left: 0, child: _control('whole')),
      ],
    );
    expect(await missed(tester, page), ['cut']);
  });

  testWidgets('names the end of a list that a bar half covers', (tester) async {
    final page = Stack(
      children: [
        SingleChildScrollView(
          child: Column(
            children: [
              _control('first'),
              const SizedBox(height: 2000),
              _control('last'),
            ],
          ),
        ),
        const Align(
          alignment: .bottomCenter,
          child: ColoredBox(
            color: Color(0xFF000000),
            child: SizedBox(height: 20, width: double.infinity),
          ),
        ),
      ],
    );
    expect(await missed(tester, page), ['last']);
  });

  testWidgets('does not scroll where a finger cannot', (tester) async {
    final page = SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(children: [const SizedBox(height: 700), _control('low')]),
    );
    expect(await missed(tester, page), ['low']);
  });

  testWidgets('checks text fields and sliders, too', (tester) async {
    Widget page({required bool isCovered}) => Stack(
      children: [
        Column(
          children: [
            RealmTextField(
              key: const ValueKey('field'),
              label: 'Name',
              suffix: RealmIconButton(
                key: const ValueKey('clear'),
                tooltip: 'Clear',
                onPressed: () {},
                icon: const Icon(RealmIcons.close),
              ),
            ),
            const RealmTextField(label: 'Off', enabled: false),
            RealmSlider(
              key: const ValueKey('slider'),
              label: 'Amount',
              value: 1,
              max: 3,
              onChanged: (_) {},
            ),
          ],
        ),
        if (isCovered)
          const Positioned.fill(child: ColoredBox(color: Color(0xFF000000))),
      ],
    );
    expect(await missed(tester, page(isCovered: false)), isEmpty);
    expect(await missed(tester, page(isCovered: true)), [
      'field',
      'clear',
      'slider',
    ]);
  });

  testWidgets('finds a header that leaves while people scroll', (tester) async {
    final page = CustomScrollView(
      slivers: [
        SliverFloatingHeader(child: _control('header')),
        SliverList.list(
          children: [for (var i = 0; i < 40; i++) _control('row $i')],
        ),
      ],
    );
    expect(await missed(tester, page), isEmpty);
  });

  testWidgets('scrolls a list and the page around it', (tester) async {
    final page = SingleChildScrollView(
      child: Column(
        children: [
          const SizedBox(height: 900),
          SizedBox(
            height: 300,
            child: ListView(
              children: [
                _control('top'),
                const SizedBox(height: 400),
                _control('end'),
              ],
            ),
          ),
        ],
      ),
    );
    expect(await missed(tester, page), isEmpty);
  });

  testWidgets('finds the rows of a list below the edge of its page', (
    tester,
  ) async {
    final page = SingleChildScrollView(
      child: Column(
        children: [
          const SizedBox(height: 400),
          SizedBox(
            height: 500,
            child: ListView(
              children: [for (var i = 0; i < 12; i++) _control('row $i')],
            ),
          ),
        ],
      ),
    );
    expect(await missed(tester, page), isEmpty);
  });

  testWidgets('scrolls through what is larger than the list around it', (
    tester,
  ) async {
    final page = SingleChildScrollView(
      child: Column(
        children: [
          const SizedBox(height: 700),
          SizedBox(
            height: 200,
            child: SingleChildScrollView(
              child: RealmPressable(
                onPressed: () {},
                child: const SizedBox(width: 100, height: 500),
              ),
            ),
          ),
        ],
      ),
    );
    expect(await missed(tester, page), isEmpty);
  });

  testWidgets('scrolls through what is larger than the screen', (tester) async {
    final page = SingleChildScrollView(
      child: RealmPressable(
        onPressed: () {},
        child: const SizedBox(width: 100, height: 900),
      ),
    );
    expect(await missed(tester, page), isEmpty);
  });

  testWidgets('leaves out what is off, and the page below a dialog', (
    tester,
  ) async {
    final page = Stack(
      children: [
        Positioned(top: 590, left: 0, child: _control('off', isOn: false)),
        Positioned(top: 590, left: 200, child: _control('below')),
      ],
    );
    expect(await missed(tester, page), ['below']);
    showRealmDialog<void>(
      context: tester.element(find.byKey(const ValueKey('below'))),
      builder: (_) => Center(child: _control('answer')),
    ).ignore();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('answer')), findsOneWidget);
    expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
  });

  testWidgets('leaves out a page in a navigator of its own below a dialog', (
    tester,
  ) async {
    final page = Navigator(
      onGenerateRoute: (_) => RealmPageRoute<void>(
        builder: (_) => Align(alignment: .topLeft, child: _control('below')),
      ),
    );
    expect(await missed(tester, page), isEmpty);
    showRealmDialog<void>(
      context: tester.element(find.byKey(const ValueKey('below'))),
      builder: (_) => Center(child: _control('answer')),
    ).ignore();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('answer')), findsOneWidget);
    expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
  });
}
