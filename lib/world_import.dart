import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

// minecraft://?import= 接收本机绝对路径。只对文件名和路径段编码，
// 保留 Windows 盘符、目录分隔符，避免 & 和 # 等被解释为参数。
String worldImportUri(String path) {
  if (!p.windows.isAbsolute(path) ||
      p.windows.extension(path).toLowerCase() != '.mcworld') {
    throw ArgumentError.value(path, 'path');
  }
  final encoded = Uri.encodeComponent(path)
      .replaceAll('%3A', ':')
      .replaceAll('%5C', r'\');
  return 'minecraft://?import=$encoded';
}

typedef _ShellOpen = IntPtr Function(
  IntPtr,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Int32,
);
typedef _Open = int Function(
  int,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  int,
);

// 返回值只表示系统接收了启动请求。实际导入结果由基岩版提示。
bool requestWorldImport(String path) {
  if (!Platform.isWindows || !File(path).existsSync()) return false;
  return _openMinecraft(worldImportUri(path));
}

// 只启动系统关联的基岩版，不传入世界文件或导入参数。
bool requestGameLaunch() => _openMinecraft('minecraft://');

bool _openMinecraft(String target) {
  if (!Platform.isWindows) return false;
  final launch = DynamicLibrary.open('shell32.dll')
      .lookupFunction<_ShellOpen, _Open>('ShellExecuteW');
  return using((arena) {
    final uri = target.toNativeUtf16(allocator: arena);
    return launch(
          0,
          'open'.toNativeUtf16(allocator: arena),
          uri,
          nullptr,
          nullptr,
          1,
        ) >
        32;
  });
}
