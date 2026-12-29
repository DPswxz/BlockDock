import 'i18n.dart';

import 'dart:io';

import 'package:path/path.dart' as p;

import 'model.dart';
import 'storage.dart';
import 'trash.dart';

/// 仅记录游戏曾提及、在相应位置又找不到该版本的包。无法据此判断所有权。
class PastPack {
  final String id, version;
  final Kind kind;
  PackText _text;
  String get name {
    final value = _text.value;
    return value.isEmpty ? tr("未知包  {0}", [id.substring(0, 8)]) : value;
  }

  final Set<String> worlds = {};

  PastPack(this.id, this.version, this.kind, this._text);
}

/// 已下载列表仍由模组库提供，这里只处理本机未安装的内容。
class Shelf {
  final List<TrashItem> restorable;
  final List<PastPack> missing;
  final List<LocalizedText> _warnings;
  List<String> get warnings =>
      {for (final warning in _warnings) warning.value}.toList();
  const Shelf(this.restorable, this.missing, this._warnings);
  static const empty = Shelf([], [], []);

  static Shelf scan(
    Layout layout,
    Preferences prefs,
    List<World> worlds,
    Library library,
  ) {
    final warnings = <LocalizedText>[];
    final restorable = <TrashItem>[];
    final past = <String, PastPack>{};
    final known = <String>{
      for (final pack in library.packs)
        if (pack.source != Source.world && pack.source != Source.template)
          pack.key,
    };
    final installed = library.packs
        .where((x) => x.source.origin != null)
        .map((x) => x.id)
        .toSet();
    try {
      for (final item in TrashItem.list(layout, prefs, warnings: warnings)) {
        if (layout.store == null ||
            item.parts.any(
              (pack) =>
                  pack.source != Source.market || installed.contains(pack.id),
            )) {
          continue;
        }
        var ok = true;
        for (var i = 0; i < item.parts.length; i++) {
          final part = item.parts[i];
          final target = p.join(
            layout.store!,
            part.kind.folder,
            item.origins[i],
          );
          checkUnder(layout.store!, target);
          if (FileSystemEntity.typeSync(target, followLinks: false) !=
              FileSystemEntityType.notFound) {
            ok = false;
          }
        }
        if (ok) {
          restorable.add(item);
          known.addAll(item.parts.map((pack) => pack.key));
        }
      }
    } catch (e) {
      warnings.add(LocalizedText("有回收站记录无法读取。{0}", [scanError(e)]));
    }
    for (final world in worlds) {
      final local = <String>{};
      // 对世界自带包仅使用其所在世界来判断缺失。
      for (final kind in Kind.values) {
        try {
          for (final d in dirs(p.join(world.path, kind.folder))) {
            if (!File(p.join(d.path, 'manifest.json')).existsSync()) continue;
            try {
              local.add(Pack.read(d.path, kind, Source.world).key);
            } catch (_) {
              warnings.add(
                LocalizedText("「{0}」有{1}清单无法读取", [world.name, kind.labelText]),
              );
            }
          }
        } catch (_) {
          warnings.add(
            LocalizedText("无法检查「{0}」的{1}", [world.name, kind.labelText]),
          );
        }
      }
      for (final t in WorldTemplate.matching(layout, world, warnings)) {
        local.addAll(t.packs(warnings).map((pack) => pack.key));
      }
      void remember(String id, String version, Kind kind, PackText text) {
        final key = '$id@$version';
        if (known.contains(key) || local.contains(key)) return;
        final rec = past.putIfAbsent(
          key,
          () => PastPack(id, version, kind, const PackText('')),
        );
        rec._text = rec._text.withFallback(text);
        rec.worlds.add(world.name);
      }

      for (final kind in Kind.values) {
        final path = p.join(world.path, 'world_${kind.code}_pack_history.json');
        if (File(path).existsSync()) {
          try {
            checkUnder(world.path, path);
            for (final row in readObject(path)['packs'] as List) {
              try {
                remember(
                  parseId(row['uuid']),
                  versionParts(row['version']).join('.'),
                  kind,
                  PackText.fromJson(row['name']),
                );
              } catch (_) {
                warnings.add(
                  LocalizedText("「{0}」存在无效的{1}历史条目", [
                    world.name,
                    kind.labelText,
                  ]),
                );
              }
            }
          } catch (_) {
            warnings.add(
              LocalizedText("「{0}」的{1}历史不可读", [world.name, kind.labelText]),
            );
          }
        }
        for (final ref in world.config[kind]) {
          remember(
            ref.id,
            ref.version,
            kind,
            library.nameTexts[ref.id] ?? const PackText(''),
          );
        }
      }
    }
    return Shelf(
      restorable,
      past.values.toList()..sort((a, b) => a.name.compareTo(b.name)),
      warnings,
    );
  }
}
