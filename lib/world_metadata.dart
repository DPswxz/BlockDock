import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'model.dart';

// 基岩版使用小端 NBT，根标签前有格式版本与净载荷长度。
class NbtWriter {
  final bytes = BytesBuilder(copy: false);
  final _written = <String>{};
  void i32(int n) => bytes.add(
    (ByteData(4)..setInt32(0, n, Endian.little)).buffer.asUint8List(),
  );
  void text(String s) {
    final encoded = utf8.encode(s);
    if (encoded.length > 65535) throw const FormatException();
    bytes.add(
      (ByteData(
        2,
      )..setUint16(0, encoded.length, Endian.little)).buffer.asUint8List(),
    );
    bytes.add(encoded);
  }

  void tag(int type, String name) {
    _written.add(name);
    bytes.addByte(type);
    text(name);
  }

  void flag(String name, bool value) {
    tag(1, name);
    bytes.addByte(value ? 1 : 0);
  }

  // 基岩版简体中文的“无敌模式”对应作弊开关，开启时保留生存或创造的选择。
  void gameMode({required bool creative, required bool cheats}) {
    number('GameType', creative ? 1 : 0);
    flag('commandsEnabled', cheats);
    flag('cheatsEnabled', cheats);
    flag('hasBeenLoadedInCreative', creative || cheats);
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
    final header = NbtWriter()
      ..i32(10)
      ..i32(bytes.length);
    header.bytes.add(bytes.takeBytes());
    return header.bytes.takeBytes();
  }
}

class WorldMetadata {
  final bool incomplete;
  final bool fromTemplate;
  final String? templateId, templateVersion;
  const WorldMetadata._({
    this.incomplete = false,
    this.fromTemplate = false,
    this.templateId,
    this.templateVersion,
  });

  // 只有游戏明确标记为未完成的存档才从列表排除。旧格式或损坏的
  // level.dat 仍按原来的方式展示，避免按名称、模板 ID 或目录结构误删重。
  static WorldMetadata read(String worldPath) {
    const unknown = WorldMetadata._();
    try {
      return _LevelReader.open(worldPath).read();
    } on FileSystemException {
      return unknown;
    } on FormatException {
      return unknown;
    }
  }

  // 仅用于允许随机种子的无地形模板。保留实验、生成器及其它模板
  // 设置的原始字节，替换顶层的存档标识、游戏选项和初始进度。
  static Uint8List instantiate(
    String templatePath, {
    required String id,
    required String version,
    required String name,
    required int seed,
    required bool creative,
    bool? cheats,
    required int difficulty,
  }) {
    final source = _LevelReader.open(templatePath);
    source._start();
    final n = NbtWriter();
    n.bytes.add(Uint8List.sublistView(source.bytes, 8, source.offset));
    n
      ..string('LevelName', name)
      ..string('worldTemplateUUID', parseId(id))
      ..string('worldTemplateVersion', versionParts(version).join('.'))
      ..flag('isFromWorldTemplate', true)
      ..flag('isRandomSeedAllowed', true)
      ..flag('HasUncompleteWorldFileOnDisk', false)
      ..long('RandomSeed', seed)
      ..number('Difficulty', difficulty)
      ..gameMode(creative: creative, cheats: cheats ?? creative)
      ..flag('MultiplayerGame', false)
      ..flag('MultiplayerGameIntent', false)
      ..flag('LANBroadcast', false)
      ..flag('LANBroadcastIntent', false)
      ..long('LastPlayed', DateTime.now().millisecondsSinceEpoch ~/ 1000)
      ..long('Time', 0)
      ..long('currentTick', 0)
      ..long('worldStartCount', 0)
      ..flag('PlayerHasDied', false)
      ..flag('bonusChestSpawned', false);
    source._visit((key, type, start, payload) {
      if (const {
            'isFromLockedTemplate',
            'isWorldTemplateOptionLocked',
            'isSingleUseWorld',
          }.contains(key) &&
          (type != 1 || source.bytes[payload] != 0)) {
        throw const FormatException();
      }
      if (!n._written.contains(key)) {
        n.bytes.add(Uint8List.sublistView(source.bytes, start, source.offset));
      }
    });
    return n.finish();
  }
}

// 基岩版 level.dat 是带 8 字节文件头的小端 NBT。只解析根标签中
// 关心的字段，跳过其它值，避免嵌套标签或字符串中的同名文本造成误判。
class _LevelReader {
  final Uint8List bytes;
  final ByteData data;
  int offset = 0;
  _LevelReader(this.bytes) : data = ByteData.sublistView(bytes);

  factory _LevelReader.open(String path) {
    final file = File(p.join(path, 'level.dat'));
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const FormatException();
    }
    final input = file.openSync();
    try {
      final length = input.lengthSync();
      if (length < 12 || length > 8 * 1024 * 1024) {
        throw const FormatException();
      }
      return _LevelReader(input.readSync(length));
    } finally {
      input.closeSync();
    }
  }

  int _take(int count) {
    if (count < 0 || count > bytes.length - offset) {
      throw const FormatException();
    }
    final start = offset;
    offset += count;
    return start;
  }

  int _byte() => bytes[_take(1)];
  int _short() => data.getUint16(_take(2), Endian.little);
  int _int() => data.getInt32(_take(4), Endian.little);
  String _text() {
    final start = _take(_short());
    return utf8.decode(Uint8List.sublistView(bytes, start, offset));
  }

  void _skip(int type, int depth) {
    if (depth > 64) throw const FormatException();
    const width = [0, 1, 2, 4, 8, 4, 8];
    switch (type) {
      case >= 1 && <= 6:
        _take(width[type]);
      case 7 || 11 || 12: // ByteArray / IntArray / LongArray
        _take(
          _int() *
              (type == 7
                  ? 1
                  : type == 11
                  ? 4
                  : 8),
        );
      case 8:
        _take(_short());
      case 9:
        final item = _byte();
        final count = _int();
        if (count < 0) throw const FormatException();
        if (item >= 1 && item <= 6) {
          _take(width[item] * count);
        } else {
          for (var i = 0; i < count; i++) {
            _skip(item, depth + 1);
          }
        }
      case 10:
        while (true) {
          final tag = _byte();
          if (tag == 0) break;
          _take(_short());
          _skip(tag, depth + 1);
        }
      default:
        throw const FormatException();
    }
  }

  void _start() {
    final format = _int(), size = _int();
    // Better on Bedrock 等旧版模板的版本 8 文件头将 8 字节头本身也计入长度。
    if (format <= 0 ||
        (size != bytes.length - 8 && !(format == 8 && size == bytes.length)) ||
        _byte() != 10) {
      throw const FormatException();
    }
    _take(_short());
  }

  void _visit(void Function(String, int, int, int) visit) {
    while (true) {
      final start = offset;
      final type = _byte();
      if (type == 0) break;
      final name = _text();
      final payload = offset;
      _skip(type, 0);
      visit(name, type, start, payload);
    }
    if (offset != bytes.length) throw const FormatException();
  }

  WorldMetadata read() {
    _start();
    var incomplete = false;
    var fromTemplate = false;
    String? id, version;
    _visit((name, type, start, payload) {
      if (type == 1 && name == 'HasUncompleteWorldFileOnDisk') {
        incomplete = bytes[payload] == 1;
      } else if (type == 1 &&
          (name == 'isFromWorldTemplate' || name == 'isFromLockedTemplate')) {
        fromTemplate = fromTemplate || bytes[payload] == 1;
      } else if (type == 8 && name == 'worldTemplateUUID') {
        final value = utf8.decode(
          Uint8List.sublistView(bytes, payload + 2, offset),
        );
        try {
          id = value == '00000000-0000-0000-0000-000000000000'
              ? null
              : parseId(value);
        } on Problem {
          id = null;
        }
      } else if (type == 8 && name == 'worldTemplateVersion') {
        final value = utf8.decode(
          Uint8List.sublistView(bytes, payload + 2, offset),
        );
        try {
          version = versionParts(value).join('.');
        } on Problem {
          version = null;
        }
      }
    });
    return WorldMetadata._(
      incomplete: incomplete,
      fromTemplate: fromTemplate,
      templateId: id,
      templateVersion: version,
    );
  }
}
