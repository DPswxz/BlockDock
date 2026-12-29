import 'i18n.dart';

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

typedef Json = Map<String, dynamic>;
const pretty = JsonEncoder.withIndent('  ');

class Problem implements Exception {
  final String message;
  Problem(this.message);
  @override
  String toString() => message;
}

enum Kind {
  behavior('行为包', 'behavior'),
  resource('资源包', 'resource');

  const Kind(this._label, this.code);
  String get label => tr(_label);
  final String _label, code;
  String get folder => '${code}_packs';
  String get file => 'world_$folder.json';
}

// 来源按实际安装目录判断。同一 UUID 的导入副本仍属于外部。
enum ModOrigin {
  marketplace('市场'),
  thirdParty('外部');

  const ModOrigin(this._label);
  String get label => tr(_label);
  final String _label;
}

enum Source {
  local('共享'),
  development('开发'),
  world('世界内'),
  market('市场'),
  template('模板'),
  unknown('未找到');

  const Source(this._label);
  String get label => tr(_label);
  final String _label;

  // 仅标识独立安装目录。世界内副本的界面分组由 Mod 根据整套文件判断。
  ModOrigin? get origin => switch (this) {
    Source.local || Source.development => ModOrigin.thirdParty,
    Source.market => ModOrigin.marketplace,
    Source.world || Source.template || Source.unknown => null,
  };

  String get badgeLabel => switch (this) {
    Source.local => ModOrigin.thirdParty.label,
    Source.development => tr('外部 · 开发'),
    _ => label,
  };
}

final _uuid = RegExp(
  r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
);
String parseId(dynamic value) {
  final id = value.toString().toLowerCase();
  if (!_uuid.hasMatch(id)) throw Problem(tr("无效的包 UUID：{0}", [value]));
  return id;
}

String versionText(dynamic v) => v is List ? v.join('.') : v.toString();

List<int> versionParts(dynamic v) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:[-+][0-9A-Za-z.+-]+)?$')
      .firstMatch(versionText(v));
  if (m == null) throw Problem(tr("包版本格式有误：{0}", [v]));
  return [for (int i = 1; i <= 3; i++) int.parse(m[i]!)];
}

int comparePackVersions(String next, String current) {
  final a = versionParts(next), b = versionParts(current);
  for (var i = 0; i < 3; i++) {
    final x = a[i].compareTo(b[i]);
    if (x != 0) return x;
  }
  return 0;
}

String plain(String text) =>
    text.replaceAll(RegExp('§.'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

typedef PackComparison = ({
  String id,
  Kind? kind,
  String? local,
  String? remote,
});

class Ref {
  final Json data;
  final String id, version;
  Ref(this.data)
    : id = parseId(data['pack_id']),
      version = versionParts(data['version']).join('.');
  String? get sub => data['subpack']?.toString();
  Ref withSub(String? s) {
    final copy = {...data};
    if (s == null) {
      copy.remove('subpack');
    } else {
      copy['subpack'] = s;
    }
    return Ref(copy);
  }
}

class StackSet {
  final Map<Kind, List<Ref>> groups;
  StackSet() : groups = {for (final k in Kind.values) k: []};
  List<Ref> operator [](Kind k) => groups[k]!;
  Iterable<Ref> get all => groups.values.expand((x) => x);
  int get length => all.length;
  List<Json> encode(Kind k) => [for (final ref in this[k]) ref.data];
  Json toJson() => {for (final k in Kind.values) k.code: encode(k)};
  StackSet copy() => StackSet.parse(toJson());
  bool same(StackSet other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());
  factory StackSet.parse(Json map) {
    final s = StackSet();
    for (final k in Kind.values) {
      final rows = map[k.code];
      if (rows is! List) throw Problem(tr("{0}配置不是列表，已停止读取", [k.label]));
      final seen = <String>{};
      for (final x in rows) {
        final ref = Ref(x as Json);
        if (!seen.add(ref.id)) {
          throw Problem(tr("{0}有重复引用：{1}，已停止读取", [k.label, ref.id]));
        }
        s[k].add(ref);
      }
    }
    return s;
  }
  Ref? find(Kind k, String id) => this[k].where((v) => v.id == id).firstOrNull;
  void move(Kind k, int oldIndex, int newIndex) {
    final list = this[k];
    if (oldIndex != newIndex) list.insert(newIndex, list.removeAt(oldIndex));
  }
}

class Pack {
  final String name, id, version, description;
  final Kind kind;
  final Source source;
  final String? path, icon;
  final Map<String, String> dependencies, subpacks;
  final bool globalOnly, protected;
  Pack({
    required this.name,
    required this.id,
    required this.version,
    required this.kind,
    required this.source,
    this.path,
    this.description = '',
    this.icon,
    this.dependencies = const {},
    this.subpacks = const {},
    this.globalOnly = false,
    this.protected = false,
  });
  String get key => '$id@$version';
  Ref get ref => Ref({'pack_id': id, 'version': versionParts(version)});
  bool get removable =>
      (source == Source.local && !protected) || source == Source.market;
  bool matches(Ref r) => r.id == id && r.version == version;
  static Pack read(String path, Kind? expected, Source source) {
    final m = readObject(p.join(path, 'manifest.json'), lenient: true);
    final h = m['header'] as Json;
    final id = parseId(h['uuid']);
    final version = versionParts(h['version']).join('.');
    final types = (m['modules'] as List).map((t) => t['type']).toSet();
    final b = types.contains('script') || types.contains('data');
    final r = types.contains('resources');
    if (b == r || types.contains('world_template')) {
      if (types.contains('skin_pack') || types.contains('skinpack')) {
        throw Problem(tr('该附件是皮肤包，请在基岩版中管理皮肤。'));
      }
      if (types.contains('world_template')) {
        throw Problem(tr('该附件是世界模板，无法作为独立模组安装。'));
      }
      throw Problem(tr('清单未标明独立的行为包或资源包，已停止安装。'));
    }
    final k = b ? Kind.behavior : Kind.resource;
    if (expected != null && k != expected) throw Problem(tr('模组类型与所在目录不一致'));
    final texts = <String, String>{};
    for (final locale in ['en_US', 'zh_CN']) {
      final file = File(p.join(path, 'texts', '$locale.lang'));
      if (!file.existsSync() || file.lengthSync() > 4 * 1024 * 1024) continue;
      for (final line
          in utf8
              .decode(file.readAsBytesSync(), allowMalformed: true)
              .split('\n')) {
        final eq = line.indexOf('=');
        if (eq <= 0 || line.startsWith('#')) continue;
        final value = plain(
          line.substring(eq + 1).split('\t#').first.split('##').first,
        );
        if (value.isNotEmpty) texts[line.substring(0, eq).trim()] = value;
      }
    }
    String local(dynamic s) => plain(texts[s] ?? s?.toString() ?? '');
    var name = local(h['name']);
    if (name.isEmpty || name == 'pack.name') name = p.basename(path);
    final icon = p.join(path, 'pack_icon.png');
    return Pack(
      name: name,
      id: id,
      version: version,
      kind: k,
      source: source,
      path: path,
      description: local(h['description']),
      icon:
          File(icon).existsSync() && File(icon).lengthSync() < 12 * 1024 * 1024
          ? icon
          : null,
      globalOnly: h['pack_scope'] == 'global',
      protected:
          File(p.join(path, 'signatures.json')).existsSync() ||
          File(p.join(path, 'contents.json')).existsSync(),
      dependencies: {
        for (final d in (m['dependencies'] ?? []) as List)
          if (d['uuid'] != null)
            parseId(d['uuid']): versionParts(d['version']).join('.'),
      },
      subpacks: {
        for (final sub in (m['subpacks'] ?? []) as List)
          if (sub['folder_name'] is String)
            sub['folder_name']: local(sub['name'] ?? sub['folder_name']),
      },
    );
  }
}

class Library {
  final List<Pack> packs;
  final Map<String, String> names;
  final List<String> warnings;
  // 同版本的共享包会优先展示，仍需保留当前世界内的副本信息。
  final Set<String> embeddedKeys;
  Library(
    this.packs,
    this.names,
    this.warnings, {
    this.embeddedKeys = const {},
  });
  Pack lookup(Kind k, Ref ref) =>
      packs.where((x) => x.kind == k && x.matches(ref)).firstOrNull ??
      Pack(
        name: names[ref.id] ?? tr("未知包 · {0}", [ref.id.substring(0, 8)]),
        id: ref.id,
        version: ref.version,
        kind: k,
        source: Source.unknown,
      );

  // 依赖按 UUID 与精确版本配对，允许行为包和资源包互相依赖。
  List<Pack> toEnable(StackSet current, Pack pack) {
    final result = <String, Pack>{};
    void visit(Pack item) {
      if (result[item.id]?.version == item.version) return;
      if (result.containsKey(item.id)) throw Problem(tr('模组依赖了同一个包的不同版本。'));
      if (item.globalOnly) throw Problem(tr("{0} 只能在游戏的全局资源中启用。", [item.name]));
      if (item.source == Source.unknown) {
        throw Problem(tr("请先安装 {0}。", [item.name]));
      }
      result[item.id] = item;
      for (final d in item.dependencies.entries) {
        if (current.all.any((r) => r.id == d.key && r.version == d.value)) {
          continue;
        }
        final next = packs
            .where((x) => x.id == d.key && x.version == d.value)
            .firstOrNull;
        if (next == null) {
          throw Problem(
            tr("缺少 {0} 的依赖包\n{1}  v{2}\n请先安装匹配的版本。", [
              item.name,
              names[d.key] ?? d.key,
              d.value,
            ]),
          );
        }
        visit(next);
      }
    }

    visit(pack);
    return result.values.toList();
  }

  List<Pack> toDisable(StackSet current, Pack pack) {
    final result = <String, Pack>{pack.id: pack};
    bool more = true;
    while (more) {
      more = false;
      for (final k in Kind.values) {
        for (final ref in current[k]) {
          if (result.containsKey(ref.id)) continue;
          final x = lookup(k, ref);
          if (x.dependencies.keys.any(result.containsKey)) {
            result[x.id] = x;
            more = true;
          }
        }
      }
    }
    return result.values.toList();
  }

  // 在新世界中复用预设时，仅保留有独立文件且依赖完整的包。
  // 调用者必须把剔除清单交给用户确认，原预设始终不变。
  StackSet availableSubset(StackSet target) {
    final subset = target.copy();
    int size;
    do {
      size = subset.length;
      for (final k in Kind.values) {
        subset[k].removeWhere((r) {
          final x = lookup(k, r);
          if (x.source == Source.unknown || x.globalOnly) return true;
          return x.dependencies.entries.any(
            (dep) => !subset.all.any(
              (other) => other.id == dep.key && other.version == dep.value,
            ),
          );
        });
      }
    } while (size != subset.length);
    return subset;
  }

  List<String> issues(StackSet current, {StackSet? original}) {
    final result = <String>{};
    for (final k in Kind.values) {
      for (final ref in current[k]) {
        final pack = lookup(k, ref);
        if (pack.source == Source.unknown) {
          if (original?.find(k, ref.id)?.version != ref.version) {
            result.add(tr("{0}  v{1}  缺少文件", [pack.name, ref.version]));
          }
          continue;
        }
        for (final entry in pack.dependencies.entries) {
          if (!current.all.any(
            (r) => r.id == entry.key && r.version == entry.value,
          )) {
            result.add(
              tr("{0}  缺少依赖 {1}  v{2}", [
                pack.name,
                names[entry.key] ?? entry.key,
                entry.value,
              ]),
            );
          }
        }
      }
    }
    return result.toList();
  }
}

String readSmall(String file, {int limit = 8 * 1024 * 1024}) {
  final f = File(file);
  if (f.lengthSync() > limit) throw Problem(tr("文件过大：{0}", [p.basename(file)]));
  return f.readAsStringSync();
}

dynamic decodeText(String data, {bool lenient = false}) {
  try {
    return jsonDecode(data);
  } on FormatException {
    if (!lenient) rethrow;
    // 只处理字符串之外的注释和多余尾逗号。
    final tokens = RegExp(r'"(?:\\.|[^"\\])*"|//[^\r\n]*|/\*[\s\S]*?\*/');
    final clean = data.replaceAllMapped(
      tokens,
      (m) => m[0]!.startsWith('"') ? m[0]! : ' ',
    );
    return jsonDecode(
      clean.replaceAllMapped(
        RegExp(r'"(?:\\.|[^"\\])*"|,(?=\s*[}\]])'),
        (m) => m[0] == ',' ? '' : m[0]!,
      ),
    );
  }
}

Json readObject(String path, {bool lenient = false}) =>
    decodeText(readSmall(path), lenient: lenient) as Json;
