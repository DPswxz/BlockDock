import 'package:bedrock_manager/i18n.dart';

import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, bp, rp, third;

void main() {
  test('三语模板保留参数，生成的文本不继续替换用户数据', () {
    addTearDown(() => appLanguage = 'zh');
    final slot = RegExp(r'\{\d+\}');
    List<String> args(String s) =>
        slot.allMatches(s).map((m) => m[0]!).toList()..sort();
    for (final e in translations.entries) {
      for (final t in [e.value.$1, e.value.$2]) {
        expect(t.trim(), isNotEmpty, reason: e.key);
        expect(args(t), args(e.key), reason: e.key);
      }
    }
    appLanguage = 'en';
    expect(tr('「{0}」已安装', ['my {1} 世界']), 'Installed my {1} 世界');
    expect(
      nativeText('请求过于频繁，请稍后再试。（HTTP 429）'),
      contains('Too many requests'),
    );
  });

  testWidgets('语言切换保留编辑状态、用户名称和重新启动时的偏好', (tester) async {
    final dir = Directory.systemTemp.createTempSync('blockdock-ui-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final root = p.join(dir.path, 'com.mojang');
    final path = p.join(root, 'minecraftWorlds', 'abc');
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'level.dat')).writeAsStringSync('fixture');
    File(p.join(path, 'levelname.txt')).writeAsStringSync('测试存档');
    for (final id in [bp, rp, third]) {
      final type = id == rp ? Kind.resource : Kind.behavior;
      final data = manifest(
        id,
        id == rp,
        dep: id == third
            ? null
            : id == bp
            ? rp
            : bp,
      );
      data['header']['name'] = id == bp
          ? 'A 农场'
          : id == rp
          ? 'B 模型'
          : 'C 整理';
      saveJson(p.join(root, type.folder, id, 'manifest.json'), data);
    }
    final prefs = Preferences(p.join(dir.path, 'settings'))
      ..account = root
      ..world = path
      ..save();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 780);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    addTearDown(() => appLanguage = 'zh');
    Future<void> start() async {
      await tester.pumpWidget(BlockDock(dataHome: prefs.home));
      for (var i = 0; i < 120 && find.text('测试存档').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pumpAndSettle();
      expect(find.text('测试存档'), findsNWidgets(2));
    }

    Future<void> tap(String label) async {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
    }

    await start();
    await tap('启用');
    for (final code in ['ja', 'en', 'zh', 'en']) {
      await tap(languageNames[appLanguage]!);
      await tap(languageNames[code]!);
      expect(appLanguage, code);
      final market = code == 'en'
          ? 'Marketplace'
          : code == 'ja'
          ? 'マーケット'
          : '市场';
      final external = code == 'en' ? 'External' : '外部';
      expect(find.text(market), findsWidgets);
      expect(find.text(external), findsWidgets);
      expect(Source.market.badgeLabel, market);
      expect(Source.local.badgeLabel, external);
      expect(Source.development.badgeLabel, startsWith('$external · '));
      expect(find.text(tr('账户与商店')), findsOneWidget);
      expect(find.text(tr('撤销')), findsWidgets);
      expect(find.text('测试存档'), findsNWidgets(2));
      for (final width in [960.0, 1120.0, 1360.0]) {
        tester.view.physicalSize = Size(width, width < 1100 ? 620 : 800);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(const SizedBox());
    appLanguage = 'zh';
    await start();
    expect(appLanguage, 'en');
    expect(find.text('Worlds'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
