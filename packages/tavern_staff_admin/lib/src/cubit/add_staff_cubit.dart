import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// How far adding someone is.
@immutable
sealed class AddStaffState {
  const AddStaffState();
}

/// Waiting for the admin.
final class AddStaffEditing extends AddStaffState {
  /// Creates an editing state.
  const AddStaffEditing();
}

/// Waiting for the server.
final class AddStaffSending extends AddStaffState {
  /// Creates a sending state.
  const AddStaffSending();
}

/// The server said no. The admin can try again.
final class AddStaffRefused extends AddStaffState {
  /// Creates a state that shows [error].
  const AddStaffRefused(this.error);

  /// Why it was refused.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is AddStaffRefused && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// There is an account, which needs the link for this [invite].
final class AddStaffDone extends AddStaffState {
  /// Creates a state with the new [invite].
  const AddStaffDone(this.invite);

  /// The secret for the invite link.
  final StaffInviteDto invite;
}

/// Sends the form that adds someone, once at a time.
class AddStaffCubit extends Cubit<AddStaffState> {
  /// Creates a cubit that sends the form with [_send].
  AddStaffCubit(this._send) : super(const AddStaffEditing());

  final Future<ApiResult<StaffInviteDto>> Function(AddStaffRequest request)
  _send;

  /// Hides the last error, now that the admin changes the form.
  void edit() {
    if (!isClosed && state is AddStaffRefused) {
      emit(const AddStaffEditing());
    }
  }

  /// Sends the form, unless it is on its way already.
  Future<void> submit(AddStaffRequest request) async {
    if (isClosed || state is AddStaffSending || state is AddStaffDone) {
      return;
    }
    emit(const AddStaffSending());
    final result = await _send(request);
    if (!isClosed) {
      emit(result.fold(onOk: AddStaffDone.new, onErr: AddStaffRefused.new));
    }
  }
}
