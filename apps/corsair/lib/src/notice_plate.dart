import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// A line over the page that tells the player [text], which a screen reader
/// says at once, with [actions] beside or below it.
class const NoticePlate({
  required final String text,
  required final List<Widget> actions,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :plate) = RealmStyle.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: plate(.card, color: colors.brandSoft, line: colors.brand),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              alignment: .spaceBetween,
              crossAxisAlignment: .center,
              spacing: 16,
              runSpacing: 12,
              children: [
                Text(
                  text,
                  style: texts.name.copyWith(color: colors.onBrandSoft),
                ),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
