import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/shelf.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/world_metadata.dart';
import 'package:bedrock_manager/world_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, manifest;

const _id = 'abcdefab-1111-2222-3333-444444444444';
const _flag = 'HasUncompleteWorldFileOnDisk';

List<int> _int(int n) =>
    (ByteData(4)..setInt32(0, n, Endian.little)).buffer.asUint8List();
List<int> _text(String s) {
  final bytes = utf8.encode(s);
  return [bytes.length & 255, bytes.length >> 8, ...bytes];
}

List<int> _string(String name, String value) => [
  8,
  ..._text(name),
  ..._text(value),
];
List<int> _level(List<int> tags) {
  final body = [10, ..._text(''), ...tags, 0];
  return [..._int(10), ..._int(body.length), ...body];
}

void main() {
  late Directory temp;
  late Layout layout;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('bd-discovery-');
    layout = Layout(
      temp.path,
      temp.path,
      '测试',
      store: p.join(temp.path, 'store'),
    );
  });
  tearDown(() => temp.deleteSync(recursive: true));

  String save(String key, List<int> bytes) {
    final path = p.join(layout.worlds, key);
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'level.dat')).writeAsBytesSync(bytes);
    File(p.join(path, 'levelname.txt')).writeAsStringSync('同名世界');
    return path;
  }

  String template(String folder, String id, String version) {
    final path = p.join(layout.store!, 'world_templates', folder);
    saveJson(p.join(path, 'manifest.json'), {
      'header': {'uuid': id, 'version': version},
      'modules': [
        {'type': 'world_template'},
      ],
    });
    File(p.join(path, 'level.dat')).writeAsBytesSync(_level([]));
    return path;
  }

  test('无根清单的世界按模板 ID 和版本读取图标、名称及双包，普通预设只保留独立包', () {
    final root = template('correct', _id, '1.1.32');
    final path = save(
      'played',
      _level([
        ..._string('worldTemplateUUID', _id),
        ..._string('worldTemplateVersion', '1.1.32'),
      ]),
    );
    for (final kind in Kind.values) {
      final resource = kind == Kind.resource;
      final dir = p.join(root, kind.folder, 'addon');
      final data = manifest(
        resource ? rp : bp,
        resource,
        dep: resource ? bp : rp,
      );
      saveJson(p.join(dir, 'manifest.json'), data);
      File(p.join(dir, 'pack_icon.png')).writeAsBytesSync([1, 2]);
      Directory(p.join(dir, 'texts')).createSync();
      File(p.join(dir, 'texts', 'en_US.lang'))
          .writeAsStringSync('pack.name=Better on Bedrock v1.2.2');
      saveJson(p.join(path, kind.file), [
        {
          'pack_id': resource ? rp : bp,
          'version': [1, 0, 3],
        },
      ]);
    }
    final world = World.read(path);
    final current = layout.scan(world);
    expect(current.issues(world.config), isEmpty);
    final mod = Mods(current).list.single;
    expect(mod.pair, isTrue);
    for (final pack in mod.parts) {
      expect(pack.name, 'Better on Bedrock v1.2.2');
      expect(pack.icon, isNotNull);
      expect(pack.source, Source.template);
    }
    expect(layout.scan(null).packs, isEmpty);
    expect(layout.scan(world, includeStore: false).packs, isEmpty);
    expect(current.availableSubset(world.config).length, 0);
    expect(
      Shelf.scan(layout, Preferences(p.join(temp.path, 'app')), [
        world,
      ], layout.scan(null)).missing,
      isEmpty,
    );
    final store = p.join(layout.store!, 'resource_packs', 'market');
    saveJson(p.join(store, 'manifest.json'), manifest(third, true));
    saveJson(p.join(store, 'contents.json'), {});
    final market = Pack.read(store, Kind.resource, Source.market);
    final preset = world.config.copy();
    preset[Kind.resource].insert(0, market.ref.withSub('model2'));
    final plan = NewWorld.checkPreset(layout, preset);
    expect(plan.available.length, 1);
    expect(plan.available[Kind.resource].single.sub, 'model2');
    expect(plan.skipped.map((x) => x.source), everyElement(Source.template));
    expect(plan.skipped.length, 2);
    expect(preset.length, 3);
    expect(
      () => NewWorld(name: '不可用', seed: 0, packs: preset).create(layout),
      throwsA(isA<Problem>()),
    );
    final created = NewWorld(
      name: '新存档',
      seed: 0,
      packs: plan.available,
    ).create(layout);
    expect(World.read(created).config.same(plan.available), isTrue);
    expect(Directory(p.join(created, 'resource_packs')).existsSync(), isFalse);
    expect(File(p.join(store, 'contents.json')).existsSync(), isTrue);
  });

  test('其他模板、其他版本和损坏清单不会混入，旧世界仍可从清单匹配模板', () {
    for (final root in [
      template('wrongId', third, '1.1.32'),
      template('wrongVersion', _id, '1.1.31'),
    ]) {
      saveJson(
        p.join(root, Kind.resource.folder, 'bad', 'manifest.json'),
        manifest(rp, true),
      );
    }
    saveJson(
      p.join(layout.store!, 'world_templates', 'broken', 'manifest.json'),
      {},
    );
    final root = template('right', _id, '1.1.32');
    saveJson(
      p.join(root, Kind.behavior.folder, 'good', 'manifest.json'),
      manifest(bp, false),
    );
    final path = save(
      'current',
      _level([
        ..._string('worldTemplateUUID', _id),
        ..._string('worldTemplateVersion', '1.1.32'),
      ]),
    );
    expect(layout.scan(World.read(path)).packs.single.id, bp);
    final legacy = save('legacy', [0]);
    expect(layout.scan(World.read(legacy)).packs, isEmpty);
    saveJson(p.join(legacy, 'manifest.json'), {
      'header': {'uuid': third},
    });
    expect(layout.scan(World.read(legacy)).packs.single.id, rp);
  });

  test('只排除未完成的世界，保留同名同模板存档，原文件不变', () {
    List<int> level(int? incomplete) => _level([
      if (incomplete != null) ...[1, ..._text(_flag), incomplete],
      ..._string('worldTemplateUUID', _id),
      ..._string('worldTemplateVersion', incomplete == 1 ? '*' : '1.1.32'),
    ]);
    save('played', level(0));
    save('new', level(null));
    final path = save('partial', level(1));
    final meta = WorldMetadata.read(path);
    expect(meta.incomplete, isTrue);
    expect(meta.templateId, _id);
    expect(meta.templateVersion, isNull);
    expect(
      layout.listWorlds().map((w) => w.id),
      unorderedEquals(['played', 'new']),
    );
    expect(File(p.join(path, 'level.dat')).readAsBytesSync(), level(1));
  });

  test('跳过嵌套标签、字符串和数组，仅识别根模板字段', () {
    final path = save(
      'normal',
      _level([
        10,
        ..._text('abilities'),
        1,
        ..._text(_flag),
        1,
        0,
        9,
        ..._text('list'),
        10,
        ..._int(1),
        1,
        ..._text(_flag),
        1,
        0,
        9,
        ..._text('lastOpenedWithVersion'),
        3,
        ..._int(2),
        ..._int(1),
        ..._int(21),
        7,
        ..._text('bytes'),
        ..._int(2),
        0,
        1,
        11,
        ..._text('ints'),
        ..._int(1),
        ..._int(7),
        12,
        ..._text('longs'),
        ..._int(1),
        ..._int(0),
        ..._int(0),
        ..._string('LevelName', '世界 $_flag'),
        ..._string('worldTemplateUUID', _id.toUpperCase()),
        ..._string('worldTemplateVersion', '1.1.32'),
        10,
        ..._text('world_policies'),
        ..._string('worldTemplateUUID', 'invalid'),
        0,
      ]),
    );
    final meta = WorldMetadata.read(path);
    expect(meta.incomplete, isFalse);
    expect(meta.templateId, _id);
    expect(meta.templateVersion, '1.1.32');
  });

  test('损坏、截断、过深或未知格式的数据不会隐藏世界或冒用模板', () {
    final tags = [1, ..._text(_flag), 1, ..._string('worldTemplateUUID', _id)];
    for (final bytes in [
      utf8.encode('legacy'),
      _level(tags)..removeLast(),
      _level(tags)..[8] = 1,
      _level([...tags, 9, ..._text('list'), 3, ..._int(-1)]),
      _level([...tags, 12, ..._text('array'), ..._int(0x7fffffff)]),
      _level([...tags, 8, ..._text('name'), 255, 255]),
      _level([...tags, 99, ..._text('unknown')]),
      _level([
        ...tags,
        for (var i = 0; i < 80; i++) ...[10, 0, 0],
        ...List.filled(80, 0),
      ]),
    ]) {
      final meta = WorldMetadata.read(save('broken', bytes));
      expect(meta.incomplete, isFalse);
      expect(meta.templateId, isNull);
      expect(layout.listWorlds().single.id, 'broken');
    }
  });
}
