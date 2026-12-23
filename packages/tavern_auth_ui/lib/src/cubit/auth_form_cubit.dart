import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// How far a form is that ends in a session.
@immutable
sealed class AuthFormState {
  const AuthFormState();
}

/// Waiting for the person.
final class AuthFormEditing extends AuthFormState {
  /// Creates an editing state.
  const AuthFormEditing();
}

/// Waiting for the server.
final class AuthFormSending extends AuthFormState {
  /// Creates a sending state.
  const AuthFormSending();
}

/// The server said no. The person can try again.
final class AuthFormRefused extends AuthFormState {
  /// Creates a state that shows [error].
  const AuthFormRefused(this.error);

  /// Why it was refused.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is AuthFormRefused && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The server said yes.
final class AuthFormDone extends AuthFormState {
  /// Creates a state with the new [session].
  const AuthFormDone(this.session);

  /// The session as it is now.
  final SessionDto session;

  @override
  bool operator ==(Object other) =>
      other is AuthFormDone && other.session == session;

  @override
  int get hashCode => session.hashCode;
}

/// Sends one form at a time.
class AuthFormCubit extends Cubit<AuthFormState> {
  /// Creates a cubit for a form that was not sent yet.
  AuthFormCubit() : super(const AuthFormEditing());

  /// Lets the person change the form again, and hides the last error.
  void edit() {
    if (state is! AuthFormSending) {
      emit(const AuthFormEditing());
    }
  }

  /// Sends the form with [send], unless it is on its way already.
  Future<void> submit(Future<ApiResult<SessionDto>> Function() send) async {
    if (state is AuthFormSending || state is AuthFormDone) {
      return;
    }
    emit(const AuthFormSending());
    final result = await send();
    if (!isClosed) {
      emit(result.fold(onOk: AuthFormDone.new, onErr: AuthFormRefused.new));
    }
  }
}
