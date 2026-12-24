import 'dart:io';

import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/world_writer.dart';

void main() {
  final root = Directory('artifacts').absolute.createTempSync('offline-');
  final l = Layout(root.path, root.path, '离线验证');
  final a = NewWorld(
    name: '生存小屋',
    seed: -9223372036854775807,
    packs: StackSet(),
  ).create(l);
  final b = NewWorld(
    name: '创造平坦',
    seed: 9191,
    creative: true,
    flat: true,
    difficulty: 0,
    packs: StackSet(),
  ).create(l);
  saveJson('artifacts/worlds.json', [a, b]);
}
