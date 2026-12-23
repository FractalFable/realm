import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import 'staff_strings.dart';

/// Shows an invite link, as a QR code and to copy.
///
/// It only closes with its button, because the link cannot be shown again.
class InviteDialog extends StatefulWidget {
  /// Creates a dialog for the person called [name].
  const InviteDialog({required this.name, required this.link, super.key});

  /// Who the link is for.
  final String name;

  /// The whole link, with its secret.
  final Uri link;

  /// Opens the dialog above [context].
  static Future<void> show(
    BuildContext context, {
    required String name,
    required Uri link,
  }) => showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => InviteDialog(name: name, link: link),
  );

  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  bool _isCopied = false;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(.new(text: '${widget.link}'));
    } on PlatformException {
      return; // The browser said no. The link can still be selected.
    }
    if (mounted) {
      setState(() => _isCopied = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = StaffStrings.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const ValueKey('tavern_staff_admin_invite_dialog'),
        scrollable: true,
        title: Text('${strings.inviteTitle}: ${widget.name}'),
        content: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.inviteText),
            Semantics(
              label: strings.qrCode,
              image: true,
              child: CustomPaint(
                key: const ValueKey('tavern_staff_admin_qr_code'),
                size: const .square(220),
                painter: _QrPainter('${widget.link}'),
              ),
            ),
            SelectableText('${widget.link}'),
            if (_isCopied)
              Semantics(liveRegion: true, child: Text(strings.copied)),
          ],
        ),
        actions: [
          Semantics(
            identifier: 'tavern_staff_admin_copy_button',
            child: TextButton.icon(
              key: const ValueKey('tavern_staff_admin_copy_button'),
              icon: const Icon(Icons.copy),
              label: Text(strings.copy),
              onPressed: _copy,
            ),
          ),
          Semantics(
            identifier: 'tavern_staff_admin_invite_done_button',
            child: FilledButton(
              key: const ValueKey('tavern_staff_admin_invite_done_button'),
              onPressed: () => Navigator.pop(context),
              child: Text(strings.done),
            ),
          ),
        ],
      ),
    );
  }
}

/// Always dark on white, with the empty border that scanners need.
class _QrPainter(final String _text) extends CustomPainter {
  late final QrImage _image = .new(.new(payload: .fromString(_text)));

  @override
  void paint(Canvas canvas, Size size) {
    const border = 4;
    final side = size.width / (_image.moduleCount + 2 * border);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final dark = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var row = 0; row < _image.moduleCount; row++) {
      for (var column = 0; column < _image.moduleCount; column++) {
        if (_image.isDark(row, column)) {
          final corner = Offset(
            (column + border) * side,
            (row + border) * side,
          );
          canvas.drawRect(corner & .square(side), dark);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old._text != _text;
}
