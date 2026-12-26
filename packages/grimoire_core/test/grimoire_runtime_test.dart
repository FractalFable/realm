import 'package:grimoire_core/grimoire_core.dart';
import 'package:test/test.dart';

void main() {
  final baseTime = DateTime.utc(2026, 11, 22, 10);

  NoteDocument makeNote({
    required String id,
    required String title,
    DateTime? updatedAt,
    List<NoteBlock> blocks = const [],
    Set<String> tags = const {},
    bool excludeFromCloudAi = false,
    int revision = 0,
  }) => NoteDocument(
    id: id,
    title: title,
    createdAt: baseTime,
    updatedAt: updatedAt ?? baseTime,
    blocks: blocks,
    tags: tags,
    excludeFromCloudAi: excludeFromCloudAi,
    revision: revision,
  );

  group('InMemoryVaultStore', () {
    test('rejects duplicate initial note IDs', () {
      final first = makeNote(id: 'dup', title: 'First');
      final second = makeNote(id: 'dup', title: 'Second');
      expect(
        () => InMemoryVaultStore(initialNotes: [first, second]),
        throwsArgumentError,
      );
    });

    test('lists deterministically and bumps revision on save', () async {
      var tick = 0;
      final store = InMemoryVaultStore(
        initialNotes: [
          makeNote(
            id: 'note-b',
            title: 'Note B',
            updatedAt: baseTime.add(const Duration(minutes: 1)),
          ),
          makeNote(
            id: 'note-a',
            title: 'Note A',
            updatedAt: baseTime.add(const Duration(minutes: 1)),
          ),
        ],
        now: () => baseTime.add(Duration(minutes: 10 + tick++)),
      );

      final initial = await store.listNotes();
      expect(initial.map((n) => n.id), ['note-a', 'note-b']);

      final saved = await store.saveNote(
        initial.last.copyWith(title: 'Note B Updated'),
        expectedRevision: 0,
      );
      expect(saved.revision, 1);
      expect(saved.title, 'Note B Updated');

      final afterSave = await store.listNotes();
      expect(afterSave.map((n) => n.id), ['note-b', 'note-a']);
      expect((await store.getNote('note-b'))?.revision, 1);
      expect(await store.deleteNote('note-a'), isTrue);
      expect(await store.deleteNote('note-a'), isFalse);
      expect(await store.getNote('note-a'), isNull);
    });

    test(
      'throws VaultRevisionConflictException on stale or missing revision',
      () async {
        final store = InMemoryVaultStore(
          initialNotes: [makeNote(id: 'n1', title: 'Initial', revision: 2)],
        );

        await expectLater(
          () => store.saveNote(
            makeNote(id: 'n1', title: 'Stale'),
            expectedRevision: 1,
          ),
          throwsA(
            isA<VaultRevisionConflictException>()
                .having((e) => e.noteId, 'noteId', 'n1')
                .having((e) => e.expectedRevision, 'expectedRevision', 1)
                .having((e) => e.actualRevision, 'actualRevision', 2),
          ),
        );

        await expectLater(
          () => store.saveNote(
            makeNote(id: 'missing', title: 'Missing'),
            expectedRevision: 0,
          ),
          throwsA(
            isA<VaultRevisionConflictException>()
                .having((e) => e.noteId, 'noteId', 'missing')
                .having((e) => e.actualRevision, 'actualRevision', -1),
          ),
        );
      },
    );
  });

  group('LocalNoteSearchIndex', () {
    const index = LocalNoteSearchIndex();

    final secretNote = makeNote(
      id: 'secret-vault',
      title: 'Private Recovery Keys',
      excludeFromCloudAi: true,
      tags: const {'e2ee', 'recovery'},
      blocks: [
        RichTextBlock(id: 'r1', text: 'Argon2id passphrase backup ritual.'),
        NoteLinkBlock(id: 'l1', targetNoteId: 'public-guide'),
      ],
    );
    final publicGuide = makeNote(
      id: 'public-guide',
      title: 'Workspace Guide',
      tags: const {'guide'},
      blocks: [
        RichTextBlock(id: 'r2', text: 'Use GraphRAG to traverse linked notes.'),
        NoteLinkBlock(id: 'l2', targetNoteId: 'linked-only'),
        NoteLinkBlock(id: 'l3', targetNoteId: 'secret-vault'),
      ],
    );
    final linkedOnly = makeNote(
      id: 'linked-only',
      title: 'Appendix',
      tags: const {'reference'},
      blocks: [
        RichTextBlock(id: 'r3', text: 'Supplementary reference material.'),
      ],
    );

    final notes = [secretNote, publicGuide, linkedOnly];

    test('scores direct matches and pulls GraphRAG neighbors', () {
      final hits = index.search(notes: notes, query: 'graphrag');
      expect(hits.map((h) => h.note.id), [
        'public-guide',
        'linked-only',
        'secret-vault',
      ]);
      expect(hits.first.matchedTerms, {'graphrag'});
      expect(hits.first.score, 4);
      expect(hits[1].score, 2);
      expect(hits[1].matchedTerms, isEmpty);
      expect(
        hits.first.graphNeighborIds,
        containsAll(['linked-only', 'secret-vault']),
      );
    });

    test(
      'optInByokCloud excludes excludeFromCloudAi notes and neighbor IDs',
      () {
        final hits = index.search(
          notes: notes,
          query: 'recovery',
          trustTier: AiTrustTier.optInByokCloud,
        );
        expect(hits, isEmpty);

        final guideHits = index.search(
          notes: notes,
          query: 'graphrag',
          trustTier: AiTrustTier.optInByokCloud,
        );
        expect(guideHits.map((h) => h.note.id), [
          'public-guide',
          'linked-only',
        ]);
        for (final hit in guideHits) {
          expect(hit.note.id, isNot('secret-vault'));
          expect(hit.graphNeighborIds, isNot(contains('secret-vault')));
        }
      },
    );

    test('filters by requiredTags and parses AiTrustTier names strictly', () {
      final hits = index.search(
        notes: notes,
        query: '',
        requiredTags: const {'guide'},
      );
      expect(hits.map((h) => h.note.id), ['public-guide']);
      expect(AiTrustTier.fromName('strictLocal'), AiTrustTier.strictLocal);
      expect(() => AiTrustTier.fromName('unknownTier'), throwsArgumentError);
    });
  });

  group('Searching as a person', () {
    const index = LocalNoteSearchIndex();

    NoteDocument text(String id, String title, String body) => makeNote(
      id: id,
      title: title,
      blocks: [RichTextBlock(id: 'b1', text: body)],
    );

    List<NoteSearchHit> find(List<NoteDocument> notes, String query) =>
        index.search(
          notes: notes,
          query: query,
          graphDepth: 0,
          requireAllTerms: true,
        );

    List<String> marked(NoteSearchHit hit) => [
      for (final (:start, :end) in hit.excerpt!.matches)
        hit.excerpt!.text.substring(start, end),
    ];

    test('finds words with accents, typed with or without them', () {
      final notes = [
        text('jam', 'Marmelada', 'Kuhaj ČEŠNJE in đumbir'),
        text('street', 'Naslov', 'Große Straße 5, Kraków, Łódź'),
        // The accent as a letter of its own, as some Macs write it.
        text('split', 'Meni', 'Crni c\u030Caj'),
      ];
      for (final (query, id, words) in [
        ('češnje', 'jam', ['ČEŠNJE']),
        ('cesnje', 'jam', ['ČEŠNJE']),
        ('Djumbir', null, <String>[]),
        ('dumbir', 'jam', ['đumbir']),
        ('strasse', 'street', ['Straße']),
        ('STRASS', 'street', ['Straß']),
        ('stras', 'street', ['Straß']),
        ('łódź', 'street', ['Łódź']),
        ('krakow', 'street', ['Kraków']),
        ('čaj', 'split', ['c\u030Caj']),
        ('caj', 'split', ['c\u030Caj']),
      ]) {
        final hits = find(notes, query);
        expect(hits.map((h) => h.note.id), [?id], reason: query);
        if (id != null) {
          expect(marked(hits.single), words, reason: query);
        }
      }
    });

    test('finds other scripts, symbols, and emoji', () {
      final notes = [
        text('ru', 'A', 'Привет, мой друг'),
        text('jp', 'B', '来週は東京へ行く'),
        text('el', 'C', 'Ο ΔΡΟΜΟΣ'),
        text('code', 'D', 'C++ and e-mail'),
        text('emoji', 'E', 'Buy 🍅 today'),
        text('tr', 'F', 'İzmir'),
      ];
      for (final (query, id) in [
        ('привет', 'ru'),
        ('МОИ', 'ru'),
        ('東京', 'jp'),
        ('δρόμος', 'el'),
        ('c++', 'code'),
        ('E-Mail', 'code'),
        ('🍅', 'emoji'),
        ('izmir', 'tr'),
      ]) {
        final hits = find(notes, query);
        expect(hits.map((h) => h.note.id), [id], reason: query);
        expect(marked(hits.single), hasLength(1), reason: query);
      }
    });

    test('needs every word, anywhere in the note', () {
      final notes = [
        text('both', 'Garden', 'Buy soil\nand gloves'),
        text('one', 'Kitchen', 'Buy gloves'),
      ];
      expect(find(notes, ' gloves  garden ').map((h) => h.note.id), ['both']);
      expect(find(notes, 'gloves').map((h) => h.note.id).toSet(), {
        'both',
        'one',
      });
      expect(find(notes, 'gloves zebra'), isEmpty);
      expect(find(notes, '   '), hasLength(2));
    });

    test('leaves out linked notes and ids that nobody sees', () {
      final notes = [
        makeNote(
          id: 'first',
          title: 'First',
          blocks: [
            RichTextBlock(id: 'b1', text: 'tomatoes'),
            NoteLinkBlock(id: 'b2', targetNoteId: 'a1b2c3'),
            A2uiBlock(id: 'b3', surfaceId: 'surface-9'),
          ],
        ),
        text('a1b2c3', 'Second', 'cucumbers'),
      ];
      expect(find(notes, 'tomatoes').map((h) => h.note.id), ['first']);
      expect(find(notes, 'a1b2'), isEmpty);
      expect(find(notes, 'surface'), isEmpty);
    });

    test('finds tags with and without #, and shows them', () {
      final notes = [
        makeNote(id: 'n', title: 'Trip', tags: const {'travel', 'Kranj'}),
      ];
      for (final query in ['kranj', '#kranj']) {
        final hit = find(notes, query).single;
        expect(hit.excerpt!.text, '#travel #Kranj');
      }
    });

    test('shows the place that matched, and nothing if only the title did', () {
      final long = '${'far away ' * 40}the hidden treasure${' and on' * 60}';
      final hit = find([
        text('n', 'Map', 'First line\n$long'),
      ], 'treasure hidden').single;
      expect(hit.excerpt!.text, startsWith('…'));
      expect(hit.excerpt!.text, endsWith('…'));
      expect(hit.excerpt!.text.length, lessThan(210));
      expect(marked(hit), ['hidden', 'treasure']);
      expect(hit.excerpt!.matches.first.start, lessThan(30));

      // The line with more of the words wins.
      final better = find([
        text('n', 'Map', 'red\nblue and red'),
      ], 'red blue').single;
      expect(better.excerpt!.text, 'blue and red');

      expect(find([text('n', 'Map', 'x')], 'map').single.excerpt, isNull);
      expect(find([text('n', 'Map', 'x')], '').single.excerpt, isNull);
    });

    test('never cuts an emoji in half', () {
      for (var i = 0; i < 4; i++) {
        final line = '${'a' * i}${'🍅' * 40}key${'🍅' * 150}';
        final hit = find([text('n', 'T', line)], 'key').single;
        expect(
          hit.excerpt!.text.runes.any((r) => r >= 0xD800 && r < 0xE000),
          isFalse,
        );
        expect(marked(hit), ['key']);
      }
    });

    test('marks words that touch or overlap as one', () {
      expect(findSearchTerms('abcabd', {'ab', 'bc'}), [(start: 0, end: 5)]);
    });
  });

  group('SandboxedScriptRuntime', () {
    const runtime = SandboxedScriptRuntime(a2uiCatalogId: 'test_catalog');

    final overview = makeNote(
      id: 'overview',
      title: 'Overview',
      blocks: [
        RichTextBlock(
          id: 'c1',
          text: 'Verify AEAD',
          style: RichTextStyle.checklist,
          checked: true,
        ),
        RichTextBlock(
          id: 'c2',
          text: 'Ship web build',
          style: RichTextStyle.checklist,
          checked: false,
        ),
        NoteLinkBlock(id: 'l1', targetNoteId: 'child'),
      ],
    );
    final child = makeNote(
      id: 'child',
      title: 'Child Note',
      blocks: [NoteLinkBlock(id: 'l2', targetNoteId: 'overview')],
    );

    test(
      'denies execution when block or user lacks required permissions',
      () async {
        final block = ScriptBlock(
          id: 'sc1',
          source: 'return { linkedCount: 1 };',
          grantedPermissions: const {ScriptPermission.readCurrentNote},
        );

        final missingGrant = await runtime.execute(
          block,
          ScriptExecutionContext(
            currentNote: overview,
            allNotes: [overview, child],
            approvedPermissions: const {
              ScriptPermission.readCurrentNote,
              ScriptPermission.emitA2ui,
            },
          ),
        );
        expect(
          missingGrant,
          isA<ScriptErrorResult>().having(
            (r) => r.missingPermissions,
            'missingPermissions',
            {ScriptPermission.emitA2ui},
          ),
        );

        final grantedBlock = ScriptBlock(
          id: 'sc2',
          source: 'return { linkedCount: 1 };',
          grantedPermissions: const {
            ScriptPermission.readCurrentNote,
            ScriptPermission.emitA2ui,
          },
        );
        final missingApproval = await runtime.execute(
          grantedBlock,
          ScriptExecutionContext(
            currentNote: overview,
            allNotes: [overview, child],
            approvedPermissions: const {ScriptPermission.readCurrentNote},
          ),
        );
        expect(
          missingApproval,
          isA<ScriptErrorResult>().having(
            (r) => r.missingPermissions,
            'missingPermissions',
            {ScriptPermission.emitA2ui},
          ),
        );
      },
    );

    test('blocks network access in offline sandbox', () async {
      final netBlock = ScriptBlock(
        id: 'sc-net',
        source: 'return fetch("example");',
        grantedPermissions: const {
          ScriptPermission.readCurrentNote,
          ScriptPermission.network,
        },
      );

      final result = await runtime.execute(
        netBlock,
        ScriptExecutionContext(
          currentNote: overview,
          allNotes: [overview, child],
          approvedPermissions: const {
            ScriptPermission.readCurrentNote,
            ScriptPermission.network,
          },
        ),
      );
      expect(
        result,
        isA<ScriptErrorResult>().having(
          (r) => r.message,
          'message',
          contains('Network access is blocked'),
        ),
      );
    });

    test(
      'returns ScriptValueResult and ScriptA2uiResult with live metrics',
      () async {
        final valueBlock = ScriptBlock(
          id: 'sc-val',
          source: 'return queryNotes().length;',
          grantedPermissions: const {
            ScriptPermission.readCurrentNote,
            ScriptPermission.queryNotes,
          },
        );

        final valueResult = await runtime.execute(
          valueBlock,
          ScriptExecutionContext(
            currentNote: overview,
            allNotes: [overview, child],
            approvedPermissions: const {
              ScriptPermission.readCurrentNote,
              ScriptPermission.queryNotes,
            },
          ),
        );
        expect(
          valueResult,
          isA<ScriptValueResult>()
              .having((r) => r.data['blockCount'], 'blockCount', 3)
              .having((r) => r.data['checklistDone'], 'checklistDone', 1)
              .having((r) => r.data['checklistTotal'], 'checklistTotal', 2)
              .having((r) => r.data['outgoingLinks'], 'outgoingLinks', 1)
              .having((r) => r.data['backlinks'], 'backlinks', 1)
              .having((r) => r.data['totalNotes'], 'totalNotes', 2),
        );

        final a2uiBlock = ScriptBlock(
          id: 'sc-ui',
          source: 'return { linkedCount: 1 };',
          grantedPermissions: const {
            ScriptPermission.readCurrentNote,
            ScriptPermission.emitA2ui,
          },
        );

        final a2uiResult = await runtime.execute(
          a2uiBlock,
          ScriptExecutionContext(
            currentNote: overview,
            allNotes: [overview, child],
            approvedPermissions: const {
              ScriptPermission.readCurrentNote,
              ScriptPermission.emitA2ui,
            },
          ),
        );
        expect(
          a2uiResult,
          isA<ScriptA2uiResult>()
              .having((r) => r.surfaceId, 'surfaceId', 'script_sc-ui')
              .having(
                (r) => r.messages.first['createSurface'],
                'createSurface',
                isA<Map<String, Object?>>(),
              ),
        );
      },
    );
  });
}
