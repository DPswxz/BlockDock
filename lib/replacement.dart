part of 'installer.dart';

enum InstallMode { update, overwrite }

enum VersionChange { added, newer, same, older }

class InstallBatch with _InstallTargets {
  final Layout layout;
  final String root, stage;
  final List<Pack> incoming;
  final Map<World, StackSet> _worlds = {};
  final Set<String> affected = {};
  // 弹窗、按钮和提交校验使用相同的三段数字比较，不从商品名推断版本。
  VersionChange changeFor(Pack next) {
    final previous = old[next.id];
    if (previous == null) return VersionChange.added;
    return switch (comparePackVersions(next.version, previous.version)) {
      > 0 => VersionChange.newer,
      < 0 => VersionChange.older,
      _ => VersionChange.same,
    };
  }

  bool get downgrade =>
      incoming.any((p) => changeFor(p) == VersionChange.older);
  bool get canUpdate =>
      !downgrade && incoming.any((p) => changeFor(p) == VersionChange.newer);

  InstallBatch._(
    this.layout,
    this.root,
    this.stage,
    this.incoming,
    Library scanned,
  ) {
    _resolve(layout, root, scanned, [
      for (final p in incoming) (id: p.id, kind: p.kind, source: p.source),
    ]);
    if (!replacing) return;
    if (scanned.warnings.isNotEmpty) throw Problem(tr('部分本机包无法读取，请先核对扫描提示。'));
    final next = {for (final pack in incoming) pack.id: pack};
    for (final pack in incoming) {
      for (final dep in pack.dependencies.entries) {
        if (next.containsKey(dep.key) && next[dep.key]!.version != dep.value) {
          throw Problem(tr("「{0}」与配套包的版本不匹配。", [pack.name]));
        }
      }
    }
    for (final group in _groups.values.where((m) => m.pair)) {
      final a = next[group.main.id]!, b = next[group.parts.last.id]!;
      if (a.dependencies[b.id] != b.version &&
          b.dependencies[a.id] != a.version) {
        throw Problem(tr('新版没有声明原来的双包配对关系，已停止替换。'));
      }
    }
    for (final world in _affectedWorlds(layout)) {
      final config = world.config.copy();
      for (final k in Kind.values) {
        final rows = config[k];
        for (var i = 0; i < rows.length; i++) {
          final ref = rows[i];
          final current = old[ref.id];
          if (current == null || current.kind != k || !current.matches(ref)) {
            continue;
          }
          final changed = next[ref.id]!;
          if (ref.sub != null && !changed.subpacks.containsKey(ref.sub)) {
            throw Problem(tr("「{0}」使用的子包在新版中不存在，请先更改子包设置。", [world.name]));
          }
          if (current.version != changed.version) {
            rows[i] = Ref({
              ...ref.data,
              'version': versionParts(changed.version),
            });
          }
        }
      }
      affected.add(world.name);
      final before = layout.scan(world);
      final after = Library(
        [...before.packs.where((p) => !old.containsKey(p.id)), ...incoming],
        before.names,
        [],
      );
      final previous = before
          .issues(world.config, original: world.config)
          .toSet();
      final issues = after
          .issues(config, original: world.config)
          .where((msg) => !previous.contains(msg));
      if (issues.isNotEmpty) {
        throw Problem(
          tr("「{0}」更新后会缺少依赖，已停止替换。\n{1}", [world.name, issues.join("\n")]),
        );
      }
      _worlds[world] = config;
    }
  }

  String get _stamp => [
    for (final x in incoming)
      '${x.key}|${x.name}|${x.kind}|${x.source}|${_dest[x.id]}|${x.dependencies}|${x.subpacks}',
    _previous,
    for (final w in _worlds.keys)
      '${w.path}|${w.name}|${pretty.convert(w.config.toJson())}',
  ].join('\n');

  List<Pack> commit(Preferences? prefs, {InstallMode? mode}) {
    if (replacing && (prefs == null || mode == null)) {
      throw Problem(tr('已有同 ID 文件，请确认更新或覆盖安装。'));
    }
    if (mode == InstallMode.update && !canUpdate) {
      throw Problem(tr('没有可更新的更高版本。'));
    }
    requireClosed();
    checkUnder(root, stage);
    final reread = <Pack>[];
    for (final pack in incoming) {
      checkUnder(stage, pack.path!);
      final fresh = Pack.read(pack.path!, pack.kind, pack.source);
      if (fresh.key != pack.key || fresh.protected != pack.protected) {
        throw Problem(tr('待安装文件已变化，请重新选择。'));
      }
      reread.add(fresh);
    }
    final current = InstallBatch._(
      layout,
      root,
      stage,
      reread,
      layout.scan(null, allCopies: true),
    );
    if (current._stamp != _stamp) throw Problem(tr('世界或模组文件已更改，请重新检查后确认。'));
    return current._place(prefs);
  }

  List<Pack> _place(Preferences? prefs) {
    final moved = <String, String>{};
    final placed = <Pack>[];
    final applied = <World>[];
    final backupFolders = <String>[];
    try {
      requireClosed();
      for (final mod in _groups.values) {
        final trash = prefs!.trashRoot(layout);
        final folder = p.join(trash, unique());
        checkUnder(trash, folder);
        if (Directory(folder).existsSync()) throw Problem(tr('备份目录冲突，请重试。'));
        final records = <Json>[];
        for (final part in mod.parts) {
          records.add({
            'id': part.id,
            'origin': p.basename(part.path!),
            'version': part.version,
            'source': part.source.name,
          });
        }
        saveJson(p.join(folder, 'info.json'), {
          'parts': records,
          'replacement': true,
        });
        backupFolders.add(folder);
        for (var i = 0; i < mod.parts.length; i++) {
          final src = mod.parts[i].path!;
          final dest = p.join(folder, i == 0 ? 'pack' : 'pack$i');
          Directory(src).renameSync(dest);
          moved[src] = dest;
        }
      }
      for (final pack in incoming) {
        final dest = _dest[pack.id]!;
        checkUnder(root, dest);
        if (FileSystemEntity.typeSync(dest, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw Problem(tr('目标位置已变化，请重新检查。'));
        }
        Directory(dest).parent.createSync(recursive: true);
        Directory(pack.path!).renameSync(dest);
        placed.add(pack);
      }
      final installed = <Pack>[];
      for (final pack in placed) {
        final done = Pack.read(_dest[pack.id]!, pack.kind, pack.source);
        if (done.key != pack.key) throw Problem(tr('写入后核对包 ID 和版本失败。'));
        installed.add(done);
      }
      for (final change in _worlds.entries) {
        if (change.key.config.same(change.value)) continue;
        prefs!.apply(layout, change.key, change.value);
        applied.add(change.key);
      }
      return installed;
    } catch (error) {
      // 各项分别回滚，一处失败也要继续尝试恢复其余世界和模组。
      var failed = false;
      void undo(void Function() action) {
        try {
          action();
        } catch (_) {
          failed = true;
        }
      }

      for (final w in applied.reversed) {
        for (final k in Kind.values) {
          if (w.raw[k] != null) {
            undo(() => atomicWrite(p.join(w.path, k.file), w.raw[k]!));
          }
        }
      }
      for (final pack in placed.reversed) {
        undo(() => Directory(_dest[pack.id]!).renameSync(pack.path!));
      }
      for (final entry in moved.entries.toList().reversed) {
        undo(() {
          if (FileSystemEntity.typeSync(entry.key, followLinks: false) !=
              FileSystemEntityType.notFound) {
            throw Problem(tr('原位置被占用。'));
          }
          Directory(entry.value).renameSync(entry.key);
        });
      }
      if (failed) {
        throw Problem(
          tr("替换失败，部分文件无法自动恢复。请检查「备份与回收站」。\n{0}\n{1}", [
            backupFolders.join("\n"),
            error,
          ]),
        );
      }
      for (final dir in backupFolders) {
        try {
          File(p.join(dir, 'info.json')).deleteSync();
          Directory(dir).deleteSync();
        } on FileSystemException {
          /* 空记录不参与恢复 */
        }
      }
      rethrow;
    }
  }

  void dispose() {
    if (!p.equals(p.dirname(stage), root) ||
        !p.basename(stage).startsWith('.blockdock-')) {
      throw Problem(tr('无效的安装临时目录。'));
    }
    checkUnder(root, stage);
    if (Directory(stage).existsSync()) {
      Directory(stage).deleteSync(recursive: true);
    }
  }
}
