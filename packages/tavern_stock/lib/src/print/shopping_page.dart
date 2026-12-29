import 'dart:convert';

import '../shopping_list.dart';
import '../ui/stock_strings.dart';

/// A page to print or save as PDF, with what to get from one supplier.
String shoppingPage(
  ShoppingList list, {
  required String venueName,
  required DateTime day,
  required StockStrings strings,
}) {
  final supplier = list.supplier ?? strings.noSupplier;
  final title = '${strings.shoppingList}: $supplier';
  return '''
<!DOCTYPE html>
<html lang="${strings.name}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width">
<title>${_escape('$venueName – $title')}</title>
<style>$_style</style>
</head>
<body>
<p>${_escape(venueName)}, ${_escape(strings.date(day))}</p>
<h1>${_escape(title)}</h1>
<table>
<thead><tr><th scope="col">${_escape(strings.amount)}</th><th scope="col">${_escape(strings.product)}</th><th scope="col">${_escape(strings.left)}</th></tr></thead>
<tbody>
${[for (final item in list.items) '<tr><td>${item.missing ?? '<span class="blank"></span>'}</td><td>${_escape(strings.nameWithSize(item))}</td><td>${item.level.inStock}</td></tr>'].join('\n')}
</tbody>
</table>
</body>
</html>''';
}

// Black on white whatever the theme is, because it goes on paper.
const _style = '''

@page { margin: 18mm; }
body { max-width: 170mm; margin: 0 auto; color: #000; background: #fff; font: 12pt sans-serif; overflow-wrap: anywhere; }
h1 { margin: 1mm 0 8mm; font-size: 20pt; }
p { margin: 0; }
table { width: 100%; border-collapse: collapse; }
tr { break-inside: avoid; }
th, td { padding: 2.5mm 0; border-bottom: 1px solid #bbb; font-weight: normal; text-align: left; font-variant-numeric: tabular-nums; }
th { font-size: 10pt; }
th:first-child, td:first-child { width: 24mm; }
td:first-child { font-weight: bold; }
th:last-child, td:last-child { width: 20mm; text-align: right; }
.blank { display: inline-block; width: 14mm; height: 1em; border-bottom: 1px solid #000; }
''';

String _escape(String text) => const HtmlEscape().convert(text);
