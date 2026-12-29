import 'package:flutter/widgets.dart';

import '../theme/realm_theme.dart';

/// The frame of everything that people fill in: a leaf with the name of the
/// field in it, and what helps or is wrong below.
class FieldFrame extends StatelessWidget {
  /// Creates a frame around [child].
  const FieldFrame({
    required this.child,
    super.key,
    this.label,
    this.helper,
    this.error,
    this.prefix,
    this.suffix,
    this.isFocused = false,
    this.isEnabled = true,
    this.wrapBox,
  });

  /// What to fill in.
  final String? label;

  /// Says more about it, below the frame.
  final String? helper;

  /// What is wrong. It takes the place of [helper].
  final String? error;

  /// In front of [child].
  final Widget? prefix;

  /// Behind [child].
  final Widget? suffix;

  /// Whether people fill this in now.
  final bool isFocused;

  /// Whether people can fill this in.
  final bool isEnabled;

  /// Goes around the box, but not around what is below it.
  final Widget Function(Widget box)? wrapBox;

  /// The control.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final RealmStyle(:colors, :texts, :isInk) = style;
    final (line, width) = switch (error) {
      _ when !isEnabled => (colors.line, 1.0),
      null when isFocused => (colors.brand, 2.0),
      null => (colors.lineStrong, 1.0),
      _ => (colors.danger, isFocused ? 2.0 : 1.0),
    };
    final nameColor = switch (error) {
      _ when !isEnabled => colors.inkSoft,
      null when isFocused => colors.brand,
      null => colors.inkSoft,
      _ => colors.danger,
    };
    final box = Container(
      constraints: const BoxConstraints(minHeight: 56),
      // The text stays where it is when the line gets thicker. Only the line of
      // a leaf takes room, because that of ink lies below the plate.
      padding: isInk
          ? const .symmetric(horizontal: 17, vertical: 7)
          : .symmetric(horizontal: 17 - width, vertical: 7 - width),
      alignment: AlignmentDirectional.centerStart,
      decoration: style.plate(
        .control,
        color: isEnabled ? colors.surface : colors.ground,
        line: isInk ? null : line,
        width: width,
        under: line,
        reach: width * 1.5,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: colors.inkSoft, size: 22),
        child: Row(
          spacing: 10,
          children: [
            ?prefix,
            Expanded(
              child: Column(
                crossAxisAlignment: .stretch,
                mainAxisSize: .min,
                children: [
                  if (label case final label?)
                    // The control says it itself.
                    ExcludeSemantics(
                      child: Text(
                        label,
                        style: texts.tiny.copyWith(color: nameColor),
                      ),
                    ),
                  child,
                ],
              ),
            ),
            if (suffix case final suffix?)
              DefaultTextStyle(
                style: texts.body.copyWith(color: colors.inkSoft),
                child: suffix,
              ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: .stretch,
      mainAxisSize: .min,
      spacing: 4,
      children: [
        wrapBox?.call(box) ?? box,
        if (error ?? helper case final text?)
          Padding(
            padding: const .symmetric(horizontal: 16),
            child: Semantics(
              container: true,
              liveRegion: error != null,
              child: Text(
                text,
                style: texts.small.copyWith(
                  color: error == null ? null : colors.danger,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
