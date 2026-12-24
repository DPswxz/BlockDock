import 'i18n.dart';
import 'model.dart';

String sizeText(int? bytes) {
  if (bytes == null) return tr('未知');
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  double amount = bytes / 1024;
  int i = 0;
  while (amount >= 1024 && i < units.length - 1) {
    amount /= 1024;
    i++;
  }
  return '${amount.toStringAsFixed(amount < 10 ? 2 : 1)} ${units[i]}';
}

String cleanName(String name) {
  final clean = name
      .replaceFirst(
        RegExp(
          r'\s*(?:[-–·]\s*)?(?:\[(?:BP|RP)\]|（(?:资源包|行为包)）|\((?:BP|RP)\)|\b(?:BP|RP|Behavior Pack|Resource Pack))\s*$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  return clean.isEmpty ? name : clean;
}

String categoryTitle(String key) => categories.contains(key) ? tr(key) : key;
const categories = [
  '农业与食物',
  '建筑与家具',
  '工具与装备',
  '交通与机械',
  '界面与辅助',
  '材质与光影',
  '冒险与生存',
  '其他',
];
String suggestedCategory(String name) {
  final tests = <String>[
    r'farm|food|crop|农业|农场|作物|食物',
    r'furnit|decocraft|build|建筑|家具',
    r'weapon|tool|tinker|装备|武器|工具',
    r'vehicle|machine|交通|机械|汽车',
    r'jade|waila|what is that|辅助|界面|指南',
    r'vibrant|luminous|shader|actions & stuff|材质|光影|texture',
    r'better on bedrock|survival|adventure|生存|冒险',
  ];
  for (var i = 0; i < tests.length; i++) {
    if (RegExp(tests[i], caseSensitive: false).hasMatch(name)) {
      return categories[i];
    }
  }
  return categories.last;
}

class Mod {
  final List<Pack> parts;
  Mod(Iterable<Pack> values)
    : parts = values.toList()
        ..sort((a, b) => a.kind.index.compareTo(b.kind.index));
  Pack get main => parts.first;
  Pack? part(Kind k) => parts.where((x) => x.kind == k).firstOrNull;
  String get name => cleanName(main.name);
  String get key => parts.map((x) => x.key).join('/');
  String get id => main.id;
  Source get source => main.source;
  // 世界目录只说明存放位置。整套都在该存档内，且没有商城保护标记时，
  // 在本机列表按第三方展示。文件读写仍按原来的存档范围处理。
  ModOrigin? get origin {
    if (source != Source.world) return source.origin;
    return parts.every(
          (p) => p.source == Source.world && p.path != null && !p.protected,
        )
        ? ModOrigin.thirdParty
        : null;
  }

  String get badgeLabel =>
      source == Source.world ? location : source.badgeLabel;
  String get location =>
      origin == null ? source.label : '${origin!.label} · ${source.label}';
  bool matchesSearch(String query, Map<String, String> custom) =>
      query.isEmpty ||
      parts.any(
        (x) =>
            '${x.name} ${x.id} ${x.version} $location $badgeLabel ${category(custom)} ${categoryTitle(category(custom))} $type'
                .toLowerCase()
                .contains(query),
      );
  bool get canUninstall =>
      canRemove ||
      (source == Source.world &&
          parts.every((x) => x.source == Source.world && x.path != null));
  bool get canRemove => parts.every((x) => x.removable && x.source == source);
  bool get pair => parts.length == 2;
  String get type => pair ? tr('双包') : main.kind.label;
  String category(Map<String, String> custom) =>
      custom[id] ?? suggestedCategory(name);
  bool hidden(Set<String> hiddenIds) =>
      parts.any((x) => hiddenIds.contains(x.id));
  bool contains(Pack other) =>
      parts.any((x) => x.key == other.key && x.kind == other.kind);
  bool active(StackSet s) => parts.every((x) => s[x.kind].any(x.matches));
  bool used(StackSet s) => parts.any((x) => s[x.kind].any(x.matches));
  int? bytes(Map<String, int?> sizes) {
    if (parts.any((x) => sizes[x.path] == null)) return null;
    return parts.fold<int>(0, (v, x) => v + sizes[x.path]!);
  }
}

// 只有 UUID 和版本都匹配才自动联动。优先互相声明的组合，跳过公共依赖的歧义。
class Mods {
  final Library library;
  final List<Mod> list = [];
  final Map<String, Mod> _byKey = {};
  Mods(this.library, {Iterable<StackSet> include = const []}) {
    final all = {for (final x in library.packs) x.key: x};
    for (final config in include) {
      for (final k in Kind.values) {
        for (final ref in config[k]) {
          all.putIfAbsent(
            '${ref.id}@${ref.version}',
            () => library.lookup(k, ref),
          );
        }
      }
    }
    final links = <String, Set<String>>{}, mutual = <String, Set<String>>{};
    void edge(Map<String, Set<String>> m, Pack a, Pack b) {
      (m[a.key] ??= <String>{}).add(b.key);
      (m[b.key] ??= <String>{}).add(a.key);
    }

    for (final a in all.values) {
      for (final entry in a.dependencies.entries) {
        final b = all['${entry.key}@${entry.value}'];
        if (b == null || a.kind == b.kind || a.source != b.source) continue;
        edge(links, a, b);
        if (b.dependencies[a.id] == a.version) edge(mutual, a, b);
      }
    }
    for (final a in all.values) {
      if (_byKey.containsKey(a.key)) continue;
      final candidates = mutual[a.key] ?? links[a.key] ?? {};
      Pack? other;
      if (candidates.length == 1) {
        final b = all[candidates.single]!;
        final reverse = mutual[b.key] ?? links[b.key] ?? {};
        if (reverse.length == 1 &&
            reverse.single == a.key &&
            !_byKey.containsKey(b.key)) {
          other = b;
        }
      }
      final mod = Mod([a, ?other]);
      list.add(mod);
      for (final part in mod.parts) {
        _byKey[part.key] = mod;
      }
    }
  }
  Mod of(Pack p) => _byKey[p.key] ?? Mod([p]);
  Mod forRef(Kind k, Ref r) =>
      _byKey['${r.id}@${r.version}'] ?? of(library.lookup(k, r));

  // 老世界的两套顺序可能不同，展示以行为包为主，独立资源包尽量保留邻接位置。
  // 读取不改盘，也不隐式重排。用户拖动或明确对齐后才同时投影到两套列表。
  List<Mod> ordered(StackSet s) {
    final result = [for (final r in s[Kind.behavior]) forRef(Kind.behavior, r)];
    final resources = [
      for (final r in s[Kind.resource]) forRef(Kind.resource, r),
    ];
    final known = result.map((m) => m.key).toSet();
    int? anchor;
    for (final m in resources.reversed) {
      if (known.add(m.key)) {
        anchor ??= result.length;
        result.insert(anchor, m);
      } else {
        anchor = result.indexWhere((v) => v.key == m.key);
      }
    }
    return result;
  }

  void project(StackSet s, List<Mod> order) {
    for (final k in Kind.values) {
      final refs = [
        for (final m in order)
          for (final x in m.parts)
            if (x.kind == k) ...s[k].where(x.matches),
      ];
      if (refs.length != s[k].length) throw Problem(tr('载入顺序与当前世界不匹配。请刷新列表。'));
      s[k]
        ..clear()
        ..addAll(refs);
    }
  }

  bool diverged(StackSet s) {
    final copy = s.copy();
    project(copy, ordered(s));
    return !copy.same(s);
  }

  void reorder(StackSet s, int from, int to, Set<String> hidden) {
    final items = ordered(s);
    final indices = [
      for (int i = 0; i < items.length; i++)
        if (!items[i].hidden(hidden)) i,
    ];
    final shown = indices.map((i) => items[i]).toList();
    if (from == to ||
        from < 0 ||
        to < 0 ||
        from >= shown.length ||
        to >= shown.length) {
      return;
    }
    shown.insert(to, shown.removeAt(from));
    for (var i = 0; i < indices.length; i++) {
      items[indices[i]] = shown[i];
    }
    project(s, items);
  }

  StackSet enable(
    StackSet current,
    Iterable<Mod> selected, {
    StackSet? previous,
  }) {
    final next = current.copy();
    final wanted = <String, Pack>{};
    void add(Pack x) {
      final old = wanted[x.id];
      if (old != null) {
        if (old.version != x.version) throw Problem(tr('同一模组需要不同版本，请分别检查依赖。'));
        return;
      }
      wanted[x.id] = x;
      for (final companion in of(x).parts) {
        if (companion.id != x.id) add(companion);
      }
      for (final dep in library.toEnable(next, x)) {
        if (dep.id != x.id) add(dep);
      }
    }

    for (final group in selected) {
      for (final x in group.parts) {
        add(x);
      }
    }
    for (final x in wanted.values.toList().reversed) {
      final existing = current.find(x.kind, x.id);
      if (existing != null && !x.matches(existing)) {
        for (final part in forRef(x.kind, existing).parts) {
          next[part.kind].removeWhere(part.matches);
        }
      }
      final keep = existing != null && x.matches(existing)
          ? existing
          : previous?.find(x.kind, x.id);
      next[x.kind].removeWhere((r) => r.id == x.id);
      next[x.kind].insert(0, keep != null && x.matches(keep) ? keep : x.ref);
    }
    return next;
  }

  StackSet disable(StackSet current, Mod mod) {
    final next = current.copy();
    final removing = <String>{};
    void remove(Pack p) {
      if (!removing.add(p.key)) return;
      for (final companion in of(p).parts) {
        remove(companion);
      }
      if (current[p.kind].any(p.matches)) {
        for (final x in library.toDisable(current, p)) {
          remove(x);
        }
        next[p.kind].removeWhere(p.matches);
      }
    }

    for (final p in mod.parts) {
      remove(p);
    }
    return next;
  }
}
