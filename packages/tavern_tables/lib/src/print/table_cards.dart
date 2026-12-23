import 'dart:convert';

import 'package:qr/qr.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// A page with one card to cut out for each of [tables], with the QR code of
/// [link] on it. Each card is in English and Slovenian, for all guests.
String tableCardsPage(
  List<TableDto> tables, {
  required String venueName,
  required Uri Function(TableDto table) link,
}) {
  final cards = [
    for (final table in tables)
      '''
<section>
<p>${_escape(venueName)}</p>
<h1>${_escape(table.name)}</h1>
<p>${_escape(table.zone ?? '')}</p>
${_qrSvg('${link(table)}')}
<p>Scan for the menu<br><span lang="sl">Skenirajte za meni</span></p>
</section>''',
  ];
  return '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width">
<title>${_escape(venueName)}</title>
<style>$_style</style>
</head>
<body>
${cards.join('\n')}
</body>
</html>''';
}

// Black on white whatever the theme is, because it goes on paper.
const _style = '''

@page { margin: 10mm; }
body { margin: 0; color: #000; background: #fff; font-family: sans-serif; text-align: center; }
section { display: inline-block; vertical-align: top; box-sizing: border-box; width: 88mm; padding: 6mm; border: 1px dashed #999; break-inside: avoid; }
p { margin: 0; min-height: 1.2em; overflow-wrap: anywhere; }
h1 { margin: 2mm 0; font-size: 28pt; overflow-wrap: anywhere; }
svg { display: block; width: 60mm; height: 60mm; margin: 0 auto; }
''';

String _escape(String text) => const HtmlEscape().convert(text);

/// With the empty border of four modules that scanners need.
String _qrSvg(String text) {
  final image = QrImage(.new(payload: .fromString(text)));
  final side = image.moduleCount + 8;
  final dark = StringBuffer();
  for (var row = 0; row < image.moduleCount; row++) {
    for (var column = 0; column < image.moduleCount; column++) {
      if (image.isDark(row, column)) {
        dark.write('M${column + 4} ${row + 4}h1v1h-1z');
      }
    }
  }
  return '<svg viewBox="0 0 $side $side" shape-rendering="crispEdges"> '
      '<path d="$dark"/></svg>';
}
