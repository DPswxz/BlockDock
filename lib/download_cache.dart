part of 'delivery.dart';

// 缓存目录只包含「附件指纹-文件摘要.zip」，不保存商品名、用户 ID、令牌或下载链接。
String _fingerprint(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

class CacheRequest {
  final CatalogDelivery delivery;
  final Map<Uri, String> _keys = {};
  CacheRequest(
    this.delivery, {
    required String account,
    required String directory,
    required String product,
    required String game,
    required String revision,
    String volatileScope = '',
  }) {
    if (account.isEmpty || directory.isEmpty) throw Problem(tr('缺少账户或目录信息。'));
    for (final uri in delivery.files) {
      final contentId = delivery.attachmentIds[uri];
      final identity = contentId == null
          ? [uri.host, uri.path, volatileScope]
          : [contentId];
      _keys[uri] = _fingerprint([
        account,
        directory,
        product,
        game,
        revision,
        identity,
      ]);
    }
    // 没有附件 ID 且同一商品有多条完全相同路径时，不用临时查询参数猜测附件身份。
    final seen = <String>{}, duplicates = <String>{};
    for (final key in _keys.values) {
      if (!seen.add(key)) duplicates.add(key);
    }
    _keys.removeWhere((_, key) => duplicates.contains(key));
  }
}

typedef _Entry = ({
  File file,
  String key,
  String hash,
  int size,
  DateTime used,
});
typedef CacheUsage = ({int count, int bytes});

Future<String?> _zipHash(String path) => Isolate.run(() async {
  final file = File(path);
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file ||
      file.lengthSync() > CatalogTransfer.limit) {
    return null;
  }
  final input = InputFileStream(path);
  try {
    if (input.readUint32() != 0x04034b50) return null;
    input.setPosition(0);
    final directory = ZipDirectory();
    var count = 0;
    for (final _ in directory.headers(input, verify: true, files: false)) {
      if (++count > 60000) return null;
    }
    if (count == 0 || count != directory.totalCentralDirectoryEntries) {
      return null;
    }
  } catch (_) {
    return null;
  } finally {
    input.closeSync();
  }
  return (await sha256.bind(file.openRead()).first).toString();
});

class DownloadCache {
  static const defaultLimit = 4 * 1024 * 1024 * 1024;
  final String home;
  final int maxBytes;
  DownloadCache(this.home, {this.maxBytes = defaultLimit});
  Directory get _root => Directory(p.join(home, 'DownloadCache-v1'));
  static final _name = RegExp(r'^([a-f0-9]{64})-([a-f0-9]{64})\.zip$');
  static final _partial = RegExp(r'^[a-f0-9]{64}-[0-9]+\.part$');

  bool _safe({bool create = false}) {
    if (create &&
        FileSystemEntity.typeSync(home, followLinks: false) ==
            FileSystemEntityType.notFound) {
      Directory(home).createSync(recursive: true);
    }
    if (FileSystemEntity.typeSync(home, followLinks: false) !=
        FileSystemEntityType.directory) {
      return false;
    }
    if (create && !_root.existsSync()) _root.createSync();
    return FileSystemEntity.typeSync(_root.path, followLinks: false) ==
        FileSystemEntityType.directory;
  }

  // 只管理本程序创建的规则文件，永不递归删除目录、链接或用户的其他文件。
  List<_Entry> _entries({bool cleanPartial = false}) {
    final entries = <_Entry>[];
    if (!_safe()) return entries;
    for (final f in _root.listSync(followLinks: false).whereType<File>()) {
      final name = p.basename(f.path);
      final match = _name.firstMatch(name);
      if (match == null) {
        if (cleanPartial && _partial.hasMatch(name)) _discard(f);
        continue;
      }
      final stat = f.statSync();
      if (stat.type != FileSystemEntityType.file) continue;
      entries.add((
        file: f,
        key: match[1]!,
        hash: match[2]!,
        size: stat.size,
        used: stat.modified,
      ));
    }
    entries.sort((a, b) => b.used.compareTo(a.used));
    return entries;
  }

  void _discard(File f) {
    try {
      if (_safe() &&
          p.equals(p.dirname(f.path), _root.path) &&
          FileSystemEntity.typeSync(f.path, followLinks: false) ==
              FileSystemEntityType.file) {
        f.deleteSync();
      }
    } on FileSystemException {
      /* 锁定文件下次再清理 */
    }
  }

  CacheUsage usage() {
    final files = _entries(cleanPartial: true);
    return (
      count: files.length,
      bytes: files.fold<int>(0, (sum, f) => sum + f.size),
    );
  }

  CacheUsage clear() {
    for (final e in _entries(cleanPartial: true)) {
      _discard(e.file);
    }
    return usage();
  }

  // 清单只需要文件长度，整批读取一次目录。真正安装时仍逐个校验文件摘要。
  Map<Uri, int> lengths(Iterable<CacheRequest> requests) {
    try {
      final byKey = <String, int>{};
      for (final entry in _entries()) {
        byKey.putIfAbsent(entry.key, () => entry.size);
      }
      return {
        for (final request in requests)
          for (final entry in request._keys.entries)
            if (byKey[entry.value] case final int bytes when bytes > 0)
              entry.key: bytes,
      };
    } on FileSystemException {
      return {};
    }
  }

  DownloadSelection lookup(CacheRequest request, {bool ignore = false}) {
    final selection = DownloadSelection._(this, request);
    if (ignore) return selection;
    try {
      final entries = _entries();
      for (final row in request._keys.entries) {
        final entry = entries.where((e) => e.key == row.value).firstOrNull;
        if (entry != null) selection._hits[row.key] = entry;
      }
    } on FileSystemException {
      /* 缓存不可用时仍支持普通安装 */
    }
    return selection;
  }

  Future<DownloadSelection> inspect(
    CacheRequest request, {
    bool ignore = false,
  }) async {
    final selection = lookup(request, ignore: ignore);
    for (final row in selection._hits.entries.toList()) {
      try {
        if (await _zipHash(row.value.file.path) == row.value.hash) continue;
        _discard(row.value.file);
      } on FileSystemException {
        /* 读取失败不使用 */
      }
      selection._hits.remove(row.key);
    }
    return selection;
  }

  Future<bool> _store(String key, File source, Set<String> keep) async {
    File? pending;
    try {
      final size = await source.length();
      if (size > maxBytes || !_safe(create: true)) return false;
      final staging = File(
        p.join(_root.path, '$key-${Random.secure().nextInt(1 << 32)}.part'),
      );
      pending = await staging.create(exclusive: true);
      await source.copy(pending.path);
      final hash = await _zipHash(pending.path);
      if (hash == null || !_safe()) return false;
      final destination = p.join(_root.path, '$key-$hash.zip');
      final entries = _entries();
      var total = size;
      for (final e in entries) {
        if (e.key == key) {
          _discard(e.file);
          if (e.file.existsSync()) return false;
        } else {
          total += e.size;
        }
      }
      for (final e in entries.reversed) {
        if (total <= maxBytes) break;
        if (e.key == key || keep.contains(e.key)) continue;
        _discard(e.file);
        if (!e.file.existsSync()) total -= e.size;
      }
      if (total > maxBytes ||
          FileSystemEntity.typeSync(destination, followLinks: false) !=
              FileSystemEntityType.notFound) {
        return false;
      }
      await pending.rename(destination);
      return true;
    } on FileSystemException {
      return false;
    } finally {
      if (pending != null) _discard(pending);
    }
  }
}

class DownloadSelection {
  final DownloadCache _cache;
  final CacheRequest request;
  final Map<Uri, _Entry> _hits = {};
  int saved = 0;
  DownloadSelection._(this._cache, this.request);
  CatalogDelivery get remaining => request.delivery.subset(
    request.delivery.files.where((url) => !_hits.containsKey(url)),
  );
  int get cachedBytes => _hits.values.fold(0, (sum, e) => sum + e.size);
  int get cachedCount => _hits.length;
  int get retained => cachedCount + saved;
  bool get allCached =>
      cachedCount > 0 && cachedCount == request.delivery.files.length;
  Future<void> _save(Uri url, File file) async {
    final key = request._keys[url];
    if (key == null) return;
    if (await _cache._store(key, file, request._keys.values.toSet())) saved++;
  }

  // 用户按展示的下载量确认后，缓存变动时必须停止，不能悄悄改为联网重下。
  Future<void> _restore(Uri url, File target) async {
    final e = _hits[url]!;
    try {
      if (_cache._safe() &&
          FileSystemEntity.typeSync(e.file.path, followLinks: false) ==
              FileSystemEntityType.file &&
          e.file.lengthSync() == e.size) {
        await e.file.copy(target.path);
        if (await _zipHash(target.path) == e.hash) {
          try {
            await e.file.setLastModified(DateTime.now());
          } on FileSystemException {
            /* 不影响本次读取 */
          }
          return;
        }
        _cache._discard(e.file);
      }
    } on FileSystemException {
      /* 在确认之后被移除或锁定 */
    }
    _hits.remove(url);
    throw Problem(tr('下载缓存已变更或无法读取，请重新核对下载量后重试。'));
  }
}
