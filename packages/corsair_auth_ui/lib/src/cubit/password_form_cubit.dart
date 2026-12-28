import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// How far a form for a new password is. It never holds a password.
@immutable
sealed class const PasswordFormState();

/// Waiting for the player.
final class const PasswordFormEditing() extends PasswordFormState {
  @override
  bool operator ==(Object other) => other is PasswordFormEditing;

  @override
  int get hashCode => (PasswordFormEditing).hashCode;
}

/// Waiting for the server.
final class const PasswordFormSending() extends PasswordFormState {
  @override
  bool operator ==(Object other) => other is PasswordFormSending;

  @override
  int get hashCode => (PasswordFormSending).hashCode;
}

/// The server did not say yes. The player can try again.
final class const PasswordFormRefused(final ApiError error)
    extends PasswordFormState {
  @override
  bool operator ==(Object other) =>
      other is PasswordFormRefused && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// Sends one new password at a time.
class PasswordFormCubit extends Cubit<PasswordFormState> {
  /// Creates a cubit for a form that was not sent yet.
  PasswordFormCubit() : super(const PasswordFormEditing());

  /// Hides the last error, because the player is changing something.
  void edit() {
    if (state is PasswordFormRefused) {
      emit(const PasswordFormEditing());
    }
  }

  /// Sends the form with [send], and returns whether it was accepted.
  ///
  /// Does nothing while the form is on its way already.
  Future<bool> submit<T>(Future<ApiResult<T>> Function() send) async {
    if (state is PasswordFormSending) {
      return false;
    }
    emit(const PasswordFormSending());
    final result = await send();
    if (!isClosed) {
      emit(
        result.fold(
          onOk: (_) => const PasswordFormEditing(),
          onErr: PasswordFormRefused.new,
        ),
      );
    }
    return result.isOk;
  }
}
