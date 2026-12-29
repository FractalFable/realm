import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// The colors of what is announced over the table. They are the same in every
/// theme, because they are seen on top of pictures.
abstract final class BannerColors {
  /// Good news for the viewer: their turn, or that they have won.
  static const own = Color(0xFFFFD43B);

  /// All other news.
  static const other = Color(0xFFFFFFFF);

  /// The outline of the words.
  static const dark = Color(0xFF101010);

  /// What is behind the words: [dark], through which the cards can only just be
  /// seen, so that they do not compete with the words.
  static const sheet = Color(0xE6101010);
}

/// [text] in one line of large letters with a dark outline, which can be read on
/// every picture.
class const BannerLetters({
  required final String text,
  required final Color color,

  /// How large the letters are.
  required final double size,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const dark = BannerColors.dark;
    final style = context.texts.display.copyWith(fontSize: size);
    return Stack(
      children: [
        // The same words again, which nobody has to hear twice.
        ExcludeSemantics(
          child: Text(
            text,
            maxLines: 1,
            style: style.copyWith(
              foreground: Paint()
                ..color = dark
                ..style = .stroke
                ..strokeJoin = .round
                ..strokeWidth = size * 0.16,
              shadows: [
                Shadow(
                  color: dark.withValues(alpha: 0.6),
                  blurRadius: size * 0.2,
                  offset: Offset(0, size * 0.05),
                ),
              ],
            ),
          ),
        ),
        Text(text, maxLines: 1, style: style.copyWith(color: color)),
      ],
    );
  }
}

/// A line along a banner that fades out at both ends.
class const BannerEdge({
  required final Color color,
  required final double height,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0),
            color,
            color.withValues(alpha: 0),
          ],
        ),
      ),
    ),
  );
}
