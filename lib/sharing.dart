part of 'installer.dart';

bool _externalPack(Pack pack) =>
    (pack.source == Source.world || pack.source == Source.local) &&
    pack.path != null &&
    !pack.protected &&
    !pack.globalOnly;

bool canShareMod(Library library, Mod mod) =>
    mod.parts.every(_externalPack) &&
    mod.parts.any((pack) => library.embeddedKeys.contains(pack.key));

// 共享目录已有其中一包时，普通列表按来源拆行。转换时只补齐唯一且相互依赖的另一包。
Mod shareSelection(Library library, Mod mod) {
  if (mod.parts.length != 1) return mod;
  final x = mod.main;
  final matches = library.packs.where(
    (y) =>
        y.source != x.source &&
        y.kind != x.kind &&
        _externalPack(y) &&
        x.dependencies[y.id] == y.version &&
        y.dependencies[x.id] == x.version,
  );
  return matches.length == 1 ? Mod([x, matches.single]) : mod;
}

String shareLabel(Mod mod) =>
    mod.source == Source.local ? tr('合并世界副本') : tr('转为共享模组');

Problem _shareChanged() => Problem(tr('世界或模组文件已更改，请重新检查后确认。'));

typedef _Fingerprint = ({int bytes, String hash});

// 文件夹名和时间戳可以不同。逐项比较包内相对路径、空目录和文件内容。
Future<_Fingerprint> _fingerprint(String path) async {
  noLink(path);
  final entries = Directory(path).listSync(recursive: true, followLinks: false)
    ..sort((a, b) => a.path.compareTo(b.path));
  final records = <Object>[];
  var bytes = 0;
  for (final entry in entries) {
    final name = p.relative(entry.path, from: path);
    if (entry is Directory) {
      records.add([name]);
    } else if (entry is File) {
      final length = entry.lengthSync();
      final digest = length <= 1024 * 1024
          ? sha256.convert(entry.readAsBytesSync())
          : await sha256.bind(entry.openRead()).first;
      records.add([name, length, digest.toString()]);
      bytes += length;
    } else {
      throw Problem(tr('不支持链接目录或文件：{0}', [entry.path]));
    }
  }
  return (
    bytes: bytes,
    hash: sha256.convert(utf8.encode(jsonEncode(records))).toString(),
  );
}

class _SharePart {
  final Pack pack;
  final String target;
  final bool existing;
  final List<String> sources;
  final _Fingerprint fingerprint;
  _SharePart(
    this.pack,
    this.target,
    this.existing,
    this.sources,
    this.fingerprint,
  );

  int get duplicates => sources.length - (existing ? 0 : 1);
}

void _requireEmptyTarget(String path) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw Problem(tr('目标位置已变化，请重新检查。'));
  }
}

/// 只移动包文件夹。世界的配置、历史、子包选择和预设均按原 UUID/版本继续使用。
class SharePlan {
  final Mod mod;
  final List<_SharePart> _parts;
  final List<World> worlds;
  SharePlan._(this.mod, this._parts, this.worlds);

  int get savedBytes =>
      _parts.fold(0, (sum, x) => sum + x.duplicates * x.fingerprint.bytes);
  int get bytes => _parts.fold(0, (sum, x) => sum + x.fingerprint.bytes);
  String get _stamp => jsonEncode([
    for (final x in _parts)
      [
        x.pack.key,
        x.pack.kind.name,
        x.target,
        x.existing,
        x.sources,
        x.fingerprint.hash,
      ],
    for (final w in worlds) [w.path, w.name, w.config.toJson()],
  ]);

  static Future<SharePlan> inspect(Layout layout, Mod mod) async {
    if (mod.parts.isEmpty || !mod.parts.every(_externalPack)) {
      throw _shareChanged();
    }
    final ids = mod.parts.map((x) => x.id).toSet();
    final shared = layout.scan(null, allCopies: true);
    final copies = shared.packs.where((x) => ids.contains(x.id)).toList();
    final worlds = <World>[];

    // 只在用户发起转换时查找当前账号的其余副本，不增加日常刷新开销。
    void collect(String base, String root, Source source) {
      for (final kind in Kind.values) {
        final folder = p.join(root, kind.folder);
        checkUnder(base, folder);
        for (final dir in dirs(folder)) {
          final path = source == Source.template
              ? templateManifestFolder(dir.path)
              : dir.path;
          final manifest = p.join(path, 'manifest.json');
          if (!File(manifest).existsSync()) continue;
          checkUnder(base, manifest);
          String id;
          try {
            id = parseId(readObject(manifest, lenient: true)['header']['uuid']);
          } catch (_) {
            // 无法识别的目录不移动、不覆盖。
            continue;
          }
          if (!ids.contains(id)) continue;
          if (source == Source.template) {
            throw Problem(tr('世界模板包含同 ID 的包，无法共享。'));
          }
          copies.add(Pack.read(dir.path, kind, source));
        }
      }
    }

    for (final (root, templates) in layout.templateFolders) {
      checkUnder(root, templates);
      for (final d in dirs(templates)) {
        collect(root, templateManifestFolder(d.path), Source.template);
      }
    }
    checkUnder(layout.account, layout.worlds);
    for (final world in layout.listWorlds()) {
      final before = copies.length;
      collect(layout.account, world.path, Source.world);
      if (copies.length == before) continue;
      if (world.error != null) throw Problem(world.error!);
      worlds.add(world);
    }
    if (worlds.isEmpty) throw _shareChanged();
    worlds.sort((a, b) => a.path.compareTo(b.path));
    if (copies.any((x) => !_externalPack(x))) {
      throw Problem(tr('检测到市场、开发或受保护的同 ID 包，无法共享。'));
    }
    final result = <_SharePart>[];
    final selected = <Pack>[];
    for (final part in mod.parts) {
      final matches = copies.where((x) => x.id == part.id).toList()
        ..sort((a, b) => a.path!.compareTo(b.path!));
      final original = matches
          .where(
            (x) => x.source == part.source && p.equals(x.path!, part.path!),
          )
          .firstOrNull;
      if (original == null) throw _shareChanged();
      selected.add(original);
      final local = matches.where((x) => x.source == Source.local).toList();
      if (local.length > 1 ||
          matches.any((x) => x.key != part.key || x.kind != part.kind)) {
        throw Problem(tr('「{0}」存在版本、类型冲突或多个共享副本，已停止转换。', [part.name]));
      }
      final target =
          local.firstOrNull?.path ??
          _destination(layout.shared, part.id, part.kind, Source.local);
      checkUnder(layout.shared, target);
      if (local.isEmpty) _requireEmptyTarget(target);
      final sources = <String>[];
      _Fingerprint? fingerprint;
      for (final x in matches) {
        final path = x.path!;
        if (x.source == Source.world) {
          checkUnder(layout.account, path);
          sources.add(path);
        }
        final actual = await _fingerprint(path);
        if (fingerprint != null && fingerprint != actual) {
          throw Problem(tr('「{0}」的同版本副本内容不同，已停止转换，所有文件均保留。', [part.name]));
        }
        fingerprint = actual;
      }
      result.add(
        _SharePart(original, target, local.isNotEmpty, sources, fingerprint!),
      );
    }

    // 在没有世界内文件的情况下也必须能解析整套依赖。
    final available = Library([...selected, ...shared.packs], shared.names, []);
    for (final pack in selected) {
      available.toEnable(StackSet(), pack);
    }
    return SharePlan._(Mod(selected), result, worlds);
  }

  /// 返回未能清理的暂存目录。共享文件核验通过前不删除任何副本。
  Future<String?> commit(Layout layout) async {
    requireClosed();
    final fresh = await inspect(layout, mod);
    if (fresh._stamp != _stamp) throw _shareChanged();
    requireClosed();
    final stage = p.join(layout.shared, '.blockdock-share-${unique()}');
    checkUnder(layout.shared, stage);
    _requireEmptyTarget(stage);
    final moved = <String, String>{};
    final staged = <String, _Fingerprint>{};
    try {
      for (final x in fresh._parts) {
        for (final (index, path) in x.sources.indexed) {
          final duplicate = x.existing || index > 0;
          final dest = duplicate
              ? p.join(stage, staged.length.toString())
              : x.target;
          checkUnder(layout.account, path);
          checkUnder(layout.shared, dest);
          _requireEmptyTarget(dest);
          Directory(dest).parent.createSync(recursive: true);
          Directory(path).renameSync(dest);
          moved[path] = dest;
          if (duplicate) staged[dest] = x.fingerprint;
        }
      }
      for (final x in fresh._parts) {
        checkUnder(layout.shared, x.target);
        final installed = Pack.read(x.target, x.pack.kind, Source.local);
        if (!_externalPack(installed) ||
            installed.key != x.pack.key ||
            await _fingerprint(x.target) != x.fingerprint) {
          throw _shareChanged();
        }
      }
      for (final entry in staged.entries) {
        if (await _fingerprint(entry.key) != entry.value) throw _shareChanged();
      }
      requireClosed();
    } catch (_) {
      final retained = <String>[];
      for (final entry in moved.entries.toList().reversed) {
        try {
          checkUnder(layout.account, entry.key);
          checkUnder(layout.shared, entry.value);
          _requireEmptyTarget(entry.key);
          Directory(entry.value).renameSync(entry.key);
        } catch (_) {
          retained.add(entry.value);
        }
      }
      if (retained.isNotEmpty) {
        throw Problem(tr('转换中断，以下文件夹未能移回，请保留并检查。\n{0}', [retained.join('\n')]));
      }
      if (Directory(stage).existsSync()) Directory(stage).deleteSync();
      rethrow;
    }

    if (staged.isNotEmpty) {
      try {
        for (final path in staged.keys) {
          checkUnder(layout.shared, path);
          Directory(path).deleteSync(recursive: true);
        }
        Directory(stage).deleteSync();
      } catch (_) {
        return stage;
      }
    }
    return null;
  }
}
