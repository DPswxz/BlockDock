import 'i18n.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'model.dart';
import 'storage.dart';

// 基岩版使用小端 NBT，根标签前有格式版本与净载荷长度。
class _Nbt {
  final bytes = BytesBuilder(copy: false);
  void i32(int n) => bytes.add(
    (ByteData(4)..setInt32(0, n, Endian.little)).buffer.asUint8List(),
  );
  void text(String s) {
    final encoded = utf8.encode(s);
    bytes.add(
      (ByteData(
        2,
      )..setUint16(0, encoded.length, Endian.little)).buffer.asUint8List(),
    );
    bytes.add(encoded);
  }

  void tag(int type, String name) {
    bytes.addByte(type);
    text(name);
  }

  void flag(String name, bool value) {
    tag(1, name);
    bytes.addByte(value ? 1 : 0);
  }

  void number(String name, int value) {
    tag(3, name);
    i32(value);
  }

  void long(String name, int value) {
    tag(4, name);
    bytes.add(
      (ByteData(8)..setInt64(0, value, Endian.little)).buffer.asUint8List(),
    );
  }

  void string(String name, String value) {
    tag(8, name);
    text(value);
  }

  void version(String name, List<int> value) {
    tag(9, name);
    bytes.addByte(3);
    i32(value.length);
    value.forEach(i32);
  }

  Uint8List finish() {
    bytes.addByte(0);
    final header = _Nbt()
      ..i32(10)
      ..i32(bytes.length);
    header.bytes.add(bytes.takeBytes());
    return header.bytes.takeBytes();
  }
}

class NewWorld {
  final String name;
  final int seed, difficulty;
  final bool creative, flat, coordinates;
  final StackSet packs;
  NewWorld({
    required this.name,
    required this.seed,
    required this.packs,
    this.difficulty = 2,
    this.creative = false,
    this.flat = false,
    this.coordinates = true,
  });

  static int randomSeed() {
    final random = Random.secure();
    return (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32);
  }

  Uint8List level() {
    if (name.trim().isEmpty ||
        name.length > 64 ||
        name.contains(RegExp(r'[\x00-\x1f]'))) {
      throw Problem(tr('请输入 1 到 64 个字符的世界名称。'));
    }
    if (difficulty < 0 || difficulty > 3) throw Problem(tr('无效的游戏难度。'));
    final n = _Nbt()
      ..tag(10, '')
      ..string('LevelName', name)
      ..number('StorageVersion', 10)
      ..number('WorldVersion', 1)
      ..version('MinimumCompatibleClientVersion', [1, 21, 0, 0, 0])
      ..version('lastOpenedWithVersion', [1, 21, 0, 0, 0])
      ..string('InventoryVersion', '1.21.0')
      ..string('baseGameVersion', '*')
      ..number('Generator', flat ? 2 : 1)
      ..number('GameType', creative ? 1 : 0)
      ..number('Difficulty', difficulty)
      ..long('RandomSeed', seed)
      ..long('LastPlayed', DateTime.now().millisecondsSinceEpoch ~/ 1000)
      ..long('Time', 0)
      ..long('currentTick', 0)
      ..long('worldStartCount', 0)
      ..number('SpawnX', 0)
      ..number('SpawnY', 32767)
      ..number('SpawnZ', 0)
      ..number('LimitedWorldOriginY', 32767)
      ..number('NetherScale', 8)
      ..number('spawnradius', 10)
      ..number('randomtickspeed', 1)
      ..number('serverChunkTickRange', 4)
      ..number('playerPermissionsLevel', 1)
      ..number('playerssleepingpercentage', 100)
      ..flag('MultiplayerGame', false)
      ..flag('MultiplayerGameIntent', false)
      ..flag('LANBroadcast', false)
      ..flag('ForceGameType', false)
      ..flag('IsHardcore', false)
      ..flag('showcoordinates', coordinates)
      ..flag('hasBeenLoadedInCreative', creative)
      ..flag('commandsEnabled', creative)
      ..flag('cheatsEnabled', creative)
      ..string(
        'FlatWorldLayers',
        jsonEncode({
          'biome_id': 1,
          'block_layers': [
            {'block_name': 'minecraft:bedrock', 'count': 1},
            {'block_name': 'minecraft:dirt', 'count': 2},
            {'block_name': 'minecraft:grass_block', 'count': 1},
          ],
          'encoding_version': 6,
          'preset_id': 'ClassicFlat',
          'structure_options': null,
          'world_version': 'version.post_1_18',
        }),
      );
    for (final tag in [
      'spawnMobs',
      'dodaylightcycle',
      'domobspawning',
      'naturalregeneration',
      'domobloot',
      'doentitydrops',
      'dotiledrops',
      'doweathercycle',
      'dofiretick',
      'falldamage',
      'drowningdamage',
      'firedamage',
      'freezedamage',
      'mobgriefing',
      'tntexplodes',
      'pvp',
      'showdeathmessages',
      'showtags',
      'doinsomnia',
      'recipesunlock',
      'sendcommandfeedback',
      'commandblocksenabled',
    ]) {
      n.flag(tag, true);
    }
    return n.finish();
  }

  // 从空库初始化得到的 LevelDB 元数据，不包含玩家、区块或其他世界的记录。
  void _database(String path) {
    Directory(path).createSync();
    File(p.join(path, 'CURRENT')).writeAsStringSync('MANIFEST-000002\n');
    File(p.join(path, 'MANIFEST-000002')).writeAsBytesSync(
      base64Decode(
        'Vvm4+BwAAQEabGV2ZWxkYi5CeXRld2lzZUNvbXBhcmF0b3KknIu+CAABAgMJAAMEBAA=',
      ),
    );
    File(p.join(path, '000003.log')).createSync();
  }

  String create(Layout layout) {
    requireClosed();
    final data = level();
    final issues = layout.scan(null, includeStore: false).issues(packs);
    if (issues.isNotEmpty) {
      throw Problem(tr("新世界只能直接使用可用的共享包和开发包。\n{0}", [issues.join('\n')]));
    }
    if (layout.listWorlds().any((w) => w.name == name)) {
      throw Problem(tr('已有同名世界，请更换名称。'));
    }
    final root = Directory(layout.account);
    checkUnder(root.path, layout.worlds);
    final temp = root.createTempSync('.new-world-');
    try {
      File(p.join(temp.path, 'level.dat')).writeAsBytesSync(data, flush: true);
      File(p.join(temp.path, 'levelname.txt'))
          .writeAsStringSync(name, flush: true);
      _database(p.join(temp.path, 'db'));
      for (final k in Kind.values) {
        saveJson(p.join(temp.path, k.file), packs.encode(k));
      }
      final read = World.read(temp.path);
      if (read.error != null || !read.config.same(packs)) {
        throw Problem(tr('存档回读失败。'));
      }
      final random = Random.secure();
      final id = base64Url.encode(List.generate(8, (_) => random.nextInt(256)));
      Directory(layout.worlds).createSync(recursive: true);
      final dest = p.join(layout.worlds, id);
      if (Directory(dest).existsSync()) throw Problem(tr('目录冲突，请重试。'));
      requireClosed();
      temp.renameSync(dest);
      return dest;
    } finally {
      if (temp.existsSync() && p.isWithin(root.path, temp.path)) {
        temp.deleteSync(recursive: true);
      }
    }
  }
}
