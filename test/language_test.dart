import 'package:bedrock_manager/i18n.dart';

import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, bp, rp, third;

void main() {
  test('内置三语字段用双空格分隔，保留名称中的点和版本号', () {
    addTearDown(() => appLanguage = 'zh');
    final separator = RegExp(r'[·∙⋅‧⸱]|\s[•・･.．]\s');
    for (final entry in translations.entries) {
      for (final text in [entry.key, entry.value.$1, entry.value.$2]) {
        expect(text, isNot(matches(separator)), reason: text);
      }
    }
    const name = 'Save · Alpha v1.6.29';
    for (final (language, label) in const [
      ('zh', '当前世界'),
      ('en', 'World'),
      ('ja', 'ワールド'),
    ]) {
      appLanguage = language;
      expect(tr('当前世界  {0}', [name]), '$label  $name');
    }
  });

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
      expect(
        e.value.$1,
        isNot(matches(RegExp(r'[\u3400-\u9fff]'))),
        reason: e.key,
      );
    }
    appLanguage = 'en';
    expect(tr('「{0}」已安装', ['my {1} 世界']), 'Installed my {1} 世界');
    expect(
      nativeText('请求过于频繁，请稍后再试。（HTTP 429）'),
      contains('Too many requests'),
    );
  });

  for (final (system, expected) in const [
    (Locale('zh', 'CN'), 'zh'),
    (
      Locale.fromSubtags(
        languageCode: 'zh',
        scriptCode: 'Hant',
        countryCode: 'TW',
      ),
      'zh',
    ),
    (Locale('ja', 'JP'), 'ja'),
    (Locale('en', 'GB'), 'en'),
    (Locale('fr', 'FR'), 'en'),
  ]) {
    testWidgets('首次启动按 $system 设置界面和标题，之后保留 $expected', (tester) async {
      final dir = Directory.systemTemp.createTempSync('bd-language-');
      addTearDown(() => dir.deleteSync(recursive: true));
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      addTearDown(() => appLanguage = 'zh');
      tester.view.physicalSize = const Size(1240, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final root = p.join(dir.path, 'com.mojang');
      final world = p.join(root, 'minecraftWorlds', 'test');
      Directory(world).createSync(recursive: true);
      File(p.join(world, 'level.dat')).writeAsStringSync('fixture');
      File(p.join(world, 'levelname.txt')).writeAsStringSync('Fixture World');
      final prefs = Preferences(p.join(dir.path, 'data'))
        ..account = root
        ..world = world
        ..save();
      final language = p.join(prefs.home, 'language.json');
      final titles = <String>[];
      const channel = MethodChannel('blockdock/windows');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'language') titles.add(call.arguments as String);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      Future<void> boot(Locale locale) async {
        tester.platformDispatcher.localeTestValue = locale;
        await tester.pumpWidget(BlockDock(dataHome: prefs.home));
        for (
          var i = 0;
          i < 100 && find.text('Fixture World').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 45)),
          );
          await tester.pump(const Duration(milliseconds: 65));
        }
        await tester.pumpAndSettle();
        expect(find.text('Fixture World'), findsWidgets);
        expect(readObject(language)['language'], expected);
        expect(appLanguage, expected);
        expect(titles.last, expected);
        expect(
          tester
              .widget<MaterialApp>(find.byType(MaterialApp))
              .locale
              ?.languageCode,
          expected,
        );
        expect(find.text(languageNames[expected]!), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }

      expect(File(language).existsSync(), isFalse);
      await boot(system);
      await boot(expected == 'ja' ? const Locale('en') : const Locale('ja'));
    });
  }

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
      final folder = p.join(root, type.folder, id);
      data['header']['name'] = id == third ? 'C 整理' : 'pack.name';
      saveJson(p.join(folder, 'manifest.json'), data);
      if (id != third) {
        for (final e in const {
          'zh_CN': 'A 农场',
          'en_US': 'A Farm',
          'ja_JP': 'A 農場',
        }.entries) {
          File(p.join(folder, 'texts', '${e.key}.lang'))
            ..createSync(recursive: true)
            ..writeAsStringSync('pack.name=${e.value}');
        }
      }
    }
    final prefs = Preferences(p.join(dir.path, 'settings'))
      ..account = root
      ..world = path
      ..save();
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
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
      expect(
        find.text(const {'zh': 'A 农场', 'en': 'A Farm', 'ja': 'A 農場'}[code]!),
        findsWidgets,
      );
      expect(find.text('C 整理'), findsWidgets);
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
      expect(Source.development.badgeLabel, startsWith('$external  '));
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
    expect(find.text('A Farm'), findsWidgets);
    expect(find.text('Worlds'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
