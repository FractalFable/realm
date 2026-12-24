import 'dart:convert';

import 'package:tavern_protocol/tavern_protocol.dart';

import '../ui/cash_strings.dart';

/// A page to print or save as PDF, with everything that [report] says.
String cashReportPage(
  CashReportDto report, {
  required String venueName,
  required CashStrings strings,
}) {
  final CashReportDto(:takings, :note) = report;
  final title = strings.report(report.id);
  String row(String label, String value, {bool isStrong = false}) =>
      '<tr${isStrong ? ' class="strong"' : ''}><th scope="row">'
      '${_escape(label)}</th><td>${_escape(value)}</td></tr>';
  String personRow(PersonTakingsDto person) {
    final name = _escape(person.displayName ?? strings.noName);
    final cash = _escape(strings.price(person.cash));
    final card = _escape(strings.price(person.card));
    final back = [
      for (final (label, money) in strings.givenBack(
        person.cashBack,
        person.cardBack,
      ))
        '''
<tr><th scope="row">$name: ${_escape(label)}</th><td colspan="2">${_escape(strings.price(money))}</td></tr>''',
    ].join();
    return '<tr><th scope="row">$name</th><td>$cash</td><td>$card</td></tr>'
        '$back';
  }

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
<p>${_escape(venueName)}</p>
<h1>${_escape(title)}</h1>
<table>
${row(strings.countedBy, report.displayName ?? strings.noName)}
${row(strings.countedAt, strings.time(report.createdAt))}
${row(strings.payments, '${takings.payments}')}
${row(strings.span, strings.spanOf(takings))}
</table>
<table>
${row(strings.openingFloat, strings.price(report.openingFloat))}
${row(strings.cash, strings.price(takings.cash))}
${row(strings.expected, strings.price(report.expected), isStrong: true)}
${row(strings.counted, strings.price(report.counted))}
${row(strings.difference, strings.differenceText(report.difference), isStrong: true)}
</table>
<table>
${row(strings.card, strings.price(takings.card))}
${strings.givenBack(takings.cashBack, takings.cardBack).map((e) => row(e.$1, strings.price(e.$2))).join('\n')}
</table>
${report.scope == .own ? '' : '''
<table>
<tr><th scope="col">${_escape(strings.person)}</th><td>${_escape(strings.cash)}</td><td>${_escape(strings.card)}</td></tr>
${takings.people.map(personRow).join('\n')}
</table>'''}
${note == null ? '' : '<p class="note">${_escape(note)}</p>'}
<p class="signature">${_escape(strings.signature)}</p>
</body>
</html>''';
}

// Black on white whatever the theme is, because it goes on paper.
const _style = '''

@page { margin: 18mm; }
body { max-width: 170mm; margin: 0 auto; color: #000; background: #fff; font: 11pt sans-serif; overflow-wrap: anywhere; }
h1 { margin: 1mm 0 8mm; font-size: 20pt; }
p { margin: 0; }
table { width: 100%; margin-bottom: 8mm; border-collapse: collapse; break-inside: avoid; }
th, td { padding: 2mm 0; border-bottom: 1px solid #bbb; font-weight: normal; }
th { text-align: left; }
td { padding-left: 6mm; text-align: right; font-variant-numeric: tabular-nums; }
.strong th, .strong td { font-weight: bold; }
.signature { width: 70mm; margin-top: 24mm; padding-top: 2mm; border-top: 1px solid #000; }
''';

String _escape(String text) => const HtmlEscape().convert(text);
