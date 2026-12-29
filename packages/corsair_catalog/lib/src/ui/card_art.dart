import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

import 'card_picture_headers.dart';
import 'own_card_pictures.dart';

/// The width of a card for each unit of its height.
const double cardAspectRatio = 480 / 670;

/// Only the artwork of [card]: the player's own picture, or else the one that
/// comes with the card.
///
/// Asks for a picture only where [CardCatalog.imageUriFor] allows one, and
/// shows [fallback] while it loads, when it fails, and when there is none. One
/// that fails is asked for again a few times.
class CorsairCardArt extends StatelessWidget {
  /// Creates the artwork of [card], as [catalog] knows it.
  const CorsairCardArt({
    required this.card,
    required this.catalog,
    required this.fallback,
    this.alignment = .topCenter,
    this.fit = .cover,
    this.loading,
    this.tint,
    super.key,
  });

  /// The card to show.
  final CardDefinition card;

  /// The catalog with the address of the pictures.
  final CardCatalog? catalog;

  /// Shown instead of a picture.
  final Widget fallback;

  /// Which part shows where the place is not as high as a card.
  final Alignment alignment;

  /// Whether a picture of another shape than its place is cut or gets a margin.
  final BoxFit fit;

  /// Shown while a picture loads, if that is not [fallback].
  final Widget? loading;

  /// Changes the color of a picture with [BlendMode.saturation], but not of the
  /// [fallback].
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final original = _original(context);
    final own = OwnCardPictures.maybeOf(context)?.pictureOf(card);
    if (own == null) return original;
    return Image(
      image: own,
      fit: fit,
      alignment: alignment,
      color: tint,
      colorBlendMode: tint == null ? null : .saturation,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => original,
      frameBuilder: (_, child, frame, isThere) =>
          isThere || frame != null ? child : loading ?? fallback,
    );
  }

  Widget _original(BuildContext context) {
    final uri = catalog?.imageUriFor(card);
    if (uri == null) return fallback;
    return _ServerPicture(
      picture: NetworkImage(
        uri.toString(),
        headers: CardPictureHeaders.of(context, uri),
      ),
      fallback: fallback,
      loading: loading,
      fit: fit,
      alignment: alignment,
      tint: tint,
    );
  }
}

/// A picture of the server. While the server starts again or the connection is
/// gone, no picture can be fetched, so this asks again a few times.
class const _ServerPicture({
  required final NetworkImage picture,
  required final Widget fallback,
  required final Widget? loading,
  required final BoxFit fit,
  required final Alignment alignment,
  required final Color? tint,
}) extends StatefulWidget {
  @override
  State<_ServerPicture> createState() => _ServerPictureState();
}

class _ServerPictureState extends State<_ServerPicture> {
  /// How long to wait before each new try. Together longer than a server takes
  /// to start again.
  static const _waits = [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  int _tries = 0;
  Timer? _next;

  @override
  void didUpdateWidget(_ServerPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.picture == oldWidget.picture) return;
    _next?.cancel();
    _next = null;
    _tries = 0;
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  void _onFailed(Object error) {
    if (!mounted || (_next?.isActive ?? false)) return;
    // The server has no such picture, and will not have it a moment later.
    if (error case NetworkImageLoadException(statusCode: 404 || 410)) return;
    // In a browser, Flutter keeps the failure and would never ask again, not
    // even for the same card in another place.
    PaintingBinding.instance.imageCache.evict(widget.picture);
    if (_tries == _waits.length) return;
    _next = Timer(_waits[_tries], () => setState(() => _tries++));
  }

  @override
  Widget build(BuildContext context) => Image(
    // Only a new widget asks again.
    key: ValueKey((widget.picture, _tries)),
    image: widget.picture,
    fit: widget.fit,
    alignment: widget.alignment,
    color: widget.tint,
    colorBlendMode: widget.tint == null ? null : .saturation,
    excludeFromSemantics: true,
    errorBuilder: (_, error, _) =>
        _Failed(onFailed: () => _onFailed(error), child: widget.fallback),
    loadingBuilder: (_, child, progress) => progress == null
        ? child
        : _tries > 0
        ? widget.fallback
        : widget.loading ?? widget.fallback,
  );
}

/// Shows [child] and says once that the picture failed.
class const _Failed({
  required final VoidCallback onFailed,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_Failed> createState() => _FailedState();
}

class _FailedState extends State<_Failed> {
  @override
  void initState() {
    super.initState();
    widget.onFailed();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
