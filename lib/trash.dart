import 'i18n.dart';

import 'dart:io';

import 'package:path/path.dart' as p;

import 'model.dart';
import 'mods.dart';
import 'storage.dart';

String _root(Layout layout, Source src, [String? worldId]) {
  if (src == Source.world && worldId != null) {
    final path = p.join(layout.worlds, _origin(worldId));
    checkUnder(layout.account, path);
    if (!File(p.join(path, 'level.dat')).existsSync()) {
      throw Problem(tr('原世界已移走，无法操作世界内的文件。'));
    }
    return path;
  }
  if (src == Source.market && layout.store != null) return layout.store!;
  if (src == Source.local) return layout.shared;
  throw Problem(tr('只能移除共享包和本机商店下载文件。'));
}

String _origin(dynamic s) {
  if (s is! String ||
      s.isEmpty ||
      s == '.' ||
      s == '..' ||
      s.endsWith('.') ||
      s.endsWith(' ') ||
      RegExp(r'[<>:"/\\|?*\x00-\x1F]').hasMatch(s)) {
    throw Problem.localized('回收站目录名无效。');
  }
  return s;
}

void _moveAll(Map<String, String> moves, {void Function()? finish}) {
  for (final dest in moves.values) {
    if (FileSystemEntity.typeSync(dest, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw Problem(tr('目标已存在，已取消以免覆盖。'));
    }
  }
  final done = <String>[];
  try {
    for (final entry in moves.entries) {
      Directory(entry.value).parent.createSync(recursive: true);
      Directory(entry.key).renameSync(entry.value);
      done.add(entry.key);
    }
    finish?.call();
  } catch (_) {
    for (final src in done.reversed) {
      Directory(moves[src]!).renameSync(src);
    }
    rethrow;
  }
}

class RemovalPlan {
  final Mod mod;
  final String? worldId;
  String? worldName;
  final retained = <String>[];
  final changes = <World, StackSet>{};
  final details = <String>[];
  final _excluded = <String>{};
  RemovalPlan._(this.mod, this.worldId);

  static RemovalPlan inspect(Layout layout, Mod mod) {
    if (!mod.canUninstall) throw Problem(tr('无法卸载该来源的模组。'));
    final embedded = mod.source == Source.world;
    final id = embedded
        ? p.basename(p.dirname(p.dirname(mod.main.path!)))
        : null;
    final plan = RemovalPlan._(mod, id);
    final root = _root(layout, mod.source, id);
    for (final part in mod.parts) {
      if (part.path == null ||
          !p.equals(p.dirname(part.path!), p.join(root, part.kind.folder))) {
        throw Problem(tr('模组目录不匹配，请刷新。'));
      }
      checkUnder(root, part.path!);
    }
    for (final w in embedded ? [World.read(root)] : layout.listWorlds()) {
      if (embedded) plan.worldName = w.name;
      if (w.error != null) throw Problem(tr("无法核对「{0}」的配置，请先检查存档。", [w.name]));
      if (!mod.used(w.config)) {
        final versions = {
          for (final x in mod.parts)
            for (final r in w.config[x.kind])
              if (r.id == x.id) 'v${r.version}',
        };
        if (versions.isNotEmpty) {
          plan.retained.add(
            tr("「{0}」启用的是 {1}，将保留该版本的启用记录。", [w.name, versions.join("、")]),
          );
        }
        continue;
      }
      if (!embedded) {
        final lib = layout.scan(w, allCopies: true);
        final active = mod.parts.where((x) => w.config[x.kind].any(x.matches));
        final own = active.where(
          (x) => lib.packs.any(
            (y) =>
                y.source == Source.world && y.kind == x.kind && y.key == x.key,
          ),
        );
        if (own.isNotEmpty && own.length == active.length) {
          plan._excluded.add(w.path);
          continue;
        }
      }
      final groups = Mods(layout.scan(w), include: [w.config]);
      final next = groups.disable(w.config, mod);
      final also = groups
          .ordered(w.config)
          .where(
            (m) =>
                !m.used(next) &&
                !m.parts.any((x) => mod.parts.any((y) => x.key == y.key)),
          )
          .map((m) => m.name);
      plan.changes[w] = next;
      plan.details.add(
        '• ${w.name}${also.isEmpty ? "" : tr("（同时停用依赖它的 {0}，保留文件）", [also.join("、")])}',
      );
    }
    return plan;
  }

  String get _stamp => pretty.convert(
    [
      worldId,
      worldName,
      ...details,
      ...retained,
      for (final w in changes.keys)
        [w.path, w.name, w.config.toJson(), changes[w]!.toJson()],
    ]..sort((a, b) => a.toString().compareTo(b.toString())),
  );
  void commit(Layout layout, Preferences prefs) {
    requireClosed();
    final fresh = inspect(layout, mod);
    if (fresh._stamp != _stamp) throw Problem(tr('世界启用情况已变化，请刷新后重新确认。'));
    TrashItem._moveGroup(
      layout,
      prefs,
      mod,
      fresh.changes,
      worldId: worldId,
      excluded: fresh._excluded,
    );
  }
}

class TrashItem {
  final String folder;
  final List<String> origins;
  final List<Pack> parts;
  final String? worldId;
  TrashItem(this.folder, this.origins, this.parts, [this.worldId]);
  Mod get mod => Mod(parts);
  Pack get pack => mod.main;
  static List<TrashItem> list(
    Layout layout,
    Preferences prefs, {
    List<LocalizedText>? warnings,
  }) {
    final items = <TrashItem>[];
    final root = prefs.trashRoot(layout);
    for (final d in dirs(root)) {
      try {
        checkUnder(root, d.path);
        final infoPath = p.join(d.path, 'info.json');
        if (!File(infoPath).existsSync()) continue;
        checkUnder(root, infoPath);
        final info = readObject(infoPath);
        final worldId = info['worldId'] == null
            ? null
            : _origin(info['worldId']);
        if (worldId != null && info['account'] != layout.key) continue;
        final records = info['parts'] as List? ?? [info];
        final parts = <Pack>[];
        final origins = <String>[];
        for (int i = 0; i < records.length; i++) {
          final record = records[i];
          final payload = p.join(d.path, i == 0 ? 'pack' : 'pack$i');
          if (!Directory(payload).existsSync()) continue;
          checkUnder(root, payload);
          if ((record['source'] == 'world') != (worldId != null)) {
            throw Problem.localized('世界内模组来源无效。');
          }
          final src = worldId != null
              ? Source.world
              : record['source'] == 'market'
              ? Source.market
              : Source.local;
          final pack = Pack.read(payload, null, src);
          if (pack.id != record['id'] ||
              (record['version'] != null &&
                  record['version'] != pack.version)) {
            throw Problem.localized('回收站清单与文件不一致。');
          }
          parts.add(pack);
          origins.add(_origin(record['origin']));
        }
        if (parts.isEmpty) continue;
        if (parts.length != records.length ||
            parts.map((x) => x.key).toSet().length != parts.length) {
          warnings?.add(const LocalizedText('有一套回收站文件不完整，已跳过。'));
          continue;
        }
        items.add(TrashItem(d.path, origins, parts, worldId));
      } catch (e) {
        if (warnings == null) rethrow;
        warnings.add(LocalizedText("已跳过无法读取的回收站记录。{0}", [scanError(e)]));
      }
    }
    return items..sort((a, b) => b.folder.compareTo(a.folder));
  }

  // 移动前检查整套文件及其他账号的使用情况。任何步骤失败都会把已移动的包移回。
  static void removeGroup(
    Layout layout,
    Preferences prefs,
    Mod mod, {
    World? world,
    StackSet? after,
  }) {
    requireClosed();
    if (!mod.canRemove || mod.parts.isEmpty) {
      throw Problem(tr('此模组由世界模板或开发目录管理，不能直接删除。'));
    }
    if ((world == null) != (after == null)) throw Problem(tr('缺少世界配置。'));
    _moveGroup(layout, prefs, mod, world == null ? {} : {world: after!});
  }

  static void _moveGroup(
    Layout layout,
    Preferences prefs,
    Mod mod,
    Map<World, StackSet> changes, {
    String? worldId,
    Set<String> excluded = const {},
  }) {
    final root = _root(layout, mod.source, worldId);
    final moves = <String, String>{};
    final folder = p.join(prefs.trashRoot(layout), unique());
    final parts = <Json>[];
    for (final pack in mod.parts) {
      final path = pack.path;
      if (path == null ||
          !p.equals(p.dirname(path), p.join(root, pack.kind.folder))) {
        throw Problem(tr('模组位置不匹配。'));
      }
      checkUnder(root, path);
      final disk = Pack.read(path, pack.kind, pack.source);
      if ((!disk.removable && worldId == null) || disk.key != pack.key) {
        throw Problem(tr('模组文件已更改，请刷新。'));
      }
      if (changes.values.any((after) => after[pack.kind].any(pack.matches))) {
        throw Problem(tr('仍在使用该模组。'));
      }
      final used = worldId != null
          ? <String>[]
          : layout.usedBy(
              pack,
              excluded: {...excluded, for (final w in changes.keys) w.path},
            );
      if (used.isNotEmpty) {
        throw Problem(
          tr("下列世界或全局资源仍在使用此模组：{0}。\n请先在相应位置停用并应用。", [used.toSet().join('、')]),
        );
      }
      moves[path] = p.join(
        folder,
        parts.isEmpty ? 'pack' : 'pack${parts.length}',
      );
      parts.add({
        'id': pack.id,
        'origin': p.basename(path),
        'version': pack.version,
        'source': pack.source.name,
      });
    }
    if (moves.length != mod.parts.length) throw Problem(tr('模组目录冲突。'));
    checkUnder(prefs.trashRoot(layout), folder);
    saveJson(p.join(folder, 'info.json'), {
      'parts': parts,
      if (worldId != null) ...{'worldId': worldId, 'account': layout.key},
    });
    _moveAll(
      moves,
      finish: () {
        final applied = <World>[];
        try {
          for (final entry in changes.entries) {
            prefs.apply(layout, entry.key, entry.value);
            applied.add(entry.key);
          }
        } catch (_) {
          var failed = false;
          for (final w in applied.reversed) {
            for (final k in Kind.values) {
              final bytes = w.raw[k];
              if (bytes == null) continue;
              try {
                atomicWrite(p.join(w.path, k.file), bytes);
              } catch (_) {
                failed = true;
              }
            }
          }
          if (failed) throw Problem(tr('部分世界未能回滚，请从配置备份恢复。'));
          rethrow;
        }
      },
    );
  }

  static void remove(Layout layout, Preferences prefs, Pack pack) {
    final group = Mods(layout.scan(null)).of(pack);
    removeGroup(layout, prefs, group);
  }

  // 仅对本管理器生成的单条回收站记录开放永久清理。
  void purge(Layout layout, Preferences prefs) {
    final root = p.normalize(p.absolute(prefs.trashRoot(layout)));
    final target = p.normalize(p.absolute(folder));
    if (!p.equals(p.dirname(target), root) ||
        !RegExp(r'^\d+-\d+$').hasMatch(p.basename(target))) {
      throw Problem(tr('无效的回收站记录。'));
    }
    checkUnder(root, target);
    final current = TrashItem.list(
      layout,
      prefs,
    ).where((x) => p.equals(x.folder, folder)).firstOrNull;
    if (current == null || current.mod.key != mod.key) {
      throw Problem(tr('回收站记录已变化。'));
    }
    final allowed = {
      p.join(target, 'info.json'),
      for (final part in parts) p.absolute(part.path!),
    };
    final dir = Directory(target);
    if (dir
            .listSync(followLinks: false)
            .any((x) => !allowed.contains(x.path)) ||
        dir
            .listSync(recursive: true, followLinks: false)
            .any((x) => x is Link)) {
      throw Problem(tr('存在其他文件或链接，未执行永久清理。'));
    }
    dir.deleteSync(recursive: true);
  }

  void restore(Layout layout, Preferences prefs) {
    requireClosed();
    final moves = <String, String>{};
    final current = TrashItem.list(
      layout,
      prefs,
      warnings: [],
    ).where((item) => p.equals(item.folder, folder)).firstOrNull;
    if (current == null ||
        current.worldId != worldId ||
        current.parts.length != parts.length ||
        origins.length != parts.length) {
      throw Problem(tr('回收站内容已变化，请刷新。'));
    }
    for (var i = 0; i < parts.length; i++) {
      if (current.parts[i].key != parts[i].key ||
          current.parts[i].path != parts[i].path ||
          current.parts[i].source != parts[i].source ||
          current.origins[i] != origins[i]) {
        throw Problem(tr('回收站内容已变化，请刷新。'));
      }
    }
    final installed = worldId == null
        ? layout.scan(null).packs
        : layout
              .scan(
                World.read(_root(layout, Source.world, worldId)),
                allCopies: true,
              )
              .packs;
    for (int i = 0; i < parts.length; i++) {
      final item = parts[i];
      final root = _root(layout, item.source, worldId);
      checkUnder(prefs.trashRoot(layout), item.path!);
      if (Pack.read(item.path!, item.kind, item.source).key != item.key) {
        throw Problem(tr('回收站内容已变化，请重新打开。'));
      }
      final path = p.join(root, item.kind.folder, _origin(origins[i]));
      checkUnder(root, path);
      if (installed.any(
        (x) =>
            x.id == item.id &&
            (worldId == null
                ? x.source.origin != null
                : x.source == Source.world),
      )) {
        throw Problem(tr('已存在相同 UUID 的包，未覆盖。'));
      }
      moves[item.path!] = path;
    }
    _moveAll(moves);
  }
}
