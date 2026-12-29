import 'i18n.dart';

import 'dart:convert' show jsonEncode, utf8;
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;

import 'model.dart';
import 'mods.dart';
import 'storage.dart';
export 'trash.dart' show TrashItem, RemovalPlan;
part 'replacement.dart';
part 'catalog_plan.dart';
part 'sharing.dart';

const _mb = 1024 * 1024;
String _component(String s) {
  if (s.isEmpty ||
      s == '.' ||
      s == '..' ||
      s.endsWith(' ') ||
      s.endsWith('.') ||
      RegExp(r'[<>:"/\\|?*\x00-\x1f]').hasMatch(s) ||
      RegExp(
        r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)',
        caseSensitive: false,
      ).hasMatch(s)) {
    throw Problem(tr("不支持此文件名：{0}", [s]));
  }
  return s;
}

class _Import {
  final Directory stage;
  int bytes = 0, count = 0, serial = 0;
  final List<Pack> results = [];
  final bool catalog;
  _Import(this.stage, {this.catalog = false});
  void check(int size) {
    bytes += size;
    if (++count > 60000 || size < 0 || size > 512 * _mb || bytes > 2048 * _mb) {
      throw Problem(tr('安装批次过大，请分批安装。单个文件上限 512 MB，解包总量上限 2 GB。'));
    }
  }

  Directory folder() =>
      Directory(p.join(stage.path, 'part${serial++}'))..createSync();
  void unzip(File file, Directory dir) {
    if (file.lengthSync() > 1024 * _mb) throw Problem(tr('单个压缩包大小上限为 1 GB。'));
    final input = InputFileStream(file.path);
    try {
      final archive = ZipDecoder().decodeStream(input, verify: true);
      for (final item in archive) {
        if (item.isSymbolicLink || item.isHardLink) {
          throw Problem(tr('模组包内包含链接，已取消。'));
        }
        check(item.size);
        if (item.isDirectory) continue;
        final parts = item.name.replaceAll('\\', '/').split('/');
        while (parts.isNotEmpty && parts.first == '.') {
          parts.removeAt(0);
        }
        if (parts.isEmpty || parts.first == '__MACOSX') continue;
        if (catalog &&
            const {
              '.exe',
              '.com',
              '.msi',
              '.bat',
              '.cmd',
              '.ps1',
              '.lnk',
              '.url',
              '.dll',
              '.vbs',
              '.scr',
              '.hta',
            }.contains(p.extension(parts.last).toLowerCase())) {
          throw Problem(tr('商城包包含不支持的可执行文件，已停止安装。'));
        }
        final dest = p.joinAll([dir.path, ...parts.map(_component)]);
        if (!p.isWithin(dir.path, dest) || File(dest).existsSync()) {
          throw Problem(tr("压缩包内的路径冲突：{0}", [item.name]));
        }
        File(dest).parent.createSync(recursive: true);
        final stream = OutputFileStream(dest, bufferSize: 65536);
        try {
          item.writeContent(stream);
        } finally {
          stream.closeSync();
        }
        if (File(dest).lengthSync() != item.size) {
          throw Problem(tr("压缩内容不完整：{0}", [item.name]));
        }
      }
    } finally {
      input.closeSync();
    }
  }

  void inspect(Directory d, int depth) {
    if (depth > 12) throw Problem(tr('模组嵌套层级过多。'));
    if (File(p.join(d.path, 'level.dat')).existsSync()) {
      throw Problem(tr('这是世界存档，请选择模组文件。'));
    }
    if (File(p.join(d.path, 'manifest.json')).existsSync()) {
      final pack = Pack.read(
        d.path,
        null,
        catalog ? Source.market : Source.local,
      );
      if (catalog &&
          pack.protected &&
          !(File(p.join(d.path, 'signatures.json')).existsSync() &&
              File(p.join(d.path, 'contents.json')).existsSync())) {
        throw Problem(tr('商城包的签名或内容清单不完整，请通过游戏安装。'));
      }
      if (!catalog && pack.protected) throw Problem(tr('请使用游戏安装带签名或受保护的内容。'));
      results.add(pack);
      return;
    }
    for (final file in d.listSync(followLinks: false)) {
      if (file is Directory) inspect(file, depth + 1);
      if (file is File &&
          [
            '.mcaddon',
            '.mcpack',
            '.zip',
          ].contains(p.extension(file.path).toLowerCase())) {
        final next = folder();
        unzip(file, next);
        inspect(next, depth + 1);
      }
    }
  }

  void read(String src) {
    final dest = folder();
    final before = results.length;
    noLink(src);
    if (Directory(src).existsSync()) {
      if (!File(p.join(src, 'manifest.json')).existsSync()) {
        throw Problem(tr('选择的文件夹根目录需要包含 manifest.json。'));
      }
      if (p.isWithin(src, stage.path)) throw Problem(tr('请选择单独的模组目录。'));
      for (final entry in Directory(
        src,
      ).listSync(recursive: true, followLinks: false)) {
        if (entry is Link) throw Problem(tr('模组内含文件链接。'));
        if (entry is! File) continue;
        check(entry.lengthSync());
        final rel = p.relative(entry.path, from: src);
        final to = p.joinAll([dest.path, ...p.split(rel).map(_component)]);
        File(to).parent.createSync(recursive: true);
        entry.copySync(to);
      }
    } else {
      if (![
        '.mcpack',
        '.mcaddon',
        '.zip',
      ].contains(p.extension(src).toLowerCase())) {
        throw Problem(tr('支持 .mcpack、.mcaddon 和 .zip 文件。'));
      }
      unzip(File(src), dest);
    }
    inspect(dest, 0);
    if (results.length == before) {
      throw Problem(tr("{0} 内没有找到模组清单 manifest.json。", [p.basename(src)]));
    }
  }
}

// 非交互调用默认不覆盖。UI 必须先检查冲突，再取得用户对本次变更的确认。
List<Pack> install(Layout layout, List<String> paths) =>
    _installNew(layout, paths, null);

List<Pack> installCatalog(
  Layout layout,
  List<String> paths,
  Set<String> expected,
) => _installNew(layout, paths, expected);

List<Pack> _installNew(
  Layout layout,
  List<String> paths,
  Set<String>? expected,
) {
  final batch = prepareInstall(
    layout,
    paths,
    expected: expected,
    skipCurrent: true,
  );
  try {
    if (batch.old.isNotEmpty) throw Problem(tr('已有相同包 ID，请在方块仓中选择更新或覆盖安装。'));
    return batch.commit(null);
  } finally {
    batch.dispose();
  }
}

String _destination(String root, String id, Kind kind, Source source) => p.join(
  root,
  kind.folder,
  source == Source.market
      ? 'bd_$id'
      : 'bd_${id.replaceAll('-', '').substring(0, 16)}',
);

/// 只解包到唯一临时目录，关闭确认窗口时不会移动原文件。
InstallBatch prepareInstall(
  Layout layout,
  List<String> paths, {
  Set<String>? expected,
  Set<String>? target,
  bool skipCurrent = false,
}) {
  requireClosed();
  final catalog = expected != null;
  if (catalog &&
      (layout.store == null || !Directory(layout.store!).existsSync())) {
    throw Problem(tr('未找到基岩版的商店目录，请检查当前游戏目录。'));
  }
  if (paths.isEmpty || (expected != null && expected.isEmpty)) {
    throw Problem(tr('缺少包标识或安装文件。'));
  }
  final root = Directory(catalog ? layout.store! : layout.shared);
  if (!catalog) root.createSync(recursive: true);
  noLink(root.path);
  final temp = root.createTempSync('.blockdock-');
  try {
    final batch = _Import(temp, catalog: catalog);
    for (final src in paths) {
      batch.read(src);
    }
    final ids = batch.results.map((x) => x.id).toSet();
    if (ids.length != batch.results.length) {
      throw Problem(tr('安装文件中有重复的包 ID，请只选择一个版本。'));
    }
    if (target != null &&
        (!ids.containsAll(target) || !target.containsAll(ids))) {
      throw Problem(tr('所选文件与要更新的模组不一致。请一次选择完整的配套包。'));
    }
    final scanned = layout.scan(null, allCopies: true);
    if (expected != null) {
      if (scanned.warnings.isNotEmpty) throw Problem(tr('有模组清单无法读取，请先检查读取提示。'));
      final requiredIds = expected.map(parseId).toSet();
      final present = scanned.packs
          .where((x) => x.source == Source.market)
          .map((x) => x.id)
          .toSet();
      if (!requiredIds.containsAll(ids) ||
          !{...present, ...ids}.containsAll(requiredIds)) {
        throw Problem(tr('文件与库中记录的包 ID 不完全匹配，已取消整套安装。'));
      }
    }
    final incoming = batch.results
        .where(
          (pack) =>
              !(skipCurrent &&
                  catalog &&
                  scanned.packs.any(
                    (x) =>
                        x.source == Source.market &&
                        x.kind == pack.kind &&
                        x.key == pack.key,
                  )),
        )
        .toList();
    final plan = InstallBatch._(
      layout,
      root.path,
      temp.path,
      incoming,
      scanned,
    );
    if (target != null && plan.old.isEmpty) throw Problem(tr('原模组已移走，请刷新后重试。'));
    return plan;
  } catch (_) {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
    rethrow;
  }
}

Future<String> backupWorld(Preferences prefs, World world) async {
  requireClosed();
  final folder = Directory(p.join(prefs.home, 'worlds'))
    ..createSync(recursive: true);
  final name = world.name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
  final file = p.join(folder.path, '$name-${unique()}.mcworld');
  await ZipFileEncoder().zipDirectory(
    Directory(world.path),
    filename: file,
    followLinks: false,
  );
  return file;
}
