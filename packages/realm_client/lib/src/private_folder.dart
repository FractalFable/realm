import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Makes [folder], if it is not there, one that only the person who uses this
/// Mac can open. Returns whether it worked.
bool makePrivate(Directory folder) {
  try {
    folder.createSync(recursive: true);
  } on FileSystemException {
    return false;
  }
  final chmod = DynamicLibrary.process()
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Uint16),
        int Function(Pointer<Utf8>, int)
      >('chmod');
  return using(
    (arena) =>
        chmod(folder.path.toNativeUtf8(allocator: arena), _onlyOwner) == 0,
  );
}

/// `rwx------`.
const _onlyOwner = 448;
