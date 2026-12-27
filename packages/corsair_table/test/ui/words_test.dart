import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/ability_labels.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final words = buildDefaultCorsairCatalog(customPack: lanternPack()).words;

  test('keywords have the names of the game, or the built-in ones', () {
    expect(cardKeywordLabel(.rush, words), 'Swift');
    expect(cardKeywordLabel(.blocker, words), 'Blocker');
    expect(cardKeywordLabel(.rush, const GameWords()), 'Rush');
  });

  test('the badge of a trigger follows its name', () {
    expect(triggerBadgeLabel(const GameWords()), 'TRG');
    expect(triggerBadgeLabel(const GameWords(trigger: 'Spark')), 'SPA');
    expect(triggerBadgeLabel(const GameWords(trigger: 'Ha')), 'HA');
    expect(triggerBadgeLabel(const GameWords(trigger: 'Go🔥!')), 'GO🔥');
  });

  testWidgets('the copied log has the words of the game', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: RealmPage(
          child: ActionLogSheet(
            entries: const [
              GameLogEntry(
                sequence: 1,
                turnNumber: 1,
                actor: .p1,
                type: 'lifeAddedToHand',
                kind: 'life',
                message: 'Took one.',
              ),
            ],
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
            words: words,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_log_copy_button')));
    await tester.pump(const Duration(seconds: 3));
    expect(copied, contains(words.life));
    expect(copied, isNot(contains('Life')));
  });

  test('ability buttons use the words of the game', () {
    String label(AbilityCost cost) => activateMainLabel(
      CardAbility(
        id: 'a',
        trigger: .activateMain,
        costs: [cost],
        effects: const [],
      ),
      words: words,
      alreadyUsed: false,
    );
    expect(label(const RestEnergyCost(2)), 'Activate (Rest 2 Oil)');
    expect(label(const TakeLifeCost(1)), 'Activate (Take 1 Wick)');
    for (final (delta, text) in [(-5000, '-5000'), (1000, '+1000')]) {
      expect(
        label(
          CardsCost(
            kind: .modifyPower,
            target: const TargetFilter(owner: .self, zone: .leader),
            count: 1,
            delta: delta,
          ),
        ),
        'Activate ($text Power)',
      );
    }
    expect(label(const TrashFromHandCost(1)), 'Activate (1 Hand to Ashes)');
    expect(
      conditionLabel(const LifeAtMostCondition(2), words: words),
      'Wick <=2',
    );
  });
}
