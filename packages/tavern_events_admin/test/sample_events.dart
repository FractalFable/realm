import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_events_admin/tavern_events_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final offline = ApiError(code: .networkError, message: 'Offline.');
final forbidden = ApiError(code: .forbidden, message: 'No.');
final full = ApiError(code: .conflict, message: 'Full.');

const samplePhoto = PhotoDto(id: 'p1', width: 1600, height: 1200);

EventDto event(
  String id,
  Map<String, String> title, {
  Map<String, String>? description,
  DateTime? day,
  int startsAt = 20 * 60,
  int? endsAt,
  PhotoDto? photo,
  bool isPublished = true,
}) => EventDto(
  id: id,
  title: LocalizedText(title),
  description: description == null ? null : LocalizedText(description),
  time: EventTime(
    day: day ?? .utc(2026, 12, 31),
    startsAt: startsAt,
    endsAt: endsAt,
  ),
  photo: photo,
  isPublished: isPublished,
);

GalleryDto gallery(
  String id,
  String title, {
  List<PhotoDto> photos = const [],
  bool isPublished = true,
}) => GalleryDto(
  id: id,
  title: LocalizedText({'en': title}),
  photos: photos,
  isPublished: isPublished,
);

FakeEventAdminRepository sampleRepository() => FakeEventAdminRepository(
  events: [
    event('old', const {'en': 'Summer party'}, day: .utc(2026, 7, 4)),
    event(
      'quiz',
      const {'en': 'Pub quiz', 'sl': 'Kviz'},
      description: const {'en': 'Teams of up to five.'},
      endsAt: 23 * 60,
      photo: samplePhoto,
    ),
    event(
      'band',
      const {'en': 'Live music'},
      day: .utc(2027, 1, 9),
      isPublished: false,
    ),
  ],
  galleries: [
    gallery(
      'autumn',
      'Autumn fair',
      photos: const [
        PhotoDto(id: 'a1', width: 1600, height: 1200),
        PhotoDto(id: 'a2', width: 900, height: 1600),
      ],
    ),
    gallery('empty', 'New Year', isPublished: false),
  ],
);
