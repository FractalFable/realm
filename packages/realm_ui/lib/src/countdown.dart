import 'package:flutter/widget_previews.dart';
import 'package:material_ui/material_ui.dart';

/// Builds something again and again while time runs out.
///
/// It starts over when [left] changes. Give it another key when something new
/// starts that can have as much time.
class Countdown extends StatefulWidget {
  /// Creates a countdown from [left], which starts at once.
  const Countdown({required this.left, required this.builder, super.key});

  /// How much time there is.
  final Duration left;

  /// Draws what is left now, down to zero.
  final Widget Function(BuildContext context, Duration left) builder;

  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: widget.left,
    // It tells the time, so it does not run faster for people who want less
    // motion.
    animationBehavior: .preserve,
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void didUpdateWidget(Countdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.left != oldWidget.left) {
      _controller
        ..duration = widget.left
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) =>
        widget.builder(context, widget.left * (1 - _controller.value)),
  );
}

/// Shows a [Countdown] of half a minute.
@Preview(name: 'Countdown', size: Size(240, 80))
Widget previewCountdown() => Countdown(
  left: const Duration(seconds: 30),
  builder: (_, left) =>
      Text('${left.inSeconds}', textDirection: TextDirection.ltr),
);
