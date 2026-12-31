import 'i18n.dart';

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

typedef Json = Map<String, dynamic>;
const pretty = JsonEncoder.withIndent('  ');

class Problem implements Exception {
  final Object _message;
  Problem(String message) : _message = message;
  Problem.localized(String key, [List<Object?> args = const []])
    : _message = LocalizedText(key, args);
  String get message => _message.toString();
  @override
  String toString() => message;
}

// 系统和 JSON 错误保留原始诊断，避免把异常对象携带的整份文件传回前台。
Object scanError(Object error) =>
    error is Problem ? error._message : error.toString();

enum Kind {
  behavior('行为包', 'behavior'),
  resource('资源包', 'resource');

  const Kind(this._label, this.code);
  String get label => tr(_label);
  LocalizedText get labelText => LocalizedText(_label);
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
  templateRef('模板引用'),
  unknown('未找到');

  const Source(this._label);
  String get label => tr(_label);
  final String _label;

  // 仅标识独立安装目录。世界内副本的界面分组由 Mod 根据整套文件判断。
  ModOrigin? get origin => switch (this) {
    Source.local || Source.development => ModOrigin.thirdParty,
    Source.market => ModOrigin.marketplace,
    Source.world ||
    Source.template ||
    Source.templateRef ||
    Source.unknown => null,
  };

  String get badgeLabel => switch (this) {
    Source.local => ModOrigin.thirdParty.label,
    Source.development => tr('外部  开发'),
    _ => label,
  };
}

final _uuid = RegExp(
  r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
);
String parseId(dynamic value) {
  final id = value.toString().toLowerCase();
  if (!_uuid.hasMatch(id)) throw Problem.localized("无效的包 UUID：{0}", [value]);
  return id;
}

String versionText(dynamic v) => v is List ? v.join('.') : v.toString();

List<int> versionParts(dynamic v) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:[-+][0-9A-Za-z.+-]+)?$')
      .firstMatch(versionText(v));
  if (m == null) throw Problem.localized("包版本格式有误：{0}", [v]);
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
  // 旧测试版曾附加免伤脚本。保留原存档的真实列表，禁止预设把它带到其他世界。
  StackSet forPreset() {
    final result = copy();
    result[Kind.behavior].removeWhere(
      (r) => r.id == '5e788d31-f29d-4937-bc49-523a0a037ea3',
    );
    return result;
  }

  bool same(StackSet other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());
  factory StackSet.parse(Json map) {
    final s = StackSet();
    for (final k in Kind.values) {
      final rows = map[k.code];
      if (rows is! List) {
        throw Problem.localized("{0}配置不是列表，已停止读取", [k.labelText]);
      }
      final seen = <String>{};
      for (final x in rows) {
        final ref = Ref(x as Json);
        if (!seen.add(ref.id)) {
          throw Problem.localized("{0}有重复引用：{1}，已停止读取", [k.labelText, ref.id]);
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

// 扫描可能在后台 isolate 中完成。保留原文和各语言译名，展示时再决定语言。
class PackText {
  final String original;
  final Map<String, String> translations;
  const PackText(this.original, [this.translations = const {}]);

  String get value => localizedName(translations, original);

  // 复核安装前后文件时，语言切换和文件枚举顺序都不应影响比对。
  Object toJson() {
    if (translations.isEmpty) return original;
    final locales = translations.keys.toList()..sort();
    return <String, String>{
      if (original.isNotEmpty) 'NEUTRAL': original,
      for (final locale in locales) locale: translations[locale]!,
    };
  }

  factory PackText.fromJson(Object? names) {
    if (names is String) return PackText(plain(names));
    final translations = <String, String>{};
    if (names is Map) {
      for (final entry in names.entries) {
        if (entry.value is! String) continue;
        final value = plain(entry.value);
        if (value.isNotEmpty) translations[entry.key.toString()] = value;
      }
    }
    return PackText('', translations);
  }

  PackText withFallback(PackText other) => PackText(
    original.isEmpty ? other.original : original,
    {...other.translations, ...translations},
  );
}

// 只提取清单引用的字段。不同语言可能各自缺少标题、说明或某个配置名。
Map<String, Map<String, String>> readPackTexts(
  String path,
  Set<String> keys, {
  bool allLocales = false,
}) {
  final result = <String, Map<String, String>>{};
  final dir = Directory(p.join(path, 'texts'));
  if (FileSystemEntity.typeSync(dir.path, followLinks: false) !=
      FileSystemEntityType.directory) {
    return result;
  }
  final localeFile = RegExp(
    allLocales
        ? r'^[a-z]{2,3}(?:[-_][a-z0-9]+)*\.lang$'
        : r'^(zh|en|ja)(?:[-_][a-z0-9]+)*\.lang$',
    caseSensitive: false,
  );
  try {
    for (final file in dir.listSync(followLinks: false).whereType<File>()) {
      if (!localeFile.hasMatch(p.basename(file.path))) continue;
      final locale = p.basenameWithoutExtension(file.path);
      try {
        if (file.lengthSync() > 4 * 1024 * 1024) continue;
        final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
        for (final line in const LineSplitter().convert(text)) {
          final eq = line.indexOf('=');
          if (eq <= 0 || line.startsWith('#')) continue;
          final key = line.substring(0, eq).trim();
          if (!keys.contains(key)) continue;
          final value = plain(
            line.substring(eq + 1).split('\t#').first.split('##').first,
          );
          if (value.isNotEmpty) (result[key] ??= {})[locale] = value;
        }
      } on FileSystemException {
        // 一个语言文件不可读时继续使用其它语言。
      }
    }
  } on FileSystemException {
    // 语言目录不可读时仍可按清单加载。
  }
  return result;
}

class Pack {
  final String id, version;
  final PackText nameText, _description;
  final Map<String, PackText> _subpacks;
  final Kind kind;
  final Source source;
  final String? path, icon;
  final Map<String, String> dependencies;
  final bool globalOnly, protected;
  Pack({
    required String name,
    Map<String, String> localizedNames = const {},
    required this.id,
    required this.version,
    required this.kind,
    required this.source,
    this.path,
    String description = '',
    Map<String, String> localizedDescriptions = const {},
    this.icon,
    this.dependencies = const {},
    Map<String, String> subpacks = const {},
    Map<String, Map<String, String>> localizedSubpacks = const {},
    this.globalOnly = false,
    this.protected = false,
  }) : nameText = PackText(name, localizedNames),
       _description = PackText(description, localizedDescriptions),
       _subpacks = {
         for (final sub in subpacks.entries)
           sub.key: PackText(sub.value, localizedSubpacks[sub.key] ?? const {}),
       };
  Map<String, String>? _displayNames;
  Map<String, String> get localizedNames =>
      _displayNames ?? nameText.translations;
  void useStoreTitles(Map<String, String>? titles) {
    _displayNames = withStoreTitles(nameText.translations, titles);
  }

  String get name {
    final value = localizedName(localizedNames, nameText.original);
    return value.isEmpty && source == Source.unknown
        ? tr("未知包  {0}", [id.substring(0, 8)])
        : value;
  }

  String get description => _description.value;
  Map<String, String> get subpacks => {
    for (final entry in _subpacks.entries) entry.key: entry.value.value,
  };
  String get key => '$id@$version';
  Ref get ref => Ref({'pack_id': id, 'version': versionParts(version)});
  bool get removable =>
      (source == Source.local && !protected) || source == Source.market;
  bool matches(Ref r) => r.id == id && r.version == version;
  bool get usableInNewWorld =>
      !globalOnly &&
      (source == Source.local ||
          source == Source.development ||
          source == Source.market);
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
        throw Problem.localized('该附件是皮肤包，请在基岩版中管理皮肤。');
      }
      if (types.contains('world_template')) {
        throw Problem.localized('该附件是世界模板，无法作为独立模组安装。');
      }
      throw Problem.localized('清单未标明独立的行为包或资源包，已停止安装。');
    }
    final k = b ? Kind.behavior : Kind.resource;
    if (expected != null && k != expected) {
      throw Problem.localized('模组类型与所在目录不一致');
    }
    final name = plain(h['name']?.toString() ?? '');
    final description = plain(h['description']?.toString() ?? '');
    final subpacks = <String, String>{
      for (final sub in (m['subpacks'] ?? []) as List)
        if (sub['folder_name'] is String)
          sub['folder_name']: plain(
            (sub['name'] ?? sub['folder_name']).toString(),
          ),
    };
    final texts = readPackTexts(path, {name, description, ...subpacks.values});
    // 已被语言文件引用的字段是翻译键，不能把键名显示给用户。
    String literal(String key) => texts.containsKey(key) ? '' : key;
    final icon = p.join(path, 'pack_icon.png');
    return Pack(
      name: !texts.containsKey(name) && (name.isEmpty || name == 'pack.name')
          ? p.basename(path)
          : literal(name),
      localizedNames: texts[name] ?? const {},
      id: id,
      version: version,
      kind: k,
      source: source,
      path: path,
      description: description == 'pack.description'
          ? ''
          : literal(description),
      localizedDescriptions: texts[description] ?? const {},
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
        for (final sub in subpacks.entries) sub.key: literal(sub.value),
      },
      localizedSubpacks: {
        for (final sub in subpacks.entries)
          if (texts.containsKey(sub.value)) sub.key: texts[sub.value]!,
      },
    );
  }
}

class Library {
  final List<Pack> packs;
  // 仅供当前世界展示，不能参与安装、依赖解析或新世界创建。
  final List<Pack> templateRefs;
  final Map<String, PackText> nameTexts;
  Map<String, String> get names => {
    for (final entry in nameTexts.entries) entry.key: entry.value.value,
  };
  final List<LocalizedText> warningTexts;
  List<String> get warnings => [
    for (final warning in warningTexts) warning.value,
  ];
  // 同版本的共享包会优先展示，仍需保留当前世界内的副本信息。
  final Set<String> embeddedKeys;
  Library(
    this.packs,
    Map<String, String> names,
    List<String> warnings, {
    this.embeddedKeys = const {},
    this.templateRefs = const [],
  }) : nameTexts = {for (final e in names.entries) e.key: PackText(e.value)},
       warningTexts = [
         for (final warning in warnings) LocalizedText('{0}', [warning]),
       ];
  Library.withNames(
    this.packs,
    this.nameTexts,
    this.warningTexts, {
    this.embeddedKeys = const {},
    this.templateRefs = const [],
  });
  Pack lookup(Kind k, Ref ref) =>
      packs.where((x) => x.kind == k && x.matches(ref)).firstOrNull ??
      templateRefs.where((x) => x.kind == k && x.matches(ref)).firstOrNull ??
      Pack(
        name: nameTexts[ref.id]?.original ?? '',
        localizedNames: nameTexts[ref.id]?.translations ?? const {},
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
      if (item.source == Source.unknown || item.source == Source.templateRef) {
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

  // 普通世界只接受独立包。选用模板时额外允许它明确声明的包。
  // 调用者必须把剔除清单交给用户确认，原预设始终不变。
  StackSet availableSubset(StackSet target, {StackSet? templateDefaults}) {
    final subset = target.copy();
    int size;
    do {
      size = subset.length;
      for (final k in Kind.values) {
        subset[k].removeWhere((r) {
          final x = lookup(k, r);
          final fromTemplate =
              x.source == Source.template &&
              !x.globalOnly &&
              templateDefaults?.find(k, r.id)?.version == r.version;
          if (!x.usableInNewWorld && !fromTemplate) return true;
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
        if (pack.source == Source.unknown ||
            pack.source == Source.templateRef) {
          if (original?.find(k, ref.id)?.version != ref.version) {
            result.add(tr("{0}  v{1}  缺少文件", [pack.name, ref.version]));
          }
          continue;
        }
        if (pack.globalOnly &&
            original?.find(k, ref.id)?.version != ref.version) {
          result.add(tr("{0} 只能在游戏的全局资源中启用。", [pack.name]));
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
  if (f.lengthSync() > limit) {
    throw Problem.localized("文件过大：{0}", [p.basename(file)]);
  }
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
