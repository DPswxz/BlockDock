import 'dart:io';

import 'package:bedrock_manager/i18n.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/shelf.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/world_metadata.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, manifest, rp, third;

const _template = 'abcdefab-1111-2222-3333-444444444444';
const _version = [1, 0, 20];
const _entries = {
  Kind.resource: {rp: 'RP (world)'},
  Kind.behavior: {third: 'BP 2', bp: 'BP 1'},
};

Json _history(String id, String suffix) => {
  'uuid': id,
  'can_be_redownloaded': false,
  'name': {'en_US': 'Coral Isles - $suffix', 'zh_CN': '珊瑚岛 - $suffix'},
  'version': [1, 0, 0],
};

void main() {
  late Directory temp;
  late Layout layout;
  late String path;

  void writeLevel({bool fromTemplate = true}) {
    final level = NbtWriter()..tag(10, '');
    if (fromTemplate) {
      level
        ..flag('isFromWorldTemplate', true)
        ..string('worldTemplateUUID', _template)
        ..string('worldTemplateVersion', '1.0.20');
    }
    File(p.join(path, 'level.dat')).writeAsBytesSync(level.finish());
  }

  void history(Kind k, List<Json> entries) => saveJson(
    p.join(path, 'world_${k.code}_pack_history.json'),
    {'packs': entries},
  );

  setUp(() {
    temp = Directory.systemTemp.createTempSync('bd-template-ref-');
    layout = Layout(
      p.join(temp.path, 'account'),
      p.join(temp.path, 'shared'),
      '测试',
    );
    path = p.join(layout.worlds, 'renamed');
    Directory(p.join(path, 'texts')).createSync(recursive: true);
    writeLevel();
    File(p.join(path, 'levelname.txt')).writeAsStringSync('My Island');
    File(p.join(path, 'texts', 'en_US.lang'))
        .writeAsStringSync('pack.name=Coral Isles');
    File(p.join(path, 'world_icon.jpeg')).writeAsBytesSync([1, 2]);
    for (final k in Kind.values) {
      saveJson(p.join(path, k.file), [
        for (final id in _entries[k]!.keys)
          {'pack_id': id, 'version': _version},
      ]);
      history(k, [
        for (final e in _entries[k]!.entries) _history(e.key, e.value),
      ]);
    }
  });
  tearDown(() {
    appLanguage = 'zh';
    temp.deleteSync(recursive: true);
  });

  test('模板已移除，按当前版本展示一个资源包和两个行为包，旧历史不产生额外缺失项', () {
    final world = World.read(path);
    final lib = layout.scan(world);
    final mods = Mods(lib, include: [world.config]);
    expect(lib.packs, isEmpty);
    expect(mods.list, hasLength(3));
    for (final k in Kind.values) {
      final rows = mods.visibleOrder(world.config, k, {});
      expect(rows.map((r) => r.mod.id), orderedEquals(_entries[k]!.keys));
      for (final ref in world.config[k]) {
        final x = lib.lookup(k, ref);
        expect(x.source, Source.templateRef);
        expect(x.version, '1.0.20');
        expect(x.icon, p.join(path, 'world_icon.jpeg'));
        expect(x.path, isNull);
        expect(x.protected, isTrue);
        expect(x.removable, isFalse);
        appLanguage = 'zh';
        expect(x.name, '珊瑚岛 - ${_entries[k]![ref.id]}');
        appLanguage = 'en';
        expect(x.name, 'Coral Isles - ${_entries[k]![ref.id]}');
        expect(() => lib.toEnable(StackSet(), x), throwsA(isA<Problem>()));
      }
    }
    final stale = Ref({
      'pack_id': rp,
      'version': [1, 0, 0],
    });
    expect(lib.lookup(Kind.resource, stale).source, Source.unknown);
    expect(
      lib.lookup(Kind.behavior, world.config[Kind.resource].single).source,
      Source.unknown,
    );
    final original = world.config.copy();
    expect(lib.issues(world.config, original: original), isEmpty);
    expect(lib.issues(world.config), hasLength(3));
    expect(
      lib.availableSubset(world.config, templateDefaults: original).length,
      0,
    );
    expect(world.config.same(original), isTrue);
    final prefs = Preferences(p.join(temp.path, 'app'));
    expect(
      Shelf.scan(layout, prefs, [world], layout.scan(null)).missing,
      isEmpty,
    );
  });

  test('普通存档即使同名且有同样的包历史，也不推断为模板包', () {
    writeLevel(fromTemplate: false);
    File(p.join(path, 'levelname.txt')).writeAsStringSync('Coral Isles');
    final world = World.read(path);
    final lib = layout.scan(world);
    for (final k in Kind.values) {
      for (final ref in world.config[k]) {
        expect(lib.lookup(k, ref).source, Source.unknown);
      }
    }
  });

  test('没有语言文件，组件名称互不相同，按跨类型的旧版本历史核对整组引用', () {
    File(p.join(path, 'texts', 'en_US.lang'))
        .renameSync(p.join(path, 'unused'));
    Json old(String id, String name) => _history(id, '')..['name'] = name;
    history(Kind.resource, [old(rp, 'Frost shaders')]);
    history(Kind.behavior, [old(bp, 'Механизмы'), old(third, '船の制御')]);
    final world = World.read(path);
    final lib = layout.scan(world);
    expect(
      lib.templateRefs.map((x) => x.name),
      unorderedEquals(['Frost shaders', 'Механизмы', '船の制御']),
    );
    expect(lib.packs, isEmpty);
    history(Kind.resource, [
      old(rp, 'Frost shaders')..['can_be_redownloaded'] = true,
    ]);
    expect(layout.scan(world).templateRefs, isEmpty);
    history(Kind.resource, [old(rp, 'Frost shaders')..['version'] = _version]);
    expect(layout.scan(world).templateRefs, isEmpty);
  });

  test('单侧历史支持角色在前、独立版本和多语言，不接受标题片段巧合', () {
    history(Kind.behavior, []);
    history(Kind.resource, [_history(rp, 'RP')..['name'] = '[RP] Coral Isles']);
    saveJson(p.join(path, Kind.resource.file), [
      {
        'pack_id': rp,
        'version': [1, 0, 0],
      },
    ]);
    final world = World.read(path);
    expect(layout.scan(world).templateRefs.single.version, '1.0.0');
    history(Kind.resource, [
      _history(rp, 'RP')..['name'] = '[RP] Coral IslesExpanded',
    ]);
    expect(layout.scan(world).templateRefs, isEmpty);
    history(Kind.resource, [_history(rp, 'RP')..['name'] = '[BP] Coral Isles']);
    expect(layout.scan(world).templateRefs, isEmpty);
  });

  test('新旧历史同时存在时优先使用当前记录，无版本的旧名称也能与书架一致', () {
    final world = World.read(path);
    history(Kind.resource, [
      _history(rp, 'New')..['version'] = _version,
      _history(rp, 'Old'),
    ]);
    expect(
      layout
          .scan(world)
          .lookup(Kind.resource, world.config[Kind.resource].single)
          .name,
      contains('New'),
    );
    history(Kind.resource, [_history(rp, 'RP')..remove('version')]);
    expect(layout.scan(world).templateRefs, hasLength(3));
    expect(
      Shelf.scan(layout, Preferences(p.join(temp.path, 'app')), [
        world,
      ], layout.scan(null)).missing,
      isEmpty,
    );
  });

  test('排除其他类型的历史、同版本外部包与未启用的旧记录', () {
    history(Kind.resource, [_history(third, 'RP')]);
    history(Kind.behavior, [
      _history(rp, 'BP'),
      _history(bp, 'BP')..['name'] = {'en_US': 'Extra Tools'},
    ]);
    final world = World.read(path);
    final lib = layout.scan(world);
    for (final k in Kind.values) {
      for (final ref in world.config[k]) {
        expect(lib.lookup(k, ref).source, Source.unknown);
      }
    }
  });

  test('没有商城目录时优先解析当前账号中匹配模板的真实包文件', () {
    final root = p.join(layout.account, 'world_templates', 'islands');
    saveJson(p.join(root, 'manifest.json'), {
      'header': {'uuid': _template, 'version': _version},
      'modules': [
        {'type': 'world_template'},
      ],
    });
    File(p.join(path, 'level.dat')).copySync(p.join(root, 'level.dat'));
    final folder = p.join(root, Kind.resource.folder, 'textures');
    final data = manifest(rp, true);
    data['header']['version'] = _version;
    data['header']['name'] = 'Installed textures';
    saveJson(p.join(folder, 'manifest.json'), data);
    final world = World.read(path);
    final lib = layout.scan(world);
    final pack = lib.lookup(Kind.resource, world.config[Kind.resource].single);
    expect(pack.source, Source.template);
    expect(pack.path, folder);
    expect(pack.name, 'Installed textures');
    expect(layout.scan(null).packs, isEmpty);
  });

  String addTemplate(String folder, String id, {bool level = true}) {
    final dir = p.join(layout.shared, 'development_world_templates', folder);
    saveJson(p.join(dir, 'manifest.json'), {
      'header': {
        'uuid': id,
        'version': _version,
        'allow_random_seed': true,
        'name': 'Island',
      },
      'modules': [
        {'type': 'world_template'},
      ],
    });
    if (level) {
      File(p.join(path, 'level.dat')).copySync(p.join(dir, 'level.dat'));
    }
    File(p.join(path, Kind.resource.file))
        .copySync(p.join(dir, Kind.resource.file));
    final data = manifest(rp, true);
    data['header']['version'] = _version;
    saveJson(p.join(dir, Kind.resource.folder, 'rp', 'manifest.json'), data);
    return dir;
  }

  test('缺少 level.dat 的缓存仅用于按 ID 和版本读取真实包，不允许新建世界', () {
    final before = libraryStamp(layout, path, p.join(temp.path, 'trash'));
    addTemplate('partial', _template, level: false);
    expect(
      libraryStamp(layout, path, p.join(temp.path, 'trash')),
      isNot(before),
    );
    expect(WorldTemplate.scan(layout), isEmpty);
    final lib = layout.scan(World.read(path));
    expect(lib.packs.single.id, rp);
    expect(lib.packs.single.source, Source.template);
  });

  test('模板、包各有包装目录，激活文件和实时刷新仍按清单定位', () {
    final dir = addTemplate(p.join('carrier', 'export', 'world'), _template);
    final child = p.join(dir, Kind.resource.folder, 'rp');
    final inner = Directory(p.join(child, 'export', 'textures'))
      ..createSync(recursive: true);
    final manifestFile = File(p.join(child, 'manifest.json'))
        .renameSync(p.join(inner.path, 'manifest.json'));
    expect(WorldTemplate.scan(layout).single.path, dir);
    final world = World.read(path);
    expect(layout.scan(world).packs.single.path, inner.path);
    final trash = p.join(temp.path, 'trash');
    final before = libraryStamp(layout, path, trash);
    final data = readObject(manifestFile.path);
    data['header']['name'] = 'A changed name';
    saveJson(manifestFile.path, data);
    expect(libraryStamp(layout, path, trash), isNot(before));
    expect(layout.scan(world).packs.single.name, 'A changed name');
  });

  test('没有模板 ID 的旧模板世界只接受唯一的默认包匹配', () {
    final level = NbtWriter()
      ..tag(10, '')
      ..flag('isFromWorldTemplate', true);
    File(p.join(path, 'level.dat')).writeAsBytesSync(level.finish());
    final world = World.read(path);
    addTemplate('first', _template);
    expect(layout.scan(world).packs.single.id, rp);
    addTemplate('second', 'beabcdef-aaaa-bbbb-cccc-000000000000');
    expect(layout.scan(world).packs, isEmpty);
    writeLevel(fromTemplate: false);
    expect(layout.scan(World.read(path)).packs, isEmpty);
  });

  test('模板明确声明的缺文件引用不依赖历史名称或独立包安装', () {
    final root = addTemplate('source', _template);
    history(Kind.behavior, []);
    File(p.join(path, Kind.behavior.file))
        .copySync(p.join(root, Kind.behavior.file));
    final lib = layout.scan(World.read(path));
    expect(lib.templateRefs.map((x) => x.id), orderedEquals([third, bp]));
    expect(lib.templateRefs.first.name, 'Island');
    expect(lib.packs.single.id, rp);
  });

  test('跨语言识别使用模板自带语言文件，版本不符仍保留缺失提示', () {
    File(p.join(path, 'texts', 'en_US.lang'))
        .renameSync(p.join(path, 'texts', 'fr_FR.lang'));
    saveJson(p.join(path, Kind.resource.file), [
      {
        'pack_id': rp,
        'version': [1, 0, 19],
      },
    ]);
    final world = World.read(path);
    final lib = layout.scan(world);
    expect(lib.templateRefs, hasLength(2));
    expect(
      lib.lookup(Kind.resource, world.config[Kind.resource].single).source,
      Source.unknown,
    );
  });
}
