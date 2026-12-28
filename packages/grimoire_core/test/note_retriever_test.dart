import 'package:grimoire_core/grimoire_core.dart';
import 'package:test/test.dart';

NoteDocument _note(
  String title,
  List<String> texts, {
  bool isLocked = false,
  Set<String> tags = const {},
}) => NoteDocument(
  id: title,
  title: title,
  tags: tags,
  excludeFromCloudAi: isLocked,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  blocks: [
    for (final (index, text) in texts.indexed)
      RichTextBlock(id: 'b$index', text: text),
  ],
);

final _notes = [
  _note('Garden', [
    'The cherry tree was planted on 14 March, next to the shed.',
    'Water the tomatoes every second day.',
  ]),
  _note('Vrt', ['Češnje smo posadili ob lopi.']),
  _note('Garten', ['Der Kirschbaum steht am Zaun.']),
  _note('Car', ['The winter tyres are at the garage of Mr Hill.']),
  _note('Doctor', ['The allergy test was on 3 May.'], isLocked: true),
  _note('Router', ['WiFi: abc123']),
  _note('庭', ['桜の木は三月に植えた。']),
];

List<String> _find(
  String question, {
  List<NoteDocument>? notes,
  AiTrustTier tier = .strictLocal,
  int maxLength = 4000,
  List<String> moreWords = const [],
}) => [
  for (final extract in const NoteRetriever().find(
    notes: notes ?? _notes,
    question: question,
    trustTier: tier,
    maxLength: maxLength,
    moreWords: moreWords,
  ))
    extract.note.title,
];

void main() {
  test('finds what a question is about, also in another form', () {
    for (final (question, title) in [
      ('When did I plant the cherry trees?', 'Garden'),
      ('Kdaj sem posadil češnjo?', 'Vrt'),
      ('Wo steht der Baum?', 'Garten'),
      ('Where are my winter tires?', 'Car'),
      ('桜はいつ植えた？', '庭'),
      ('桜', '庭'),
      ('庭はどこ？', '庭'),
      ('WiFiのパスワードは？', 'Router'),
    ]) {
      expect(_find(question).first, title, reason: question);
    }
  });

  test('finds nothing where nothing fits', () {
    expect(_find('Passport number?'), isEmpty);
    expect(_find('?!'), isEmpty);
    expect(_find('cherry', notes: const []), isEmpty);
  });

  test('another number does not fit', () {
    final notes = [_note('Tax 2024', const []), _note('Tax 2025', const [])];
    expect(_find('2025', notes: notes), ['Tax 2025']);
  });

  test('a guessed word helps, but counts less', () {
    expect(_find('Kje je avto?'), isEmpty);
    expect(_find('Kje so gume?', moreWords: ['tyres, tires']), ['Car']);
    expect(_find('cherry', moreWords: ['tyres']).first, 'Garden');
  });

  test('a note that cloud AI may not read is not there', () {
    const question = 'When was the allergy test?';
    expect(_find(question).first, 'Doctor');
    expect(_find(question, tier: .optInByokCloud), isNot(contains('Doctor')));
  });

  test('finds a note by its title or a tag alone', () {
    final notes = [
      _note('Passport', const []),
      _note('Trip', ['See you there.'], tags: {'lisbon'}),
      _note('Other', ['Nothing here.']),
    ];
    expect(_find('passport', notes: notes), ['Passport']);
    expect(_find('Lisbon', notes: notes), ['Trip']);
  });

  test('takes only the parts that fit, and says where it cut', () {
    final filler = List.filled(12, 'Something about the weather today.');
    final note = _note('Diary', [
      ...filler,
      ...filler,
      'The key is under the blue flower pot.',
      ...filler,
      ...filler,
    ]);
    final extract = const NoteRetriever()
        .find(
          notes: [note],
          question: 'Where is the key?',
          trustTier: .strictLocal,
          maxLength: 700,
        )
        .single;
    expect(extract.text, contains('under the blue flower pot'));
    expect(extract.text, allOf(startsWith('…'), endsWith('…')));
    expect(extract.text.length, lessThanOrEqualTo(700));
  });

  test('never takes more than there is room for', () {
    final notes = [
      for (var i = 0; i < 30; i++)
        _note('Tree $i', ['tree ${'😀' * 700}', 'tree ' * 300]),
    ];
    for (final maxLength in [0, 500, 5000]) {
      final found = const NoteRetriever().find(
        notes: notes,
        question: 'tree',
        trustTier: .strictLocal,
        maxLength: maxLength,
      );
      final length = [for (final extract in found) extract.text.length]
          .fold(0, (a, b) => a + b);
      expect(length, lessThanOrEqualTo(maxLength));
      expect(found.isEmpty, maxLength == 0);
      for (final extract in found) {
        // Half of an emoji could not be sent.
        expect(String.fromCharCodes(extract.text.runes), extract.text);
        expect(
          extract.text.runes,
          isNot(contains(inInclusiveRange(0xD800, 0xDFFF))),
        );
      }
    }
  });

  test('uses the room to the last letter', () {
    final note = _note('Diary', [
      for (var i = 0; i < 9; i++) '${i.isOdd ? 'key' : 'day'} ${'x' * 590}',
    ]);
    for (var maxLength = 590; maxLength < 2500; maxLength++) {
      final found = const NoteRetriever().find(
        notes: [note],
        question: 'key',
        trustTier: .strictLocal,
        maxLength: maxLength,
      );
      expect(found.isEmpty, maxLength < 598);
      if (found.isNotEmpty) {
        expect(found.single.text.length, lessThanOrEqualTo(maxLength));
      }
    }
  });

  test('shows ticks, links, and pages', () {
    final note = NoteDocument(
      id: 'n',
      title: 'Party',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      blocks: [
        RichTextBlock(id: '1', text: 'Cake', style: .checklist, checked: true),
        RichTextBlock(id: '2', text: 'Candles', style: .checklist),
        NoteLinkBlock(id: '3', targetNoteId: 'x', alias: 'Guests'),
        WebEmbedBlock(
          id: '4',
          url: Uri.https('example.com', '/map'),
          title: 'Map',
        ),
      ],
    );
    expect(
      const NoteRetriever()
          .find(
            notes: [note],
            question: 'party',
            trustTier: .strictLocal,
            maxLength: 1000,
          )
          .single
          .text,
      '[x] Cake\n[ ] Candles\nGuests\nMap (https://example.com/map)',
    );
  });

  test('does not take forever with many notes', () {
    final notes = [
      for (var i = 0; i < 2000; i++)
        _note('Note $i', [
          for (var j = 0; j < 20; j++)
            'word${i * j} and word${i + j} are here with some more text',
        ]),
    ];
    expect(_find('Where is word1234 and text?', notes: notes), isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
