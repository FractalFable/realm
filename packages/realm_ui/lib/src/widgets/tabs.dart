import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../theme/realm_theme.dart';
import 'pressable.dart';

/// One page of [RealmTabs].
@immutable
class RealmTab {
  /// Creates a page.
  const RealmTab({
    required this.label,
    required this.child,
    this.key,
    this.identifier,
  });

  /// The name of the page.
  final String label;

  /// The page.
  final Widget child;

  /// The key of the control that opens the page.
  final Key? key;

  /// How tests in a browser find that control.
  final String? identifier;
}

/// A few pages in one place, of which one is open. It fills the room it gets.
///
/// A page is built when people first open it, and keeps what is in it when they
/// go to another one.
class RealmTabs extends StatefulWidget {
  /// Creates the pages, with the first one open.
  const RealmTabs({required this.tabs, super.key});

  /// The pages. Their number stays the same.
  final List<RealmTab> tabs;

  @override
  State<RealmTabs> createState() => _RealmTabsState();
}

class _RealmTabsState extends State<RealmTabs> {
  final _seen = {0};
  int _open = 0;

  void _show(int index) => setState(() {
    _open = index;
    _seen.add(index);
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.colors.line)),
        ),
        child: Semantics(
          role: SemanticsRole.tabBar,
          container: true,
          explicitChildNodes: true,
          child: Row(
            children: [
              for (final (index, tab) in widget.tabs.indexed)
                Expanded(child: _button(context, index, tab)),
            ],
          ),
        ),
      ),
      Expanded(
        child: Stack(
          fit: .expand,
          children: [
            for (final (index, tab) in widget.tabs.indexed)
              if (_seen.contains(index))
                Offstage(
                  key: ValueKey(index),
                  offstage: index != _open,
                  child: TickerMode(
                    enabled: index == _open,
                    child: ExcludeFocus(
                      excluding: index != _open,
                      child: tab.child,
                    ),
                  ),
                ),
          ],
        ),
      ),
    ],
  );

  Widget _button(BuildContext context, int index, RealmTab tab) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final isOpen = index == _open;
    return MergeSemantics(
      child: Semantics(
        role: SemanticsRole.tab,
        identifier: tab.identifier,
        child: RealmPressable(
          key: tab.key,
          isButton: false,
          selected: isOpen,
          onPressed: () => _show(index),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: .center,
            padding: const .symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: colors.brand.withValues(alpha: isOpen ? 1 : 0),
                  width: 3,
                ),
              ),
            ),
            child: Text(
              tab.label,
              textAlign: .center,
              style: texts.label.copyWith(
                color: isOpen ? colors.brand : colors.inkSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
