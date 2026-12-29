import 'dart:io';

import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/sizes.dart';
import 'package:bedrock_manager/storage.dart';

void main() {
  for (final layout in Layout.detect()) {
    for (final world in layout.listWorlds()) {
      final lib = layout.scan(world);
      final groups = Mods(lib, include: [world.config]);
      final t = Stopwatch()..start();
      final sizes = scanSizes([for (final x in lib.packs) x.path!]);
      stdout.writeln(
        '${world.name} · ${groups.list.length} 组 · 大小扫描 ${t.elapsedMilliseconds}ms · ${lib.warnings} · 资源包 ${world.config[Kind.resource].length} · 行为包 ${world.config[Kind.behavior].length}',
      );
      for (final m in groups.list) {
        stdout.writeln(
          '${m.used(world.config) ? '+' : ' '} ${m.type} ${m.source.label} ${m.name}  ${sizeText(m.bytes(sizes))}',
        );
      }
      stdout.writeln(
        '商店组数 ${groups.list.where((x) => x.source == Source.market).length}',
      );
    }
  }
}
