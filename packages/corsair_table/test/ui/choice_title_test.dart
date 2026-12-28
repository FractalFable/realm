import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  setUpAll(loadRealmFonts);

  const inHand = TargetFilter(owner: .self, zone: .hand);
  const theirs = TargetFilter(owner: .opponent, zone: .character);
  const discard = DrawThenTrashEffect(drawCount: 2, trashCount: 2);

  for (final (size, brightness) in const [
    (Size(360, 640), Brightness.light),
    (Size(390, 844), Brightness.dark),
    (Size(844, 390), Brightness.light),
    (Size(1920, 1080), Brightness.dark),
  ]) {
    testWidgets('all of what happens to the cards can be read at $size', (
      tester,
    ) async {
      final catalog = buildStarterCatalog();
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'title');
      final created = GameEngine(catalog)
          .createMatch(
            matchId: 'title',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.blue),
            seed: 5,
          )
          .valueOrNull!;
      final start = created.withBoard(
        .p1,
        created.p1.copyWith(hand: created.p1.deck.take(5).toList()),
      );
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      );

      for (final (effect, least, most, text)
          in const <(EffectStep, int, int, String)>[
            (discard, 2, 2, 'Choose 2 cards to trash'),
            (
              MoveCardsEffect(target: inHand, to: .deckTop),
              0,
              2,
              'Choose up to 2 cards to put on top of the deck',
            ),
            (
              MoveCardsEffect(
                target: TargetFilter(
                  owner: .self,
                  zone: .hand,
                  maxTotalCost: 4,
                ),
                to: .deckBottom,
              ),
              0,
              2,
              'Choose up to 2 cards to put under the deck',
            ),
            (
              WithTargetEffect(
                target: theirs,
                effects: [
                  ModifyPowerEffect(
                    delta: -10000,
                    duration: .thisTurn,
                    target: TargetFilter(
                      owner: .opponent,
                      zone: .character,
                      chosen: true,
                    ),
                  ),
                  GrantKeywordEffect(
                    target: TargetFilter(
                      owner: .opponent,
                      zone: .character,
                      chosen: true,
                    ),
                    keyword: .doubleAttack,
                    duration: .thisTurn,
                  ),
                ],
              ),
              0,
              1,
              'Choose a Character to get −10000 power and gain [Double Attack]',
            ),
          ]) {
        repo.emit(
          MatchSnapshotMessage(
            state: projectGameState(
              start.copyWith(
                pendingPrompt: SelectTargetsPrompt(
                  player: .p1,
                  sourceInstanceId: start.p1.leader.instanceId,
                  abilityId: 'a',
                  candidateInstanceIds: [
                    for (final card in start.p1.hand) card.instanceId,
                  ],
                  minTargets: least,
                  maxTargets: most,
                  pendingEffect: effect,
                ),
              ),
              .p1,
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(text), findsOneWidget);
        for (final edge in const [Alignment(0, -0.9), Alignment(0, 0.9)]) {
          expect(
            _key('prompt_step_title').hitTestable(at: edge),
            findsOneWidget,
            reason: text,
          );
        }
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: _key('prompt_step_title'),
            matching: find.byType(RichText),
          ),
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: text);
        // It is not made smaller to fit, either.
        expect(
          tester.getRect(_key('prompt_step_title')).height,
          moreOrLessEquals(paragraph.size.height),
          reason: text,
        );
        expect(find.text('0 / 2'), most > 1 ? findsOneWidget : findsNothing);
        expect(
          _key('confirm_targets').hitTestable(),
          most > 1 ? findsOneWidget : findsNothing,
        );
      }
    });
  }
}
