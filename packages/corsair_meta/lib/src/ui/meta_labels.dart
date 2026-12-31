import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// Like [percentText], or a dash if there is nothing to count yet.
String percentOrDash(double? share) => share == null ? '–' : percentText(share);

final _givenNames = RegExp(r'^\S*\.(?=\p{L}{3})', unicode: true);

/// The name of a Leader without its title or given names, for narrow places:
/// `Captain Vael, Crimson Vanguard` as `Captain Vael`, and `Ann.B.Example` as
/// `Example`.
String shortLeaderName(String name) {
  final short = name.split(',').first.trim().replaceFirst(_givenNames, '');
  return short.isEmpty ? name : short;
}

/// About how long something still takes, in words.
String timeLeftText(Duration? time) => switch (time) {
  null => 'Working out how long this takes',
  Duration(inSeconds: < 10) => 'A few seconds left',
  Duration(inSeconds: final seconds && < 90) =>
    'About ${(seconds / 10).ceil() * 10} seconds left',
  Duration(:final inSeconds) =>
    'About ${(inSeconds / 60).round()} minutes left',
};

/// Things side by side, in as many equal columns as fit, row by row.
class MetaGrid extends StatelessWidget {
  const MetaGrid({
    required this.minWidth,
    required this.children,
    super.key,
    this.gap = 16,
  });

  /// Least width of a column, with text of normal size.
  final double minWidth;

  /// Between two columns.
  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final least = MediaQuery.textScalerOf(context).scale(1) * minWidth;
      final columns = math.max(
        1,
        (constraints.maxWidth + gap) ~/ (least + gap),
      );
      // A little less, or rounding could push the last one to the next row.
      final width =
          (constraints.maxWidth - gap * (columns - 1)) / columns - 0.01;
      return Wrap(
        spacing: gap,
        runSpacing: 8,
        children: [
          for (final child in children)
            SizedBox(key: child.key, width: width, child: child),
        ],
      );
    },
  );
}
