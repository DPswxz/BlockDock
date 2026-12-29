import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'i18n.dart';
import 'market.dart';
import 'storage.dart';

enum SizeOrder {
  normal,
  largest,
  smallest;

  SizeOrder get next => values[(index + 1) % values.length];

  // 同容量保持原顺序。未知值在两个方向都排最后。
  void sort<T>(List<T> rows, int? Function(T) bytes) {
    if (this == normal) return;
    final keys = {for (final (i, row) in rows.indexed) row: (i, bytes(row))};
    rows.sort((a, b) {
      final (i, x) = keys[a]!;
      final (j, y) = keys[b]!;
      if (x == y) return i.compareTo(j);
      if (x == null) return 1;
      if (y == null) return -1;
      return this == largest ? y.compareTo(x) : x.compareTo(y);
    });
  }
}

String libraryMB(int bytes) {
  final mb = bytes / (1024 * 1024);
  if (bytes > 0 && mb < .01) return '< 0.01 MB';
  return '${mb.toStringAsFixed(2)} MB';
}

String totalMB(Iterable<int?> rows) {
  var sum = 0, known = 0, missing = false;
  for (final value in rows) {
    if (value == null) {
      missing = true;
    } else {
      sum += value;
      known++;
    }
  }
  if (!missing) return libraryMB(sum);
  if (known == 0) return tr('大小未知');
  // 未知部分只给下界，保留两位小数并向下取整。
  final lower = (sum * 100 ~/ (1024 * 1024)) / 100;
  return lower == 0 ? '> 0 MB' : '≥ ${lower.toStringAsFixed(2)} MB';
}

enum SizeSource { local, removed, download }

typedef OfferSize = ({int bytes, SizeSource source});

// 整套计算，避免将部分安装的本地占用误报成整个商品的容量。
OfferSize? offerSize(OfferMatch row, Map<String, int?> sizes, int? download) {
  final removed = row.restorable;
  if (row.complete || removed != null) {
    final paths = <String?>{
      if (row.localTemplate != null) row.localTemplate!.path,
      for (final group in row.groups)
        for (final part in group.parts) part.path,
      if (removed != null)
        for (final part in removed.parts) part.path,
    };
    if (paths.isNotEmpty && paths.every((path) => sizes[path] != null)) {
      return (
        bytes: paths.fold<int>(0, (sum, path) => sum + sizes[path]!),
        source: removed == null ? SizeSource.local : SizeSource.removed,
      );
    }
  }
  return download == null
      ? null
      : (bytes: download, source: SizeSource.download);
}

// 记住版本与选中附件的指纹、完整字节数。缓存中没有商品名称、账户或下载地址。
// 同版本临时签名变化可以复用；切换优化版、替换文件、换版本均重新查询。
class OfferSizeCache {
  final String scope;
  final String _path;
  final _entries = <String, (String, int)>{};
  final _keys = Expando<(String, String)>();
  final String game;

  OfferSizeCache(String home, this.scope, this.game)
    : _path = p.join(home, 'offer-sizes-$scope.json') {
    if (!RegExp(r'^[0-9a-f]{16}$').hasMatch(scope)) {
      throw ArgumentError('scope');
    }
    try {
      final file = File(_path);
      checkUnder(home, _path);
      if (!file.existsSync() || file.lengthSync() > 1024 * 1024) return;
      final data = jsonDecode(file.readAsStringSync());
      if (data is! Map<String, dynamic>) return;
      final digest = RegExp(r'^[0-9a-f]{64}$');
      for (final entry in data.entries.take(4096)) {
        if (entry.value case [String files, int bytes]) {
          if (digest.hasMatch(entry.key) &&
              digest.hasMatch(files) &&
              bytes > 0 &&
              bytes <= 1 << 40) {
            _entries[entry.key] = (files, bytes);
          }
        }
      }
    } catch (_) {
      // 可重新获取，损坏的记录不影响登录和清单。
    }
  }

  static String _digest(Object data) =>
      sha256.convert(utf8.encode(jsonEncode(data))).toString();

  (String, String) _key(AccountOffer o) => _keys[o] ??= (
    _digest([
      game,
      o.id,
      o.type,
      for (final id in o.packIds.toList()..sort())
        [id, o.versions[id]?.version],
    ]),
    _digest(
      [
        for (final uri in o.delivery.files)
          _digest([uri.host, uri.path, o.delivery.attachmentIds[uri]]),
      ]..sort(),
    ),
  );

  int? lookup(AccountOffer o) {
    if (o.bundle || !o.completeIds) return null;
    final (revision, files) = _key(o);
    final entry = _entries[revision];
    if (entry == null) return null;
    if (o.delivery.available) return files == entry.$1 ? entry.$2 : null;
    // 离线清单不携带链接，只复用版本明确且全部匹配的记录。
    return o.packIds.every(o.versions.containsKey) ? entry.$2 : null;
  }

  void remember(AccountOffer o, int bytes) {
    if (o.bundle || !o.completeIds || bytes <= 0 || !o.delivery.available) {
      return;
    }
    final (revision, files) = _key(o);
    _entries[revision] = (files, bytes);
    if (_entries.length > 4096) _entries.remove(_entries.keys.first);
  }

  void save() {
    try {
      checkUnder(p.dirname(_path), _path);
      atomicWrite(
        _path,
        utf8.encode(
          jsonEncode({
            for (final e in _entries.entries) e.key: [e.value.$1, e.value.$2],
          }),
        ),
      );
    } catch (_) {
      // 写入失败仍然保留会话中的容量。
    }
  }

  void clear() {
    _entries.clear();
    try {
      checkUnder(p.dirname(_path), _path);
      if (File(_path).existsSync()) File(_path).deleteSync();
    } catch (_) {
      // 仅含不可用于下载的容量数据。
    }
  }
}
