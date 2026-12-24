import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

// 使用目录项里的文件长度统计逻辑大小。跳过重解析点，避免把外部文件计入模组。
final class _FindData extends Struct {
  @Uint32()
  external int attributes;
  @Array(6)
  external Array<Uint32> timestamps;
  @Uint32()
  external int high;
  @Uint32()
  external int low;
  @Array(2)
  external Array<Uint32> reserved;
  @Array(260)
  external Array<Uint16> name;
  @Array(14)
  external Array<Uint16> shortName;
}

final _kernel = DynamicLibrary.open('kernel32.dll');
final _first = _kernel
    .lookupFunction<
      IntPtr Function(Pointer<Utf16>, Pointer<_FindData>),
      int Function(Pointer<Utf16>, Pointer<_FindData>)
    >('FindFirstFileW');
final _next = _kernel
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<_FindData>),
      int Function(int, Pointer<_FindData>)
    >('FindNextFileW');
final _close = _kernel
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('FindClose');

int? measure(String root) {
  try {
    if (!Directory(root).existsSync() || FileSystemEntity.isLinkSync(root)) {
      return null;
    }
    if (!Platform.isWindows) {
      return Directory(root)
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .fold<int>(0, (n, f) => n + f.lengthSync());
    }
    int total = 0;
    final data = calloc<_FindData>();
    final pending = [root];
    try {
      while (pending.isNotEmpty) {
        final dir = pending.removeLast();
        final path = p.join(dir, '*').toNativeUtf16();
        final handle = _first(path, data);
        malloc.free(path);
        if (handle == -1) return null;
        try {
          do {
            final info = data.ref;
            if (info.attributes & 0x400 != 0) continue;
            if (info.attributes & 0x10 == 0) {
              total += (info.high << 32) | info.low;
            } else {
              final name = String.fromCharCodes([
                for (int i = 0; i < 260 && info.name[i] != 0; i++) info.name[i],
              ]);
              if (name != '.' && name != '..') pending.add(p.join(dir, name));
            }
          } while (_next(handle, data) != 0);
        } finally {
          _close(handle);
        }
      }
      return total;
    } finally {
      calloc.free(data);
    }
  } on FileSystemException {
    return null;
  }
}

Map<String, int?> scanSizes(List<String> roots) => {
  for (final dir in roots) dir: measure(dir),
};
