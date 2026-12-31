import 'dart:io';

import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/shelf.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/world_metadata.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, manifest, rp, third;

const _template = 'deadcafe-5555-4666-8111-000000000001';
const _other = 'deadcafe-5555-4666-8111-000000000002';
const _title = 'The Clockwork Vault';
const _resource = {
  'pack_id': rp,
  'version': [2, 4, 5],
};
const _behavior = {
  'pack_id': bp,
  'version': [7, 0, 1],
};
const _extra = {
  'pack_id': third,
  'version': [2, 4, 5],
};
const _dependency = {
  'uuid': rp,
  'version': [2, 4, 5],
};

void main() {
  late Directory temp;
  late Layout layout;
  late String save;

  void level({bool withId = true, bool fromTemplate = true}) {
    final nbt = NbtWriter()..tag(10, '');
    if (fromTemplate) nbt.flag('isFromWorldTemplate', true);
    if (withId) {
      nbt
        ..string('worldTemplateUUID', _template)
        ..string('worldTemplateVersion', '9.0.0');
    }
    File(p.join(save, 'level.dat')).writeAsBytesSync(nbt.finish());
  }

  void writeManifest(
    String root, {
    String id = _template,
    String module = 'world_template',
    List<int> version = const [9, 0, 0],
    List<Object> dependencies = const [],
  }) {
    saveJson(p.join(root, 'manifest.json'), {
      'format_version': 2,
      'header': {'uuid': id, 'name': _title, 'version': version},
      'modules': [
        {
          'type': module,
          'uuid': '91919191-1010-4343-8444-444444444444',
          'version': version,
        },
      ],
      if (dependencies.isNotEmpty) 'dependencies': dependencies,
    });
  }

  String cache({
    String id = _template,
    List<int> version = const [9, 0, 0],
    bool complete = true,
  }) {
    final root = p.join(layout.store!, 'world_templates', id);
    writeManifest(root, id: id, version: version);
    saveJson(p.join(root, Kind.resource.file), [_resource]);
    saveJson(p.join(root, Kind.behavior.file), [_behavior]);
    if (complete) {
      File(p.join(save, 'level.dat')).copySync(p.join(root, 'level.dat'));
    }
    return root;
  }

  void resourceFile(String root, {List<int> version = const [2, 4, 5]}) {
    final data = manifest(rp, true);
    data['header']['name'] = 'Clock Glass';
    data['header']['version'] = version;
    saveJson(
      p.join(root, Kind.resource.folder, 'glass', 'manifest.json'),
      data,
    );
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('bd-declarations-');
    layout = Layout(
      temp.path,
      temp.path,
      '测试',
      store: p.join(temp.path, 'store'),
    );
    save = p.join(layout.worlds, 'game');
    saveJson(p.join(save, Kind.resource.file), [_resource, _extra]);
    saveJson(p.join(save, Kind.behavior.file), [_behavior]);
    level();
  });
  tearDown(() => temp.deleteSync(recursive: true));

  // 额外启用的资源包与模板资源包同版本，但不属于模板。
  Library verify(Set<String> ids) {
    final world = World.read(save);
    final lib = layout.scan(world);
    expect(lib.packs, isEmpty);
    expect(lib.templateRefs.map((x) => x.id), unorderedEquals(ids));
    for (final k in Kind.values) {
      for (final ref in world.config[k]) {
        final pack = lib.lookup(k, ref);
        expect(
          pack.source,
          ids.contains(ref.id) ? Source.templateRef : Source.unknown,
        );
        expect(pack.path, isNull);
        expect(pack.version, ref.version);
      }
    }
    expect(
      lib.availableSubset(world.config, templateDefaults: world.config).length,
      0,
    );
    final shelf = Shelf.scan(layout, Preferences(p.join(temp.path, 'prefs')), [
      world,
    ], layout.scan(null));
    expect(
      shelf.missing.map((x) => x.id),
      unorderedEquals({rp, bp, third}.difference(ids)),
    );
    return lib;
  }

  test('模板缺少地形文件时，默认清单按包自身版本识别，单侧损坏不影响另一侧', () {
    final root = cache(complete: false);
    expect(WorldTemplate.scan(layout), isEmpty);
    verify({rp, bp});
    File(p.join(root, Kind.behavior.file)).writeAsStringSync('[');
    verify({rp});
    saveJson(p.join(root, Kind.behavior.file), [_behavior]);
    saveJson(p.join(root, Kind.resource.file), {});
    verify({bp});
  });

  for (final withId in [true, false]) {
    test('根模板清单提供独立版本的依赖和标题，NBT 含模板 ID 为 $withId', () {
      level(withId: withId, fromTemplate: withId);
      writeManifest(
        save,
        dependencies: [
          _dependency,
          {'uuid': bp, 'version': '7.0.1'},
          {'module_name': '@minecraft/server', 'version': '2.0.0'},
        ],
      );
      final lib = verify({rp, bp});
      for (final item in lib.templateRefs) {
        expect(item.name, contains(_title));
        expect(item.removable, isFalse);
      }
    });
  }

  test('冲突、损坏、版本不符及其他模板的依赖都不能确认包来源', () {
    writeManifest(save, id: _other, dependencies: [_dependency]);
    verify({});
    writeManifest(save, module: 'resources', dependencies: [_dependency]);
    verify({});
    writeManifest(
      save,
      dependencies: [
        {
          'uuid': rp,
          'version': [2, 4, 4],
        },
        _dependency,
        {'uuid': third, 'version': 'broken'},
        {
          'uuid': bp,
          'version': [8, 0, 0],
        },
      ],
    );
    verify({});
  });

  test('仅有模板标志时，不从不完整或被多个同名模板共享的默认清单推断包', () {
    level(withId: false);
    final root = cache();
    resourceFile(root);
    File(p.join(root, Kind.behavior.file)).writeAsStringSync('[');
    verify({});
    saveJson(p.join(root, Kind.behavior.file), [_behavior]);
    resourceFile(cache(id: _other));
    verify({});
  });

  test('同一模板升级后，仅精确匹配的组件可提供名称，不能借用新版文件', () {
    final root = cache(version: [10, 0, 0]);
    saveJson(p.join(root, Kind.behavior.file), []);
    resourceFile(root);
    final item = verify({rp}).templateRefs.single;
    expect(item.name, 'Clock Glass');
    expect(item.usableInNewWorld, isFalse);
    expect(item.protected, isTrue);
    saveJson(p.join(root, Kind.resource.file), [
      {
        'pack_id': rp,
        'version': [2, 4, 6],
      },
    ]);
    resourceFile(root, version: [2, 4, 6]);
    verify({});
  });
}
