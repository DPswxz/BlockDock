part of 'installer.dart';

// 下载前和解包后共用相同的目标目录、版本来源、配套包和世界引用检查。
mixin _InstallTargets {
  final Map<String, Pack> old = {};
  final Map<String, Mod> _groups = {};
  final Map<String, String> _dest = {};
  late final String _previous;
  bool get replacing => old.isNotEmpty;

  void _resolve(
    Layout layout,
    String root,
    Library scanned,
    List<({String id, Kind? kind, Source source})> requested,
  ) {
    final ids = requested.map((x) => x.id).toSet();
    final mods = Mods(scanned);
    for (final pack in requested) {
      final matches = scanned.packs.where((x) => x.id == pack.id).toList();
      if (matches.length > 1) {
        throw Problem(tr("「{0}」有多份同 ID 的文件，请先核对本机目录。", [pack.id]));
      }
      final prev = matches.firstOrNull;
      if (prev != null) {
        if (!prev.removable || pack.kind != null && prev.kind != pack.kind) {
          throw Problem(
            tr("「{0}」位于{1}目录，类型不符或文件受保护，不能自动替换。", [
              prev.name,
              prev.source.label,
            ]),
          );
        }
        if (prev.source == Source.market && pack.source != Source.market) {
          throw Problem(
            tr("「{0}」是商城包。请从「我的库」使用官方文件更新，不能用第三方文件覆盖。", [prev.name]),
          );
        }
        final group = mods.of(prev);
        if (group.parts.any((part) => !ids.contains(part.id))) {
          throw Problem(tr("「{0}」需要配套更新，请同时选择行为包和资源包。", [group.name]));
        }
        _groups[group.key] = group;
        old[pack.id] = prev;
        checkUnder(
          prev.source == Source.market ? layout.store! : layout.shared,
          prev.path!,
        );
      }
      final kind = pack.kind ?? prev?.kind;
      if (kind == null) continue;
      final dest = prev != null && prev.source == pack.source
          ? prev.path!
          : _destination(root, pack.id, kind, pack.source);
      checkUnder(root, dest);
      if (_dest.containsValue(dest) ||
          (dest != prev?.path &&
              FileSystemEntity.typeSync(dest, followLinks: false) !=
                  FileSystemEntityType.notFound)) {
        throw Problem(tr('安装目录已被其他文件占用，请先检查本机文件。'));
      }
      _dest[pack.id] = dest;
    }
    final keys = old.keys.toList()..sort();
    _previous = pretty.convert([for (final id in keys) _localStamp(old[id]!)]);
  }

  List<Object?> _localStamp(Pack pack) {
    final stat = File(p.join(pack.path!, 'manifest.json')).statSync();
    return [
      pack.key,
      pack.kind.name,
      pack.name,
      pack.source.name,
      pack.path,
      pack.protected,
      stat.size,
      stat.modified.microsecondsSinceEpoch,
    ];
  }

  List<World> _affectedWorlds(Layout layout) {
    if (old.isEmpty) return [];
    final ownCounts = <String, int>{};
    final affected = <World>[];
    for (final world in layout.listWorlds()) {
      if (world.error != null) {
        throw Problem(tr("「{0}」的配置无法核对，未替换文件。", [world.name]));
      }
      var used = false;
      for (final pack in old.values) {
        if (!world.config[pack.kind].any(pack.matches)) continue;
        used = true;
        ownCounts[pack.id] = (ownCounts[pack.id] ?? 0) + 1;
      }
      if (used) affected.add(world);
    }
    for (final pack in old.values) {
      if (layout.usedBy(pack).length != (ownCounts[pack.id] ?? 0)) {
        throw Problem(
          tr("「{0}」也被其他游戏账号或全局资源使用。请先在那里停用，避免破坏其他配置。", [pack.name]),
        );
      }
    }
    return affected;
  }
}

String _worldStamp(Iterable<World> worlds) {
  final rows = [
    for (final world in worlds)
      pretty.convert([world.path, world.name, world.config.toJson()]),
  ]..sort();
  return pretty.convert(rows);
}

// 仅保存用户看到的包、版本、来源和受影响的配置，不持有临时链接或登录信息。
class CatalogPlan with _InstallTargets {
  final List<PackComparison> comparisons;
  final String root;
  late final List<String> affected;
  late final String _references;
  bool get converting => old.values.any((x) => x.source != Source.market);
  bool get downgrade => comparisons.any((x) => _delta(x) < 0);
  bool get unknown =>
      comparisons.any((x) => x.local != null && x.remote == null);
  bool get update =>
      !unknown && !downgrade && comparisons.any((x) => _delta(x) > 0);
  bool get adding => comparisons.any((x) => x.local == null);

  int _delta(PackComparison row) => row.local == null || row.remote == null
      ? 0
      : comparePackVersions(row.remote!, row.local!);

  bool template = false;
  CatalogPlan.world(Layout layout, List<PackComparison> rows)
    : root = layout.store ?? '',
      comparisons = List.unmodifiable(rows) {
    template = true;
    affected = [];
    _checkTemplate(layout);
  }
  String _checkTemplate(Layout layout) {
    requireClosed();
    if (root.isEmpty ||
        root != layout.store ||
        !Directory(root).existsSync() ||
        comparisons.length != 1 ||
        comparisons.single.remote == null) {
      throw Problem(tr('模板版本或商城目录无法核对。'));
    }
    final id = parseId(comparisons.single.id);
    final dest = p.join(root, 'world_templates', 'bd_$id');
    checkUnder(root, dest);
    if (WorldTemplate.scan(layout, strict: true).any((t) => t.id == id) ||
        FileSystemEntity.typeSync(dest, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw Problem(tr('本机已经有这份模板，请刷新后查看。'));
    }
    return dest;
  }

  void installWorld(Layout layout, List<String> files) {
    if (!template || files.length != 1) throw Problem(tr('需要一份独立世界模板。'));
    _checkTemplate(layout);
    final stage = Directory(root).createTempSync('.bd-template-');
    try {
      final unpack = _Import(stage, catalog: true);
      final base = unpack.folder();
      unpack.unzip(File(files.single), base);
      var source = base;
      for (
        var i = 0;
        i < 4 && !File(p.join(source.path, 'manifest.json')).existsSync();
        i++
      ) {
        final entries = source.listSync(followLinks: false);
        if (entries.length != 1 || entries.single is! Directory) break;
        source = entries.single as Directory;
      }
      final data = WorldTemplate.read(source.path);
      if (data.id != comparisons.single.id ||
          data.version != comparisons.single.remote) {
        throw Problem(tr('世界模板的 ID 或版本与商城资料不符，未安装。'));
      }
      final dest = _checkTemplate(layout);
      Directory(dest).parent.createSync(recursive: true);
      source.renameSync(dest);
    } on Problem {
      rethrow;
    } catch (_) {
      throw Problem(tr('无法读取或写入世界模板，原存档未改动。'));
    } finally {
      if (stage.existsSync()) stage.deleteSync(recursive: true);
    }
  }

  CatalogPlan(Layout layout, List<PackComparison> rows)
    : root = layout.store ?? '',
      comparisons = List.unmodifiable(rows) {
    requireClosed();
    if (root.isEmpty || !Directory(root).existsSync()) {
      throw Problem(tr('未找到基岩版商城目录，请先检查游戏目录。'));
    }
    noLink(root);
    final ids = rows.map((x) => parseId(x.id)).toSet();
    if (ids.isEmpty || ids.length != rows.length) {
      throw Problem(tr('包标识缺失或重复。'));
    }
    final scanned = layout.scan(null, allCopies: true);
    if (scanned.warnings.isNotEmpty) throw Problem(tr('有模组清单无法读取，请先检查读取提示。'));
    _resolve(layout, root, scanned, [
      for (final row in rows)
        (id: row.id, kind: row.kind, source: Source.market),
    ]);
    for (final row in rows) {
      if (old[row.id]?.version != row.local) {
        throw Problem(tr('本机模组与列表记录不一致，请刷新后再试。'));
      }
    }
    final worlds = _affectedWorlds(layout);
    affected = [for (final world in worlds) world.name];
    _references = _worldStamp(worlds);
  }

  void recheck(Layout layout) {
    if (template) {
      _checkTemplate(layout);
      return;
    }
    final now = CatalogPlan(layout, comparisons);
    _verifyTargets(now.root, now._previous, now._references);
  }

  void _verifyTargets(String path, String previous, String references) {
    if (root != path || previous != _previous || references != _references) {
      throw Problem(tr('本机模组或使用它的世界已发生变化，请刷新后重试。'));
    }
  }

  InstallMode? authorize(InstallBatch batch) {
    _verifyTargets(
      batch.root,
      batch._previous,
      _worldStamp(batch._worlds.keys),
    );
    final packs = {for (final pack in batch.incoming) pack.id: pack};
    if (packs.length != comparisons.length ||
        packs.length != batch.incoming.length) {
      throw Problem(tr('下载的包数量与确认时不一致，未安装。'));
    }
    for (final row in comparisons) {
      final pack = packs[row.id];
      if (pack == null ||
          pack.source != Source.market ||
          row.kind != null && pack.kind != row.kind) {
        throw Problem(tr('包 ID 或类型与确认时不一致，未安装。'));
      }
      if (row.remote != null && row.remote != pack.version) {
        throw Problem(
          tr("{0}的实际版本 v{1} 与商城标注的 v{2} 不一致，未安装。", [
            pack.kind.label,
            pack.version,
            row.remote,
          ]),
        );
      }
      if (row.remote == null && batch.changeFor(pack) == VersionChange.older) {
        throw Problem(tr('商城未提供版本，下载后发现会降级，已保留原文件。'));
      }
    }
    if (!replacing) return null;
    if (update && !batch.canUpdate) throw Problem(tr('下载内容与已确认的更新不符，未替换。'));
    return update ? InstallMode.update : InstallMode.overwrite;
  }
}

CatalogPlan inspectWorldPlan((Layout, List<PackComparison>) args) =>
    CatalogPlan.world(args.$1, args.$2);
void installWorldPlan((Layout, CatalogPlan, List<String>) args) =>
    args.$2.installWorld(args.$1, args.$3);
CatalogPlan inspectCatalogPlan((Layout, List<PackComparison>) args) =>
    CatalogPlan(args.$1, args.$2);
void recheckCatalogPlan((Layout, CatalogPlan) args) => args.$2.recheck(args.$1);
