import 'i18n.dart';

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'model.dart';

// 只检查 EXE 名称，不读取或操作游戏进程。使用 Windows 进程快照避免启动控制台。
final class _Entry extends Struct {
  @Uint32()
  external int size;
  @Uint32()
  external int usage;
  @Uint32()
  external int pid;
  @UintPtr()
  external int heap;
  @Uint32()
  external int module;
  @Uint32()
  external int threads;
  @Uint32()
  external int parent;
  @Int32()
  external int priority;
  @Uint32()
  external int flags;
  @Array(260)
  external Array<Uint16> name;
}

typedef _EnumProc = Int32 Function(IntPtr, Pointer<_Entry>);
typedef _EnumDart = int Function(int, Pointer<_Entry>);
final _kernel = DynamicLibrary.open('kernel32.dll');
final _snapshot = _kernel
    .lookupFunction<IntPtr Function(Uint32, Uint32), int Function(int, int)>(
      'CreateToolhelp32Snapshot',
    );
final _first = _kernel.lookupFunction<_EnumProc, _EnumDart>('Process32FirstW');
final _next = _kernel.lookupFunction<_EnumProc, _EnumDart>('Process32NextW');
final _close = _kernel
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

bool gameRunning() {
  if (!Platform.isWindows) return false;
  final handle = _snapshot(2, 0);
  if (handle == -1) throw Problem(tr('无法检查游戏进程，已暂停文件写入。'));
  final entry = calloc<_Entry>();
  try {
    entry.ref.size = sizeOf<_Entry>();
    if (_first(handle, entry) == 0) throw Problem(tr('无法获取游戏状态。'));
    do {
      final chars = entry.ref.name;
      if (!const [77, 109, 66, 98].contains(chars[0])) continue;
      final name = String.fromCharCodes([
        for (int i = 0; i < 260 && chars[i] != 0; i++) chars[i],
      ]).toLowerCase();
      if (const {
        'minecraft.windows.exe',
        'minecraft.windows.beta.exe',
        'minecraft.exe',
        'minecraftpreview.exe',
        'minecraft.windows.gdk.exe',
        'bedrock_server.exe',
      }.contains(name)) {
        return true;
      }
    } while (_next(handle, entry) != 0);
    return false;
  } finally {
    calloc.free(entry);
    _close(handle);
  }
}
