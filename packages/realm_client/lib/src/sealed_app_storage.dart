import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'app_storage.dart';

/// Keeps texts in [_storage] so that only the same Windows user can read them,
/// as browsers do with their cookies. A copy of the files is of no use to
/// anybody else.
final class const SealedAppStorage(final AppStorage _storage)
    implements AppStorage {
  @override
  String? read(String name) {
    final sealed = _storage.read(name);
    if (sealed == null) {
      return null;
    }
    try {
      final bytes = _convert(_unprotect, base64Decode(sealed));
      return bytes == null ? null : utf8.decode(bytes);
    } on FormatException {
      return null;
    }
  }

  @override
  bool write(String name, String text) =>
      switch (_convert(_protect, utf8.encode(text))) {
        final bytes? => _storage.write(name, base64Encode(bytes)),
        null => false,
      };

  @override
  void remove(String name) => _storage.remove(name);
}

/// `DATA_BLOB` of the Windows API.
final class _Blob extends Struct {
  @Uint32()
  external int length;
  external Pointer<Uint8> bytes;
}

/// `CryptProtectData` and `CryptUnprotectData` differ only in what the second
/// argument is, and both take none.
typedef _NativeCrypt = Int32 Function(
  Pointer<_Blob> input,
  Pointer<Void> description,
  Pointer<Void> entropy,
  Pointer<Void> reserved,
  Pointer<Void> prompt,
  Uint32 flags,
  Pointer<_Blob> output,
);
typedef _Crypt = int Function(
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_Blob>,
);

final _library = DynamicLibrary.open('crypt32.dll');
final _protect = _library.lookupFunction<_NativeCrypt, _Crypt>(
  'CryptProtectData',
);
final _unprotect = _library.lookupFunction<_NativeCrypt, _Crypt>(
  'CryptUnprotectData',
);
final _localFree = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>)
    >('LocalFree');

/// `CRYPTPROTECT_UI_FORBIDDEN`: fail rather than ask the person something.
const _withoutAsking = 1;

/// What [crypt] makes of [bytes], or `null` if Windows refuses.
Uint8List? _convert(_Crypt crypt, Uint8List bytes) => using((arena) {
  final input = arena<_Blob>();
  final output = arena<_Blob>();
  input.ref
    ..length = bytes.length
    ..bytes = arena<Uint8>(bytes.length);
  input.ref.bytes.asTypedList(bytes.length).setAll(0, bytes);
  final hasWorked = crypt(
    input,
    nullptr,
    nullptr,
    nullptr,
    nullptr,
    _withoutAsking,
    output,
  );
  if (hasWorked == 0) {
    return null;
  }
  final result = Uint8List.fromList(
    output.ref.bytes.asTypedList(output.ref.length),
  );
  _localFree(output.ref.bytes.cast());
  return result;
});
