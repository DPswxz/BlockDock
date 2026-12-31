part of 'storage.dart';

// 导入工具有时会在模板或其资源包外多套一层目录。只进入唯一的子目录，
// 遇到清单、存档或分叉即停，避免遍历地形库或把多个相邻包拼成一个。
String templateManifestFolder(String path) {
  for (var depth = 0; depth < 4; depth++) {
    noLink(path);
    if (FileSystemEntity.typeSync(
              p.join(path, 'manifest.json'),
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound ||
        File(p.join(path, 'level.dat')).existsSync()) {
      break;
    }
    final children = dirs(path);
    if (children.length != 1 || p.basename(children.single.path) == 'db') break;
    path = children.single.path;
  }
  return path;
}

Map<String, String> _dependencyVersions(Json manifest) {
  final versions = <String, String>{};
  final conflicts = <String>{};
  if (manifest['dependencies'] case final List entries) {
    for (final dep in entries.whereType<Json>()) {
      if (dep['uuid'] == null || dep.containsKey('module_name')) continue;
      try {
        final id = parseId(dep['uuid']);
        final version = versionParts(dep['version']).join('.');
        if (versions.putIfAbsent(id, () => version) != version) {
          conflicts.add(id);
        }
      } on Problem {
        continue;
      }
    }
  }
  // 保留冲突标记，禁止历史名称把冲突条目重新判为已匹配。
  for (final id in conflicts) {
    versions[id] = '';
  }
  return versions;
}

// 读模板引用不要求 level.dat。已确定模板身份时允许单独读取完整的一侧。
// 新建世界的严格校验仍在 world_writer 中进行。
class _TemplateDefaults {
  final packs = StackSet();
  final declaredKinds = <Kind>{};
  bool complete = true;

  _TemplateDefaults.read(String path) {
    for (final k in Kind.values) {
      try {
        final file = p.join(path, k.file);
        checkUnder(path, file);
        if (!File(file).existsSync()) {
          final folder = p.join(path, k.folder);
          noLink(folder);
          if (dirs(folder).isNotEmpty) complete = false;
          continue;
        }
        final config = StackSet.parse({
          for (final kind in Kind.values)
            kind.code: kind == k
                ? decodeText(readSmall(file), lenient: true)
                : [],
        });
        declaredKinds.add(k);
        packs[k].addAll(config[k]);
      } catch (_) {
        complete = false;
      }
    }
  }

  bool uniquelyIdentifies(StackSet active) =>
      complete &&
      packs.length > 0 &&
      Kind.values.every(
        (k) =>
            packs[k].every((r) => active.find(k, r.id)?.version == r.version),
      );
}

// 只读识别与文件可用性分开。只有一个确定匹配的模板能提供实际文件。
// 其他版本即使仍包含同一个包，也只能为原有引用提供名称和图标。
class TemplateMatch {
  final World _world;
  final WorldTemplate? _exact, _embedded;
  final List<WorldTemplate> _otherVersions;
  TemplateMatch._(
    this._world,
    this._exact,
    this._embedded,
    this._otherVersions,
  );

  factory TemplateMatch.find(
    Layout layout,
    World world,
    List<LocalizedText> warnings,
  ) {
    final meta = world.metadata;
    var id = meta.templateId;
    var version = meta.templateVersion;
    WorldTemplate? embedded;
    final file = p.join(world.path, 'manifest.json');
    if (File(file).existsSync()) {
      try {
        checkUnder(world.path, file);
        final manifest = readObject(file, lenient: true);
        final header = manifest['header'] as Json;
        final rootId = parseId(header['uuid']);
        final hasWorldModule =
            manifest['modules'] is List &&
            (manifest['modules'] as List).whereType<Json>().any(
              (module) => module['type'] == 'world_template',
            );
        if ((id == null || id == rootId) &&
            (hasWorldModule || !manifest.containsKey('modules'))) {
          id = rootId;
          if (header['version'] != null) {
            final rootVersion = versionParts(header['version']).join('.');
            version ??= rootVersion;
            if (version == rootVersion && hasWorldModule) {
              embedded = WorldTemplate._read(
                world.path,
                packsOnly: true,
                fromSave: true,
              );
            }
          }
        }
      } catch (_) {
        if (meta.templateId == null) {
          warnings.add(const LocalizedText('无法读取世界模板的包清单'));
        }
      }
    }
    if (id == null && (!meta.fromTemplate || world.config.length == 0)) {
      return TemplateMatch._(world, null, null, const []);
    }
    final candidates = <WorldTemplate>[], otherVersions = <WorldTemplate>[];
    for (final t in WorldTemplate._scan(
      layout,
      strict: false,
      packsOnly: true,
    )) {
      if (id != null && id != t.id) continue;
      if (version == null || version == t.version) {
        candidates.add(t);
      } else if (id != null) {
        otherVersions.add(t);
      }
    }
    final exact = id != null && candidates.length == 1
        ? candidates.single
        : candidates
              .where((t) => t._defaults.uniquelyIdentifies(world.config))
              .singleOrNull;
    return TemplateMatch._(world, exact, embedded, otherVersions);
  }

  Iterable<Pack> files(List<LocalizedText> warnings) =>
      _exact?.packs(warnings) ?? const <Pack>[];

  // 对相同模板 ID 的其他版本，只取类型、UUID、版本都与存档完全一致的包。
  Map<(Kind, String), Pack> _previousMetadata() {
    final result = <(Kind, String), Pack>{};
    for (final t in _otherVersions) {
      for (final x in t.packs([])) {
        if (x.globalOnly ||
            _world.config.find(x.kind, x.id)?.version != x.version) {
          continue;
        }
        final key = (x.kind, x.key);
        result.putIfAbsent(key, () => x);
      }
    }
    return result;
  }

  // null 表示没有声明，false 表示与清单冲突，不得回退到名称匹配。
  bool? _declares(Kind kind, Ref ref) {
    final defaults = _exact?._defaults.packs;
    if (defaults != null && defaults.all.any((r) => r.id == ref.id)) {
      return defaults.find(kind, ref.id)?.version == ref.version;
    }
    // 清单依赖没有类型。只有存档内该 UUID 唯一时，才采用启用列表的类型。
    if (_world.config.all.where((r) => r.id == ref.id).length != 1) {
      return false;
    }
    final declared = {
      ?_exact?._dependencies[ref.id],
      ?_embedded?._dependencies[ref.id],
    };
    return declared.isEmpty ? null : declared.singleOrNull == ref.version;
  }

  String? _icon() {
    for (final f in [
      if (_exact != null) p.join(_exact.path, 'pack_icon.png'),
      p.join(_world.path, 'pack_icon.png'),
      p.join(_world.path, 'world_icon.jpeg'),
    ]) {
      try {
        if (FileSystemEntity.typeSync(f, followLinks: false) ==
                FileSystemEntityType.file &&
            File(f).lengthSync() < 12 * 1024 * 1024) {
          return f;
        }
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }

  // 仅当显式清单没有覆盖这一类包时，才根据当前存档的历史补充。
  Iterable<Pack> references(
    List<PackHistory> history,
    Set<(Kind, String)> installed,
  ) sync* {
    final meta = _world.metadata;
    if (_exact == null &&
        _embedded == null &&
        meta.templateId == null &&
        !meta.fromTemplate) {
      return;
    }
    final template = _exact ?? _embedded;
    late final previous = _previousMetadata();
    late final cover = _icon();
    late final records = _TemplateHistory(_world, history, installed);
    for (final k in Kind.values) {
      for (final ref in _world.config[k]) {
        final key = (k, '${ref.id}@${ref.version}');
        if (installed.contains(key)) continue;
        final declared = _declares(k, ref);
        if (declared == false) continue;
        final prior = previous[key];
        if (declared == null && prior == null) {
          if (_exact?._defaults.declaredKinds.contains(k) == true ||
              !records.associated(k, ref)) {
            continue;
          }
        }
        var title = records.name(k, ref);
        if (prior != null) title = prior.nameText.withFallback(title);
        if (title.original.isEmpty &&
            title.translations.isEmpty &&
            template != null) {
          title = PackText(template._title, template.localizedNames);
        }
        yield Pack(
          id: ref.id,
          kind: k,
          version: ref.version,
          name: title.original,
          localizedNames: title.translations,
          source: Source.templateRef,
          protected: true,
          icon: prior?.icon ?? cover,
        );
      }
    }
  }
}

class _TemplateHistory {
  final World world;
  final _records = <(Kind, String), List<PackHistory>>{};
  final _paired = <(Kind, String)>{};

  _TemplateHistory(
    this.world,
    List<PackHistory> history,
    Set<(Kind, String)> installed,
  ) {
    final meta = world.metadata;
    final groups = <String, Set<(Kind, String)>>{};
    for (final entry in history) {
      final key = (entry.kind, entry.id);
      (_records[key] ??= []).add(entry);
      final active = world.config.find(entry.kind, entry.id);
      // 有些固定地图所有组件共用旧历史版本，实际随模板整套升级。
      // 需要同组跨类型的、不可单独重下的在用记录，排除独立文件和普通世界。
      if (!meta.fromTemplate ||
          meta.templateId == null ||
          entry.redownloadable != false ||
          active == null ||
          entry.version == null ||
          entry.version == active.version ||
          active.version != meta.templateVersion ||
          installed.contains((entry.kind, '${entry.id}@${active.version}'))) {
        continue;
      }
      (groups[entry.version!] ??= {}).add(key);
    }
    for (final group in groups.values) {
      if (group.map((e) => e.$1).toSet().length == Kind.values.length &&
          group.map((e) => e.$2).toSet().length == group.length) {
        _paired.addAll(group);
      }
    }
  }

  // 玩家可随时修改 levelname.txt。仅用模板静态译名，允许角色标记位于名称两端。
  late final _titles =
      (readPackTexts(world.path, {
                'pack.name',
              }, allLocales: true)['pack.name'] ??
              const <String, String>{})
          .values
          .where((s) => s.isNotEmpty && s != 'pack.name')
          .map(
            (s) => RegExp(
              r'(?:^|[\s_:/()\[\]–—|-])' +
                  RegExp.escape(s) +
                  r'(?:$|[\s_:/()\[\]–—|-])',
              caseSensitive: false,
            ),
          )
          .toList();

  PackText name(Kind kind, Ref ref) {
    var text = const PackText('');
    for (final entry in _records[(kind, ref.id)] ?? const <PackHistory>[]) {
      text = entry.version == ref.version
          ? entry.name.withFallback(text)
          : text.withFallback(entry.name);
    }
    return text;
  }

  bool associated(Kind kind, Ref ref) {
    final key = (kind, ref.id);
    final rows = _records[key];
    if (rows == null) return false;
    final title = name(kind, ref);
    final names = [
      title.original,
      ...title.translations.values,
    ].where((s) => s.isNotEmpty);
    if (names.isEmpty) return false;
    if (_paired.contains(key)) return true;
    final sameVersion = world.metadata.templateVersion == ref.version;
    final role = kind == Kind.resource
        ? RegExp(r'\b(?:rp|resource pack)\b|资源包|リソースパック', caseSensitive: false)
        : RegExp(
            r'\b(?:bp|behaviou?r pack)\b|行为包|ビヘイビアーパック',
            caseSensitive: false,
          );
    return names.any(
      (s) =>
          _titles.any((t) => t.hasMatch(s)) &&
          (sameVersion ||
              (role.hasMatch(s) && rows.any((r) => r.version == ref.version))),
    );
  }
}
