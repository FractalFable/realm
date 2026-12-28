import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_notes/grimoire_notes.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

void main() {
  final time = DateTime.utc(2026, 12, 28);
  late InMemoryVaultStore store;
  late GrimoireWorkspaceCubit cubit;

  NoteDocument note(
    String id,
    String title, {
    Set<String> tags = const {},
    List<NoteBlock>? blocks,
  }) => NoteDocument(
    id: id,
    title: title,
    createdAt: time,
    updatedAt: time,
    tags: tags,
    blocks: blocks ?? [RichTextBlock(id: 'b1', text: 'Text of $title')],
  );

  GrimoireWorkspaceReady ready() => cubit.state as GrimoireWorkspaceReady;
  NoteDocument active() => ready().activeNote!;
  List<String> blockIds() => [for (final block in active().blocks) block.id];
  Set<String> found() => {for (final hit in ready().searchHits) hit.note.id};

  Widget app(int color, Brightness brightness) {
    final branding = AppBranding(
      name: 'Example Grimoire',
      primaryColorArgb: color,
    );
    return BlocProvider.value(
      value: cubit,
      child: RealmApp(
        title: 'Example Realm',
        branding: branding,
        brightness: brightness,
        home: GrimoireWorkspaceScreen(
          bootstrap: AppBootstrap(branding: branding),
        ),
      ),
    );
  }

  setUp(() async {
    store = InMemoryVaultStore(
      initialNotes: [
        note(
          'plan',
          'Garden plan',
          tags: {'Garden'},
          blocks: [
            RichTextBlock(id: 'a', text: 'First'),
            RichTextBlock(id: 'b', text: 'Second'),
            ScriptBlock(id: 'c', source: 'return 1;'),
          ],
        ),
        note('seeds', 'Seeds', tags: {'garden', 'shopping'}),
        note('trip', 'Trip'),
      ],
    );
    cubit = GrimoireWorkspaceCubit(
      vaultStore: store,
      scriptRuntime: const SandboxedScriptRuntime(a2uiCatalogId: 'none'),
      now: () => time,
    );
    addTearDown(cubit.close);
    await cubit.load(selectNoteId: 'plan');
  });

  group('links', () {
    test('a link is saved, and the other note knows of it', () async {
      cubit.addLink('plan', targetId: 'seeds');
      await cubit.flush();
      expect((await store.getNote('plan'))!.linkedNoteIds, {'seeds'});
      cubit.selectNote('seeds');
      expect(ready().activeBacklinks, {'plan'});
    });

    test('says so if the note or the target is gone', () async {
      cubit.addLink('plan', targetId: 'gone');
      expect(ready().statusMessage, contains('link was not added'));
      await cubit.moveToTrash('trip');
      cubit.addLink('plan', targetId: 'trip');
      expect(ready().statusMessage, contains('link was not added'));
      expect(ready().searchHits, hasLength(2));
      await cubit.restoreNote('trip');
      for (final change in <VoidCallback>[
        () => cubit.addLink('plan', targetId: 'trip'),
        () => cubit.addTags('plan', 'late'),
        () => cubit.removeTag('plan', 'garden'),
      ]) {
        cubit.selectNote('seeds');
        expect(ready().statusMessage, isNull);
        change();
        expect(ready().statusMessage, contains('another note opened'));
      }
      expect(ready().saving, NoteSaving.saved);
      expect(ready().notes.expand((note) => note.linkedNoteIds), isEmpty);
      expect(active().tags, {'garden', 'shopping'});
    });
  });

  test('blocks move one place, and stop at both ends', () async {
    cubit.moveBlock('c', isUp: true);
    expect(blockIds(), ['a', 'c', 'b']);
    cubit.moveBlock('a', isUp: false);
    expect(blockIds(), ['c', 'a', 'b']);
    await cubit.flush();
    cubit
      ..moveBlock('c', isUp: true)
      ..moveBlock('b', isUp: false)
      ..moveBlock('gone', isUp: false);
    expect(blockIds(), ['c', 'a', 'b']);
    expect(ready().saving, NoteSaving.saved);
    expect((await store.getNote('plan'))!.blocks.first.id, 'c');
  });

  group('tags', () {
    test('are read as people write them', () {
      expect(GrimoireWorkspaceCubit.parseTags(' #red,, new   ideas ,# '), [
        'red',
        'new ideas',
      ]);
    });

    test('keep one spelling, and are not there twice', () async {
      cubit.addTags('plan', '#GARDEN, Shopping, shopping, 2027');
      expect(active().tags, {'Garden', 'shopping', '2027'});
      expect(ready().allTags, ['2027', 'Garden', 'shopping']);
      cubit.removeTag('plan', 'shopping');
      await cubit.flush();
      expect((await store.getNote('plan'))!.tags, {'Garden', '2027'});
    });

    test('filter the list together with the search', () {
      cubit.filterByTag('garden');
      expect(found(), {'plan', 'seeds'});
      cubit.updateSearchQuery('second');
      expect(found(), {'plan'});
      cubit
        ..updateSearchQuery('')
        ..filterByTag('');
      expect(found(), hasLength(3));
    });

    test('a filter ends with its last note, or for a new note', () async {
      cubit
        ..selectNote('seeds')
        ..filterByTag('shopping')
        ..removeTag('seeds', 'shopping');
      await cubit.flush();
      expect(ready().tagFilter, isEmpty);
      expect(found(), hasLength(3));

      cubit.filterByTag('garden');
      await cubit.createNote(title: 'New');
      expect(found(), contains(active().id));
    });
  });

  testWidgets('a menu of a tag does not change the note that opens '
      'meanwhile', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(0xFF283593, .light));
    await tester.pumpAndSettle();
    cubit.addTags('plan', 'shopping');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('grimoire_tag_shopping')));
    await tester.pumpAndSettle();
    cubit.selectNote('seeds');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('grimoire_tag_remove')));
    await tester.pumpAndSettle();
    expect(active().tags, {'garden', 'shopping'});
    expect(find.textContaining('another note opened'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  for (final (name, size, scale, brightness, color) in const [
    ('a phone', Size(390, 844), 1.0, Brightness.light, 0xFF283593),
    ('a desktop', Size(1280, 800), 1.0, Brightness.dark, 0xFF2E7D32),
    ('a small phone', Size(320, 640), 1.0, Brightness.dark, 0xFF283593),
    ('large text', Size(844, 390), 2.0, Brightness.light, 0xFF2E7D32),
  ]) {
    testWidgets('links, tags and moves parts, on $name', (tester) async {
      final semantics = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(size);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(app(color, brightness));
      await tester.pumpAndSettle();
      Finder byKey(String key) => find.byKey(ValueKey(key));
      Future<void> tap(String key) async {
        await tester.ensureVisible(byKey(key));
        await tester.pumpAndSettle();
        await tester.tap(byKey(key));
        await tester.pumpAndSettle();
      }

      Future<void> check() async {
        for (final guideline in [
          textContrastGuideline,
          androidTapTargetGuideline,
          iOSTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(tester, meetsGuideline(guideline));
        }
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      }

      await tap('grimoire_note_plan');
      await tap('grimoire_add_link_block');
      await check();
      expect(byKey('grimoire_link_to_plan'), findsNothing);
      await tester.enterText(byKey('grimoire_link_search'), 'zebra');
      await tester.pumpAndSettle();
      expect(find.text('No notes match.'), findsOneWidget);
      await tester.enterText(byKey('grimoire_link_search'), 'seed');
      await tester.pumpAndSettle();
      expect(byKey('grimoire_link_to_trip'), findsNothing);
      await tap('grimoire_link_to_seeds');
      expect(blockIds(), ['a', 'b', 'c', 'link-4']);

      // What was allowed for a script stays when it moves.
      const permission = 'grimoire_script_perm_c_network';
      await tap(permission);
      await tap('grimoire_block_menu_link-4');
      expect(byKey('grimoire_block_down'), findsNothing);
      await tap('grimoire_block_up');
      expect(blockIds(), ['a', 'b', 'link-4', 'c']);
      expect(tester.widget<RealmChip>(byKey(permission)).selected, isTrue);
      await tap('grimoire_text_menu_a');
      expect(byKey('grimoire_block_up'), findsNothing);
      await check();
      await tap('grimoire_block_down');
      expect(blockIds(), ['b', 'a', 'link-4', 'c']);

      await tap('grimoire_add_tag');
      await check();
      expect(byKey('grimoire_tag_pick_Garden'), findsNothing);
      await tester.enterText(byKey('grimoire_tag_field'), '2027, sho');
      await tester.pumpAndSettle();
      await tap('grimoire_tag_pick_shopping');
      expect(active().tags, {'Garden', '2027', 'shopping'});
      await tap('grimoire_tag_2027');
      await tap('grimoire_tag_remove');
      expect(active().tags, {'Garden', 'shopping'});
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      // Not with a tag half behind the top bar.
      await tester.ensureVisible(byKey('grimoire_active_note_title').first);
      await tester.pumpAndSettle();
      await check();

      await tap('grimoire_tag_shopping');
      await tap('grimoire_tag_show');
      expect(find.text('2 notes found'), findsOneWidget);
      expect(byKey('grimoire_note_trip'), findsNothing);
      await check();
      await tap('grimoire_tag_filter');
      await tap('grimoire_tag_filter_all');
      expect(byKey('grimoire_note_trip'), findsOneWidget);

      // A link says when its note is in the trash, or gone.
      await cubit.moveToTrash('seeds');
      await tester.pumpAndSettle();
      await tap('grimoire_note_plan');
      expect(find.text('Seeds'), findsOneWidget);
      expect(find.text('In the trash'), findsOneWidget);
      if (size.width < 900) {
        await tap('grimoire_all_notes_button');
      }
      await cubit.deleteNote('seeds');
      await tester.pumpAndSettle();
      await tap('grimoire_note_plan');
      expect(find.text('Missing note'), findsOneWidget);
      await tap('grimoire_block_menu_link-4');
      await tap('grimoire_text_delete');
      expect(blockIds(), ['b', 'a', 'c']);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }
}
