import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'delivery.dart';
import 'market.dart';
import 'storage.dart';

// 仅缓存重新编码的小图。文件名不含账号、商品名、签名或下载地址。
class OfferCovers {
  OfferCovers(this.home, this.scope, {this.fetch, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    if (!RegExp(r'^[0-9a-f]{16}$').hasMatch(scope)) {
      throw ArgumentError('scope');
    }
  }

  final String home, scope;
  final FetchContent? fetch;
  final DateTime Function() _clock;
  static const _maxInput = 3 * 1024 * 1024;
  static const _maxFile = 192 * 1024;
  // 每张最多 192 KiB，按最坏情况限制目录中图片数量。
  static const _maxFiles = (32 * 1024 * 1024) ~/ _maxFile;
  static const _cooldown = Duration(minutes: 5);
  static final _fileName = RegExp(r'^[a-f0-9]{64}-[a-f0-9]{64}\.png$');
  late final _root = Directory(p.join(home, 'Covers-v1', scope));
  HttpClient? _client;
  final _queue = Queue<Future<void> Function()>();
  final _jobs = <String, Future<Uint8List?>>{};
  final _retry = <String, DateTime>{};
  // 排序或切换筛选时，同一商品会挂到新的一行。请求以最新的行判断是否还需加载。
  final _wanted = <String, bool Function()?>{};
  final _keys = Expando<String>();
  DateTime? _paused;
  int _active = 0;
  bool _closed = false;

  String _digest(Object value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();

  String _key(AccountOffer item) => _keys[item] ??= _digest([
    item.id,
    for (final id in item.packIds.toList()..sort())
      [id, item.versions[id]?.version],
  ]);

  // 列表重绘、排序和同一张图的并发读取复用一个 Future。签名轮换不重复下载。
  Future<Uint8List?>? load(
    AccountOffer item, {
    required bool online,
    required bool saved,
    bool Function()? wanted,
  }) {
    if (_closed || item.id.isEmpty) return null;
    final uri = item.thumbnail;
    if (uri == null && (online || !saved)) return null;
    final id = _key(item);
    final source = uri == null ? '' : _digest([uri.host, uri.path]);
    final key = '$id-$source';
    if (_wanted.containsKey(key)) _wanted[key] = wanted;
    final existing = _jobs[key];
    final retry = _retry[key];
    if (existing != null && (retry == null || retry.isAfter(_clock()))) {
      return existing;
    }
    if (!online && (!saved || uri != null)) return null;
    _retry.remove(key);
    final task = Completer<Uint8List?>();
    _jobs[key] = task.future;
    _wanted[key] = wanted;
    _queue.add(() async {
      Uint8List? bytes;
      try {
        if (_closed || _wanted[key]?.call() == false) return;
        if (saved) bytes = await _read(id, source);
        if (bytes != null ||
            _closed ||
            !online ||
            uri == null ||
            _wanted[key]?.call() == false ||
            (_paused?.isAfter(_clock()) ?? false)) {
          return;
        }
        bytes = await _download(uri);
        if (!_closed && saved && bytes != null) _store(id, source, bytes);
      } catch (_) {
        // 图片失败只显示默认图标。网络异常可能含签名，不输出到界面和日志。
      } finally {
        if (bytes == null && !_closed) {
          if (!online || _wanted[key]?.call() == false) {
            _jobs.remove(key);
          } else {
            _retry[key] = _paused?.isAfter(_clock()) == true
                ? _paused!
                : _clock().add(_cooldown);
          }
        }
        _wanted.remove(key);
        task.complete(_closed ? null : bytes);
        if (_jobs.length > 128) {
          final oldest = _jobs.keys.first;
          _jobs.remove(oldest);
          _retry.remove(oldest);
        }
      }
    });
    _run();
    return task.future;
  }

  void _run() {
    while (_active < 2 && _queue.isNotEmpty) {
      _active++;
      unawaited(
        _queue.removeFirst()().whenComplete(() {
          _active--;
          _run();
        }),
      );
    }
  }

  Future<Uint8List?> _download(Uri uri) async {
    final response = fetch == null
        ? await fetchCover(
            _client ??= HttpClient()
              ..autoUncompress = false
              ..connectionTimeout = const Duration(seconds: 4)
              ..maxConnectionsPerHost = 2,
            uri,
          )
        : await fetch!(uri);
    if (response.status == 429) _paused = _clock().add(_cooldown);
    if (_closed ||
        response.status != 200 ||
        response.length > _maxInput ||
        response.length == 0) {
      await response.bytes.listen(null).cancel();
      return null;
    }
    final buffer = BytesBuilder(copy: false);
    final timer = Stopwatch()..start();
    await for (final chunk in response.bytes.timeout(
      const Duration(seconds: 5),
    )) {
      if (_closed ||
          chunk.length + buffer.length > _maxInput ||
          timer.elapsed.inSeconds > 10) {
        return null;
      }
      buffer.add(chunk);
      if (buffer.length == chunk.length &&
          chunk.length >= 12 &&
          !_image(chunk)) {
        return null;
      }
    }
    if (response.length > 0 && buffer.length != response.length) return null;
    final data = buffer.takeBytes();
    if (!_image(data)) return null;
    return _thumbnail(data);
  }

  bool _image(List<int> data) =>
      data.length >= 12 &&
      ((data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff) ||
          (data[0] == 137 && data[1] == 80 && data[2] == 78 && data[3] == 71) ||
          (String.fromCharCodes(data.take(4)) == 'RIFF' &&
              String.fromCharCodes(data.skip(8).take(4)) == 'WEBP'));

  // 先读取尺寸，再让引擎缩放解码第一帧，避免在列表中持有整幅大图。
  Future<Uint8List?> _thumbnail(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? info;
    ui.Codec? codec;
    ui.Image? image;
    try {
      info = await ui.ImageDescriptor.encoded(buffer);
      if (info.width * info.height > 16 * 1024 * 1024 ||
          max(info.width, info.height) > 8192) {
        return null;
      }
      final ratio = min(1.0, 192 / max(info.width, info.height));
      codec = await info.instantiateCodec(
        targetWidth: max(1, (info.width * ratio).round()),
        targetHeight: max(1, (info.height * ratio).round()),
      );
      image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes > _maxFile) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image?.dispose();
      codec?.dispose();
      info?.dispose();
      buffer.dispose();
    }
  }

  List<File> _files() {
    checkUnder(home, _root.path);
    if (!_root.existsSync()) return [];
    return _root
        .listSync(followLinks: false)
        .whereType<File>()
        .where((f) => _fileName.hasMatch(p.basename(f.path)))
        .toList();
  }

  // 每个目录只建立一次索引，避免每显示一行都重新枚举整个缓存目录。
  late final _disk = <String, File>{
    for (final file in _files()) p.basename(file.path).substring(0, 64): file,
  };

  Future<Uint8List?> _read(String id, String source) async {
    try {
      final file = _disk[id];
      if (file == null ||
          (source.isNotEmpty && p.basename(file.path) != '$id-$source.png')) {
        return null;
      }
      _disk.remove(id);
      _disk[id] = file;
      checkUnder(home, file.path);
      if (!file.existsSync() || file.lengthSync() > _maxFile) return null;
      final data = await file.readAsBytes();
      // 本机只保存小尺寸 PNG。
      if (data.length < 24 || data[0] != 137 || !_image(data)) return null;
      final header = ByteData.sublistView(data);
      if (header.getUint32(16) > 192 || header.getUint32(20) > 192) return null;
      return data;
    } catch (_) {
      return null;
    }
  }

  void _store(String id, String source, Uint8List data) {
    final path = p.join(_root.path, '$id-$source.png');
    checkUnder(home, path);
    final old = _disk[id];
    atomicWrite(path, data);
    _disk.remove(id);
    _disk[id] = File(path);
    if (old != null && old.path != path) _discard(old);
    while (_disk.length > _maxFiles) {
      _discard(_disk.remove(_disk.keys.first)!);
    }
  }

  void _discard(File file) {
    try {
      checkUnder(home, file.path);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {
      // 保留被占用的图片，不能影响退出登录。
    }
  }

  void dispose({bool clear = false}) {
    _closed = true;
    _client?.close(force: true);
    _jobs.clear();
    _wanted.clear();
    _retry.clear();
    if (clear) {
      try {
        for (final file in _files()) {
          _discard(file);
        }
      } catch (_) {
        // 保留被占用的图片，不能影响退出登录。
      }
    }
  }
}
