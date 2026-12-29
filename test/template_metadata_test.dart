import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bedrock_manager/world_metadata.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _id = '11111111-2222-3333-4444-555555555555';

void main() {
  late Directory template;
  late File level;
  setUp(() {
    template = Directory.systemTemp.createTempSync('bd-template-level-');
    level = File(p.join(template.path, 'level.dat'));
  });
  tearDown(() => template.deleteSync(recursive: true));

  Uint8List create({bool creative = false}) => WorldMetadata.instantiate(
    template.path,
    id: _id,
    version: '1.1.32',
    name: '模板 · 新世界',
    seed: -1234567890123456789,
    creative: creative,
    difficulty: 3,
  );

  test('旧版模板支持含头长度，按游戏格式写入独立存档，保留嵌套字段和未知值', () {
    final original = NbtWriter()
      ..tag(10, '')
      ..string('LevelName', 'Template')
      ..string('worldTemplateVersion', '*')
      ..flag('isFromWorldTemplate', false)
      ..flag('isRandomSeedAllowed', false)
      ..flag('HasUncompleteWorldFileOnDisk', true)
      ..number('Difficulty', 1)
      ..number('GameType', 1)
      ..long('RandomSeed', 42)
      ..long('currentTick', 123)
      ..flag('commandsEnabled', true);
    final settings = NbtWriter()
      ..number('Generator', 1)
      ..version('MinimumCompatibleClientVersion', [1, 21, 50, 0, 0])
      ..tag(10, 'experiments')
      ..flag('enabled', true)
      ..string('LevelName', 'nested')
      ..long('RandomSeed', 999);
    settings.bytes.addByte(0);
    settings.tag(7, 'opaque');
    settings.i32(4);
    settings.bytes.add([255, 127, 0, 254]);
    final preserved = settings.bytes.takeBytes();
    original.bytes.add(preserved);
    final input = original.finish();
    ByteData.sublistView(input)
      ..setInt32(0, 8, Endian.little)
      ..setInt32(4, input.length, Endian.little);
    level.writeAsBytesSync(input);
    final result = create();
    final header = ByteData.sublistView(result);
    expect(header.getInt32(0, Endian.little), 10);
    expect(header.getInt32(4, Endian.little), result.length - 8);
    expect(level.readAsBytesSync(), input);
    final created = Directory(p.join(template.path, 'new'))..createSync();
    File(p.join(created.path, 'level.dat')).writeAsBytesSync(result);
    final meta = WorldMetadata.read(created.path);
    expect(meta.incomplete, isFalse);
    expect(meta.templateId, _id);
    expect(meta.templateVersion, '1.1.32');
    final raw = latin1.decode(result);
    expect(raw, contains(latin1.decode(preserved)));
    expect(raw, contains(latin1.decode(utf8.encode('模板 · 新世界'))));
    expect(raw, isNot(contains('LevelName\x08\x00Template')));
    expect(raw, contains('isFromWorldTemplate\x01'));
    expect(raw, contains('isRandomSeedAllowed\x01'));
    expect(raw, contains('GameType\x00\x00\x00\x00'));
    expect(raw, contains('Difficulty\x03\x00\x00\x00'));
    expect(raw, contains('commandsEnabled\x00'));
    expect(raw, contains('currentTick${'\x00' * 8}'));
    final seed = (ByteData(
      8,
    )..setInt64(0, -1234567890123456789, Endian.little)).buffer.asUint8List();
    expect(raw, contains('RandomSeed${latin1.decode(seed)}'));
    expect('worldTemplateVersion'.allMatches(raw), hasLength(1));
    expect('GameType'.allMatches(raw), hasLength(1));
    final creative = latin1.decode(create(creative: true));
    expect(creative, contains('GameType\x01\x00\x00\x00'));
    expect(creative, contains('commandsEnabled\x01'));
  });

  test('缺失、损坏、单次使用或锁定选项的模板无法离线创建', () {
    expect(() => create(), throwsFormatException);
    final good = (NbtWriter()..tag(10, '')).finish();
    final invalidLength = Uint8List.fromList(good);
    ByteData.sublistView(invalidLength).setInt32(4, good.length, Endian.little);
    for (final data in [
      invalidLength,
      good.sublist(0, 11),
      Uint8List.fromList(good)..[11] = 99,
      for (final key in [
        'isFromLockedTemplate',
        'isWorldTemplateOptionLocked',
        'isSingleUseWorld',
      ])
        (NbtWriter()
              ..tag(10, '')
              ..flag(key, true))
            .finish(),
    ]) {
      level.writeAsBytesSync(data);
      expect(() => create(), throwsFormatException);
      expect(level.readAsBytesSync(), data);
    }
  });
}
