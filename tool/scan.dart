import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/model.dart';

import 'dart:io';

void main() {
  stdout.writeln('正在运行：${gameRunning()}');
  for (final l in Layout.detect()) {
    stdout.writeln(
      '${l.title} • 共享目录内置包数：${l.scan(null, includeStore: false).packs.length}',
    );
    for (final w in l.listWorlds()) {
      final lib = l.scan(w);
      stdout.writeln(
        '${w.name} / ${w.config.length} / ${lib.packs.length}  ${w.error ?? ''} ${lib.warnings} ${lib.issues(w.config)}',
      );
      for (final k in Kind.values) {
        for (final r in w.config[k]) {
          final pack = lib.lookup(k, r);
          stdout.writeln(
            '${pack.name}   ${pack.source.label}   ${r.sub ?? ''}',
          );
        }
      }
    }
  }
}
