import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/auth_repository.dart';

/// Whether someone is signed in on this screen.
@immutable
sealed class SessionState {
  const SessionState();
}

/// The server has not said yet.
final class SessionLoading extends SessionState {
  /// Creates a loading state.
  const SessionLoading();
}

/// The server could not say.
final class SessionFailure extends SessionState {
  /// Creates a failure caused by [error].
  const SessionFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is SessionFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// Nobody is signed in.
final class SignedOut extends SessionState {
  /// Creates a signed-out state.
  const SignedOut({this.hasEnded = false});

  /// Whether a session ended that the person did not end here themselves.
  final bool hasEnded;

  @override
  bool operator ==(Object other) =>
      other is SignedOut && other.hasEnded == hasEnded;

  @override
  int get hashCode => hasEnded.hashCode;
}

/// Someone is signed in.
final class SignedIn extends SessionState {
  /// Creates a signed-in state for [session].
  const SignedIn(this.session, {this.name});

  /// Who it is, and what they may do.
  final SessionDto session;

  /// Their name, if it is known.
  final String? name;

  /// What to call them on the screen.
  String get label => name ?? session.email;

  @override
  bool operator ==(Object other) =>
      other is SignedIn && other.session == session && other.name == name;

  @override
  int get hashCode => Object.hash(session, name);
}

/// Knows who is signed in, and notices when nobody uses the app any more.
///
/// The server decides when a session ends. This only makes the screen follow:
/// it hides the last person's work after the same idle time, and tells the
/// server that they are still there while they read without loading anything.
class SessionCubit extends Cubit<SessionState> {
  /// Creates a cubit that knows nothing yet; call [load].
  SessionCubit(this._repository, {this._clock = DateTime.now})
    : super(const SessionLoading());

  final AuthRepository _repository;
  final DateTime Function() _clock;

  /// Goes up when the person changes, so that late answers can be dropped.
  int _turn = 0;
  Future<ApiResult<void>>? _signingOut;
  bool _hasProfile = false;
  Timer? _idleCheck;
  late DateTime _lastActivity;
  late DateTime _lastContact;

  /// Asks the server who is signed in.
  Future<void> load() async {
    final turn = ++_turn;
    emit(const SessionLoading());
    final result = await _repository.resume();
    if (_isStale(turn)) {
      return;
    }
    switch (result) {
      case Ok(value: final session?):
        await _show(session, turn);
      case Ok():
        emit(const SignedOut());
      case Err(:final error):
        emit(SessionFailure(error));
    }
  }

  /// Continues with the [session] that a form has just started or changed.
  Future<void> enter(SessionDto session) => _show(session, ++_turn);

  /// Asks the server again, without a loading screen. Call this when it has
  /// refused something that this session should allow.
  Future<void> refresh() async {
    // An answer from before the sign-out must not bring the person back.
    if (isClosed || _signingOut != null || state is! SignedIn) {
      return;
    }
    final turn = _turn;
    _lastContact = _clock();
    final result = await _repository.currentSession();
    final before = state;
    if (_isStale(turn) || before is! SignedIn) {
      return;
    }
    switch (result) {
      case Ok(:final value) when !_hasProfile:
        await _show(value, turn);
      case Ok(:final value) when value.accountId == before.session.accountId:
        emit(SignedIn(value, name: before.name));
      case Ok(:final value):
        await enter(value); // Someone else signed in, in another tab.
      case Err(:final error) when error.code == .unauthorized:
        _expire();
      case Err():
        break; // Offline for a moment. The next activity asks again.
    }
  }

  /// Fetches only the name again, after the person has changed it. What a
  /// [refresh] finds out meanwhile stays.
  Future<void> refreshName() async {
    final turn = _turn;
    final result = await _repository.myProfile();
    if (_isStale(turn)) {
      return;
    }
    if ((result, state)
        case (Ok(value: final profile), SignedIn(:final session))
        when profile.accountId == session.accountId) {
      _hasProfile = true;
      emit(SignedIn(session, name: profile.displayName));
    }
  }

  /// Ends the session on the server. The person stays signed in if that fails,
  /// because then the session is still there for whoever comes next.
  Future<ApiResult<void>> signOut() =>
      // Two taps get the same answer.
      _signingOut ??= _signOut().whenComplete(() => _signingOut = null);

  Future<ApiResult<void>> _signOut() async {
    _turn++;
    final result = await _repository.signOut();
    if (!isClosed && result.isOk) {
      _turn++; // A form may have been answered meanwhile.
      emit(const SignedOut());
    }
    return result;
  }

  void _expire() {
    _turn++;
    emit(const SignedOut(hasEnded: true));
  }

  /// Notes that someone is using the app.
  void recordActivity() {
    if (isClosed || state is! SignedIn) {
      return;
    }
    // A tablet that slept wakes up with a touch, before the timer runs.
    _checkIdle();
    if (state is! SignedIn) {
      return;
    }
    final now = _clock();
    _lastActivity = now;
    if (now.difference(_lastContact) >= const Duration(minutes: 1) ||
        now.isBefore(_lastContact)) {
      unawaited(refresh());
    }
  }

  void _checkIdle() {
    if (_clock().isBefore(_lastActivity)) {
      _lastActivity = _clock(); // Someone set the device's clock back.
    }
    if (state case SignedIn(:final session)
        when _clock().difference(_lastActivity).inMinutes >=
            session.idleMinutes) {
      _expire();
    }
  }

  Future<void> _show(SessionDto session, int turn) async {
    final profile = await _repository.myProfile();
    if (_isStale(turn)) {
      return;
    }
    if (profile case Err(:final error) when error.code == .unauthorized) {
      // It ended just now, or the browser refused the cookie.
      emit(const SignedOut(hasEnded: true));
      return;
    }
    _hasProfile = profile.isOk;
    _lastContact = _clock();
    final before = state;
    if (before is! SignedIn || before.session.accountId != session.accountId) {
      _lastActivity = _lastContact;
    }
    // Without the name, the email still tells who it is.
    emit(SignedIn(session, name: profile.valueOrNull?.displayName));
  }

  bool _isStale(int turn) => isClosed || turn != _turn;

  @override
  void onChange(Change<SessionState> change) {
    super.onChange(change);
    if (change.nextState is SignedIn) {
      _idleCheck ??= Timer.periodic(
        const Duration(seconds: 15),
        (_) => _checkIdle(),
      );
    } else {
      _idleCheck?.cancel();
      _idleCheck = null;
    }
  }

  @override
  Future<void> close() {
    _idleCheck?.cancel();
    return super.close();
  }
}
