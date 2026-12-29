import 'i18n.dart';

import 'dart:io';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'model.dart';
import 'game_process.dart';
export 'game_process.dart' show gameRunning;

String unique() =>
    '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
List<Directory> dirs(String dir) => Directory(dir).existsSync()
    ? Directory(dir)
          .listSync(followLinks: false)
          .whereType<Directory>()
          .toList()
    : [];
void noLink(String path) {
  if (FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.link) {
    throw Problem(tr("不支持链接目录或文件：{0}", [path]));
  }
}

void checkUnder(String base, String path) {
  if (!p.isWithin(base, path)) throw Problem(tr('目录不在指定范围内。'));
  noLink(base);
  var parent = path;
  while (!p.equals(parent, base)) {
    noLink(parent);
    parent = p.dirname(parent);
  }
}

void atomicWrite(String path, List<int> bytes) {
  noLink(path);
  final f = File('$path.${unique()}.tmp');
  f.parent.createSync(recursive: true);
  try {
    f.writeAsBytesSync(bytes, flush: true);
    f.renameSync(path);
  } finally {
    if (f.existsSync()) f.deleteSync();
  }
}

void saveJson(String path, Object data) =>
    atomicWrite(path, utf8.encode(pretty.convert(data)));

void requireClosed() {
  if (gameRunning()) throw Problem(tr('请先保存并退出基岩版游戏或服务端，再修改游戏文件。当前的调整会保留。'));
}

class WorldTemplate {
  final String id, version, path;
  WorldTemplate(this.id, this.version, this.path);
  static WorldTemplate read(String path) {
    final manifest = readObject(p.join(path, 'manifest.json'), lenient: true);
    final header = manifest['header'] as Json;
    if (!(manifest['modules'] as List).any(
          (m) => m['type'] == 'world_template',
        ) ||
        !File(p.join(path, 'level.dat')).existsSync() ||
        File(p.join(path, 'level.dat')).lengthSync() == 0) {
      throw Problem(tr('模板缺少世界模块或 level.dat，未安装。'));
    }
    return WorldTemplate(
      parseId(header['uuid']),
      versionParts(header['version']).join('.'),
      path,
    );
  }

  static List<WorldTemplate> scan(Layout layout, {bool strict = false}) {
    final root = layout.store;
    if (root == null) return [];
    final dir = p.join(root, 'world_templates');
    checkUnder(root, dir);
    final result = <WorldTemplate>[];
    for (final d in dirs(dir)) {
      try {
        checkUnder(root, p.join(d.path, 'manifest.json'));
        checkUnder(root, p.join(d.path, 'level.dat'));
        result.add(read(d.path));
      } catch (_) {
        if (strict) throw Problem(tr('本机有世界模板无法读取，已停止安装以免重复。'));
      }
    }
    return result;
  }
}

// 商城安装条件独立判断，避免世界或回收站的读权限影响商城可用性。
bool storeReadable(String? store) {
  if (store == null || !Directory(store).existsSync()) return false;
  try {
    for (final folder in [
      ...Kind.values.map((k) => k.folder),
      'world_templates',
    ]) {
      checkUnder(store, p.join(store, folder));
    }
    return true;
  } on FileSystemException {
    return false;
  } on Problem {
    return false;
  }
}

// 只读目录项和清单的元数据。普通进入不递归枚举材质、脚本和世界存档。
typedef StoreStamp = Map<String, (int, int)>;
StoreStamp? libraryStamp(Layout layout, String? activeWorld, String trash) {
  final stamp = <String, (int, int)>{};
  void mark(String path) {
    noLink(path);
    final stat = FileStat.statSync(path);
    if (stat.type != FileSystemEntityType.notFound) {
      stamp[path] = (stat.modified.microsecondsSinceEpoch, stat.size);
    }
  }

  void pack(String path) {
    mark(path);
    mark(p.join(path, 'manifest.json'));
  }

  void folders(String root, {bool development = false}) {
    for (final k in Kind.values) {
      final base = p.join(
        root,
        development ? 'development_${k.folder}' : k.folder,
      );
      noLink(base);
      for (final child in dirs(base)) {
        pack(child.path);
      }
    }
  }

  try {
    if (!Directory(layout.account).existsSync()) return null;
    folders(layout.shared);
    folders(layout.shared, development: true);
    final store = layout.store;
    if (store != null && Directory(store).existsSync()) {
      noLink(store);
      // 顶层目录可含商城的其它缓存，不把这些文件的变化计入模组变更。
      stamp[store] = (0, 0);
      folders(store);
      final base = p.join(store, 'world_templates');
      noLink(base);
      for (final dir in dirs(base)) {
        pack(dir.path);
        mark(p.join(dir.path, 'level.dat'));
        folders(dir.path);
      }
    }
    noLink(layout.worlds);
    for (final dir in dirs(layout.worlds)) {
      final path = dir.path;
      mark(p.join(path, 'level.dat'));
      mark(p.join(path, 'levelname.txt'));
      for (final k in Kind.values) {
        mark(p.join(path, k.file));
        if (path == activeWorld) {
          mark(p.join(path, 'world_${k.code}_pack_history.json'));
        }
      }
      if (path == activeWorld) {
        mark(p.join(path, 'manifest.json'));
        folders(path);
      }
    }
    noLink(trash);
    for (final dir in dirs(trash)) {
      mark(p.join(dir.path, 'info.json'));
      for (final child in dirs(dir.path)) {
        pack(child.path);
      }
    }
    return stamp;
  } on FileSystemException {
    return null;
  } on Problem {
    return null;
  }
}

class Layout {
  final String account, shared, _title;
  String get title => tr(_title);
  final String? store, users;
  Layout(this.account, this.shared, this._title, {this.store, this.users});
  String get worlds => p.join(account, 'minecraftWorlds');
  String get accountName => p.basename(p.dirname(p.dirname(account)));
  String get key => sha256
      .convert(utf8.encode(account.toLowerCase()))
      .toString()
      .substring(0, 16);
  static List<Layout> detect({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    final result = <Layout>[];
    for (final prev in [false, true]) {
      final label = prev ? '预览版' : '正式版';
      final base = p.join(
        env['APPDATA']!,
        'Minecraft Bedrock${prev ? ' Preview' : ''}',
      );
      final users = p.join(base, 'Users');
      final shared = p.join(users, 'Shared', 'games', 'com.mojang');
      final modern = <Layout>[];
      for (final d in dirs(users)) {
        if (p.equals(d.path, p.join(users, 'Shared'))) continue;
        final account = p.join(d.path, 'games', 'com.mojang');
        if (!Directory(account).existsSync()) continue;
        modern.add(
          Layout(
            account,
            shared,
            label,
            store: p.join(base, 'premium_cache'),
            users: users,
          ),
        );
      }
      modern.sort(
        (a, b) => b.listWorlds().length.compareTo(a.listWorlds().length),
      );
      result.addAll(modern);
      final legacy = p.join(
        env['LOCALAPPDATA']!,
        'Packages',
        prev
            ? 'Microsoft.MinecraftWindowsBeta_8wekyb3d8bbwe'
            : 'Microsoft.MinecraftUWP_8wekyb3d8bbwe',
        'LocalState',
        'games',
        'com.mojang',
      );
      if (Directory(legacy).existsSync() &&
          (modern.isEmpty ||
              dirs(p.join(legacy, 'minecraftWorlds')).isNotEmpty)) {
        result.add(Layout(legacy, legacy, '$label · UWP'));
      }
    }
    return result;
  }

  static Layout custom(String input) {
    var root = p.normalize(p.absolute(input));
    if (p.basename(root).toLowerCase() == 'minecraftworlds') {
      root = p.dirname(root);
    }
    if (!Directory(root).existsSync() ||
        ![
          'minecraftWorlds',
          'behavior_packs',
          'resource_packs',
          'minecraftpe',
        ].any((s) => Directory(p.join(root, s)).existsSync())) {
      throw Problem(tr('请选择包含 minecraftWorlds 或模组文件夹的 com.mojang 目录。'));
    }
    final users = p.dirname(p.dirname(p.dirname(root)));
    if (p.basename(users).toLowerCase() == 'users' &&
        p.basename(root).toLowerCase() == 'com.mojang') {
      if (p.basename(p.dirname(p.dirname(root))).toLowerCase() == 'shared') {
        throw Problem(tr('请选数字账号下的 com.mojang，程序会自动关联 Shared。'));
      }
      return Layout(
        root,
        p.join(users, 'Shared', 'games', 'com.mojang'),
        '自定义账号',
        users: users,
        store: p.join(p.dirname(users), 'premium_cache'),
      );
    }
    return Layout(root, root, '自定义');
  }

  List<World> listWorlds() {
    final result = [
      for (final d in dirs(worlds))
        if (File(p.join(d.path, 'level.dat')).existsSync()) World.read(d.path),
    ];
    result.sort((a, b) => b.modified.compareTo(a.modified));
    return result;
  }

  // 检查同一共享目录下所有账号，避免移走其他世界仍在引用的包。
  List<String> usedBy(
    Pack pack, {
    String? exceptWorld,
    Set<String> excluded = const {},
  }) {
    final roots = {
      account,
      shared,
      if (users != null)
        for (final d in dirs(users!)) p.join(d.path, 'games', 'com.mojang'),
    };
    final matches = <String>[];
    for (final root in roots) {
      bool contains(String file) {
        if (!File(file).existsSync()) return false;
        final list = jsonDecode(readSmall(file)) as List;
        return list.any(
          (r) =>
              parseId(r['pack_id']) == pack.id &&
              (r['version'] == null ||
                  versionParts(r['version']).join('.') == pack.version),
        );
      }

      if (pack.kind == Kind.resource &&
          contains(p.join(root, 'minecraftpe', 'global_resource_packs.json'))) {
        matches.add(tr('全局资源'));
      }
      for (final d in dirs(p.join(root, 'minecraftWorlds'))) {
        if (excluded.contains(d.path) ||
            exceptWorld != null && p.equals(d.path, exceptWorld)) {
          continue;
        }
        if (contains(p.join(d.path, pack.kind.file))) {
          matches.add(World.read(d.path).name);
        }
      }
    }
    return matches;
  }

  Library scan(
    World? world, {
    bool includeStore = true,
    bool allCopies = false,
  }) {
    final packs = <String, Pack>{};
    final warnings = <String>[];
    final names = <String, String>{};
    final embedded = <String, String>{};
    final blocked = <String>{};
    // 扫描本机已下载的商店包，模板只在匹配的世界显示。
    for (final k in Kind.values) {
      if (world != null) {
        final history = p.join(world.path, 'world_${k.code}_pack_history.json');
        if (File(history).existsSync()) {
          try {
            for (final x in readObject(history)['packs']) {
              final id = parseId(x['uuid']);
              final name = x['name'];
              if (name is Map) {
                names[id] = plain(
                  (name['zh_CN'] ?? name['en_US'] ?? name.values.first)
                      .toString(),
                );
              }
            }
          } catch (_) {
            warnings.add(tr("无法读取{0}历史名称", [k.label]));
          }
        }
      }
      void scanDir(String dir, Source src) {
        for (final packDir in dirs(dir)) {
          try {
            if (!File(p.join(packDir.path, 'manifest.json')).existsSync()) {
              continue;
            }
            final pack = Pack.read(packDir.path, k, src);
            if (pack.protected ||
                pack.globalOnly ||
                (src != Source.world && src != Source.local)) {
              blocked.add(pack.id);
            } else if (src == Source.world) {
              embedded[pack.key] = pack.id;
            }
            names.putIfAbsent(pack.id, () => pack.name);
            packs.putIfAbsent(allCopies ? packDir.path : pack.key, () => pack);
          } catch (e) {
            warnings.add('${p.basename(packDir.path)} · $e');
          }
        }
      }

      scanDir(p.join(shared, k.folder), Source.local);
      scanDir(p.join(shared, 'development_${k.folder}'), Source.development);
      if (world != null) scanDir(p.join(world.path, k.folder), Source.world);
      if (store != null && includeStore) {
        scanDir(p.join(store!, k.folder), Source.market);
        if (world != null &&
            File(p.join(world.path, 'manifest.json')).existsSync()) {
          try {
            final id = parseId(
              readObject(p.join(world.path, 'manifest.json'))['header']['uuid'],
            );
            for (final t in dirs(p.join(store!, 'world_templates'))) {
              if (!File(p.join(t.path, 'manifest.json')).existsSync()) continue;
              if (readObject(
                    p.join(t.path, 'manifest.json'),
                  )['header']['uuid'].toString().toLowerCase() ==
                  id) {
                scanDir(p.join(t.path, k.folder), Source.template);
              }
            }
          } catch (_) {
            warnings.add(tr('无法读取世界模板的包清单'));
          }
        }
      }
    }
    final list = packs.values.toList()
      ..sort((a, b) {
        final bySource = a.source.index.compareTo(b.source.index);
        if (bySource != 0) return bySource;
        final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return byName != 0 ? byName : a.kind.index.compareTo(b.kind.index);
      });
    embedded.removeWhere((_, id) => blocked.contains(id));
    return Library(list, names, warnings, embeddedKeys: embedded.keys.toSet());
  }
}

class World {
  final String path, name;
  final DateTime modified;
  final StackSet config;
  final Map<Kind, List<int>?> raw;
  final String? error;
  World(this.path, this.name, this.modified, this.config, this.raw, this.error);
  String get id => p.basename(path);
  String? get icon {
    final f = File(p.join(path, 'world_icon.jpeg'));
    return f.existsSync() ? f.path : null;
  }

  factory World.read(String path) {
    final level = File(p.join(path, 'level.dat'));
    var name = p.basename(path);
    try {
      final text = plain(readSmall(p.join(path, 'levelname.txt'), limit: 4096));
      if (text.isNotEmpty) name = text;
    } catch (_) {}
    final raw = <Kind, List<int>?>{};
    final map = <String, dynamic>{};
    StackSet config = StackSet();
    String? error;
    try {
      if (!level.existsSync()) throw Problem(tr('缺少 level.dat'));
      for (final k in Kind.values) {
        final file = File(p.join(path, k.file));
        noLink(file.path);
        if (file.existsSync() && file.lengthSync() > 8 * 1024 * 1024) {
          throw Problem(tr('配置文件过大'));
        }
        final bytes = raw[k] = file.existsSync()
            ? file.readAsBytesSync()
            : null;
        map[k.code] = bytes == null ? [] : jsonDecode(utf8.decode(bytes));
      }
      config = StackSet.parse(map);
    } catch (e) {
      error = tr("无法读取世界配置，已保护原文件。\n{0}", [e]);
    }
    return World(
      path,
      name,
      level.existsSync()
          ? level.lastModifiedSync()
          : Directory(path).statSync().modified,
      config,
      raw,
      error,
    );
  }
}

class Preferences {
  final String home;
  final Map<String, StackSet> presets = {};
  final Set<String> hidden = {};
  final Map<String, String> categories = {};
  String? account, world;
  Preferences(this.home);
  String get file => p.join(home, 'settings-1.1.json');
  static String get defaultHome =>
      p.join(Platform.environment['LOCALAPPDATA']!, 'BlockDock');
  factory Preferences.load(String home) {
    final prefs = Preferences(home);
    final path = File(prefs.file).existsSync()
        ? prefs.file
        : p.join(home, 'settings.json');
    if (!File(path).existsSync()) return prefs;
    final data = readObject(path);
    prefs.categories.addAll(Map<String, String>.from(data['categories'] ?? {}));
    prefs.account = data['account'];
    prefs.world = data['world'];
    prefs.hidden.addAll((data['hidden'] as List).cast<String>());
    for (final entry in (data['presets'] as Json).entries) {
      prefs.presets[entry.key] = StackSet.parse(entry.value);
    }
    return prefs;
  }
  void save() => saveJson(file, {
    'account': account,
    'world': world,
    'hidden': hidden.toList(),
    'categories': categories,
    'presets': presets,
  });
  String backupRoot(Layout layout, World world) =>
      p.join(home, 'backups', layout.key, world.id);
  List<Directory> backups(Layout layout, World world) =>
      dirs(backupRoot(layout, world))
          .where((d) => File(p.join(d.path, 'before.json')).existsSync())
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path));
  String trashRoot(Layout layout) => p.join(
    p.equals(p.rootPrefix(home), p.rootPrefix(layout.shared))
        ? home
        : p.join(layout.shared, '.blockdock'),
    'trash',
    sha256
        .convert(utf8.encode(layout.shared.toLowerCase()))
        .toString()
        .substring(0, 16),
  );

  void apply(Layout layout, World world, StackSet next) {
    requireClosed();
    if (!p.equals(p.dirname(world.path), layout.worlds)) {
      throw Problem(tr('当前世界路径已更改。'));
    }
    checkUnder(layout.account, world.path);
    final disk = World.read(world.path);
    if (world.error != null || disk.error != null) {
      throw Problem(disk.error ?? world.error!);
    }
    if (!File(p.join(world.path, 'level.dat')).existsSync()) {
      throw Problem(tr('世界已移走，请刷新。'));
    }
    for (final k in Kind.values) {
      if (base64Encode(disk.raw[k] ?? []) != base64Encode(world.raw[k] ?? [])) {
        throw Problem(tr('游戏文件已在外部被修改。请先保存为预设，再刷新。'));
      }
    }
    if (next.same(world.config)) return;
    final dir = p.join(backupRoot(layout, world), unique());
    for (final k in Kind.values) {
      if (disk.raw[k] != null) atomicWrite(p.join(dir, k.file), disk.raw[k]!);
    }
    saveJson(p.join(dir, 'before.json'), disk.config);
    final changed = <Kind>[];
    try {
      for (final k in Kind.values) {
        if (jsonEncode(next.encode(k)) == jsonEncode(disk.config.encode(k))) {
          continue;
        }
        saveJson(p.join(world.path, k.file), next.encode(k));
        changed.add(k);
      }
      final readback = World.read(world.path);
      if (readback.error != null || !readback.config.same(next)) {
        throw Problem(tr('写入后校验失败。'));
      }
    } catch (e) {
      for (final k in changed.reversed) {
        final path = p.join(world.path, k.file);
        if (disk.raw[k] == null) {
          File(path).deleteSync();
        } else {
          atomicWrite(path, disk.raw[k]!);
        }
      }
      rethrow;
    }
  }
}
