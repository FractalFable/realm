import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/event_repository.dart';

/// What the venue has published, or `null` while that is unknown.
///
/// Says nothing about errors, because guests can do without events.
class EventsCubit extends Cubit<EventsDto?> {
  /// Creates a cubit that knows nothing yet; call [load].
  EventsCubit(this._repository) : super(null);

  final EventRepository _repository;

  /// Fetches the events. If that fails, the last answer stays.
  Future<void> load() async {
    if (await _repository.fetch() case Ok(:final value) when !isClosed) {
      emit(value);
    }
  }

  /// Where the photo with this [id] is.
  Uri photoUrl(String id, {bool isSmall = false}) =>
      _repository.photoUrl(id, isSmall: isSmall);
}
