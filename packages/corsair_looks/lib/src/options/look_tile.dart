import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// A small picture to choose, with its name below it.
class const LookTile({
  /// Its key and its identifier.
  required final String id,
  required final String text,

  /// How large the picture is.
  required final Size size,

  /// `null` if it is no choice, but does something.
  required final bool? isChosen,
  required final VoidCallback? onPressed,
  required final Widget child,

  /// What it is for a screen reader, if [text] alone does not say it.
  final String? label,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isChosen = this.isChosen ?? false;
    final corners = BorderRadius.circular(8);
    // The name belongs to the control.
    return MergeSemantics(
      child: Semantics(
        identifier: id,
        label: label ?? text,
        child: RealmPressable(
          key: ValueKey(id),
          onPressed: onPressed,
          selected: this.isChosen,
          corners: corners,
          child: ExcludeSemantics(
            child: SizedBox(
              width: math.max(size.width, 72),
              child: Column(
                spacing: 4,
                children: [
                  Container(
                    width: size.width,
                    height: size.height,
                    clipBehavior: .antiAlias,
                    decoration: BoxDecoration(borderRadius: corners),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: corners,
                      border: Border.all(
                        color: isChosen ? colors.brand : colors.lineStrong,
                        width: isChosen ? 3 : 1,
                      ),
                    ),
                    child: child,
                  ),
                  Text(
                    text,
                    textAlign: .center,
                    maxLines: 2,
                    overflow: .ellipsis,
                    style: context.texts.small.copyWith(
                      color: isChosen ? colors.brand : colors.ink,
                      fontWeight: isChosen ? .w700 : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
