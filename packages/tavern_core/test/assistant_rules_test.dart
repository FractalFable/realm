import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('takes a question that is neither blank nor too long', () {
    expect(normalizeAssistantQuestion('  What is sold out?\n'), isNotNull);
    expect(normalizeAssistantQuestion(' Hi '), 'Hi');
    expect(normalizeAssistantQuestion(' \n'), isNull);
    final longest = 'a' * maxAssistantQuestionLength;
    expect(normalizeAssistantQuestion(longest), longest);
    expect(normalizeAssistantQuestion('${longest}a'), isNull);
  });
}
