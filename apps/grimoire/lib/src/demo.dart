import 'package:flutter/widgets.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_a2ui/realm_a2ui.dart';
import 'package:realm_ui/realm_ui.dart';

/// Says that the notes do not stay.
class DemoBanner extends StatelessWidget {
  /// Creates the warning.
  const DemoBanner({super.key});

  @override
  Widget build(BuildContext context) => const RealmCard(
    key: ValueKey('grimoire_demo_banner'),
    child: Padding(
      padding: EdgeInsets.all(12),
      child: Row(
        spacing: 12,
        children: [
          Icon(RealmIcons.info),
          Expanded(
            child: Text(
              'This is a demo. Your notes are gone when you close this page.',
            ),
          ),
        ],
      ),
    ),
  );
}

/// Example notes that live as long as the page.
LocalVaultStore createDemoStore() {
  final sampleTime = DateTime.utc(2026, 11, 22, 12);
  return InMemoryVaultStore(
    initialNotes: [
      NoteDocument(
        id: 'vault-overview',
        title: 'Vault Architecture',
        createdAt: sampleTime,
        updatedAt: sampleTime.add(const Duration(minutes: 2)),
        excludeFromCloudAi: true,
        tags: const {'e2ee', 'rag'},
        blocks: [
          RichTextBlock(
            id: 'b1',
            text: 'End-to-End Encrypted Knowledge Base',
            style: .heading2,
          ),
          RichTextBlock(
            id: 'b1-check',
            text: 'Verify client-side AEAD and GraphRAG indexing',
            style: .checklist,
            checked: false,
          ),
          NoteLinkBlock(
            id: 'b2',
            targetNoteId: 'script-playground',
            alias: 'Interactive Script Guide',
          ),
          WebEmbedBlock(
            id: 'b3',
            url: Uri(scheme: 'https', host: 'example.com', path: '/spec'),
            title: 'Reference Spec',
          ),
          ScriptBlock(
            id: 'b4',
            title: 'Summarize Linked Notes',
            source: 'return { linkedCount: 1 };',
            grantedPermissions: const {
              ScriptPermission.readCurrentNote,
              ScriptPermission.emitA2ui,
            },
          ),
          A2uiBlock(
            id: 'b5',
            surfaceId: 'main',
            prompt: 'Render knowledge overview',
            cachedSurfaceJson: {
              'version': '1.0',
              'createSurface': {
                'surfaceId': 'main',
                'catalogId': RealmA2uiHost.basicCatalogId,
                'components': const [
                  {'id': 'root', 'component': 'Card', 'child': 'summary'},
                  {
                    'id': 'summary',
                    'component': 'Text',
                    'text': 'Local RAG A2UI Surface Ready',
                  },
                ],
              },
            },
          ),
        ],
      ),
      NoteDocument(
        id: 'script-playground',
        title: 'Interactive Script Guide',
        createdAt: sampleTime,
        updatedAt: sampleTime.add(const Duration(minutes: 1)),
        tags: const {'scripts'},
        blocks: [
          RichTextBlock(
            id: 's1',
            text: 'Sandboxed JS runs locally with explicit capability grants.',
          ),
          NoteLinkBlock(
            id: 's2',
            targetNoteId: 'vault-overview',
            alias: 'Back to Vault Architecture',
          ),
        ],
      ),
    ],
  );
}
