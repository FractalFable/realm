import 'package:meta/meta.dart';

/// Whether the account has what is on this device.
@immutable
sealed class const SyncStatus();

/// Nobody is signed in, so all of it is only here.
final class const SyncSignedOut() extends SyncStatus;

/// Is comparing this device with the account for the first time.
final class const SyncStarting() extends SyncStatus;

/// Both have the same.
final class const SyncDone() extends SyncStatus;

/// The server cannot be reached. Everything goes to the account later.
final class const SyncWaiting() extends SyncStatus;

/// Something stays on one side.
final class const SyncIncomplete({
  /// Something in the account is from a newer version of the app.
  required final bool isTooOld,

  /// This device has no room for something in the account.
  required final bool isDeviceFull,

  /// Why the server did not take something, or `null` if it took all.
  required final String? refusal,
}) extends SyncStatus;
