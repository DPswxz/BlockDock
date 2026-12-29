import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp;

void main() {
  for (final mode in ['普通登录', '临时登录', '无效应用', '取消登录', '异常地址']) {
    testWidgets('发行版登录 · $mode', (tester) async {
      final temp = Directory.systemTemp.createTempSync('blockdock-signin-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final root = p.join(temp.path, 'com.mojang');
      final world = p.join(root, 'minecraftWorlds', 'demo');
      Directory(world).createSync(recursive: true);
      File(p.join(world, 'level.dat')).writeAsStringSync('fixture');
      File(p.join(world, 'levelname.txt')).writeAsStringSync('示例世界');
      final prefs = Preferences(p.join(temp.path, 'settings'))
        ..account = root
        ..world = world
        ..save();
      final override = File(p.join(prefs.home, 'public-client-id.txt'));
      if (mode == '临时登录') override.writeAsStringSync(rp);
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1240, 780);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('blockdock/windows');
      final messages = tester.binding.defaultBinaryMessenger;
      final browsers = <String>[];
      final logins = <List<Object?>>[];
      messages.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'openBrowser') {
          browsers.add(call.arguments as String);
          return null;
        }
        if (call.method != 'marketplace') return null;
        final args = List<Object?>.from(call.arguments);
        if (args.first == 'begin' || args.first == 'remember') {
          logins.add(args);
          return jsonEncode({'phase': 'starting'});
        }
        if (args.first == 'state') {
          return jsonEncode({
            'phase': 'prompt',
            'page': mode == '异常地址' ? 'other' : 'device',
            'code': 'LOCALTEST',
          });
        }
        return jsonEncode({'phase': 'idle'});
      });
      addTearDown(() => messages.setMockMethodCallHandler(channel, null));
      Future<void> tap(String value) async {
        await tester.tap(find.text(value).hitTestable().first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 360));
      }

      Future<void> waitUntilReady(String label) async {
        for (
          var i = 0;
          i < 120 && find.text(label).hitTestable().evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(find.text(label).hitTestable(), findsWidgets);
      }

      await tester.pumpWidget(
        BlockDock(
          dataHome: prefs.home,
          publicClientId: mode == '无效应用' ? 'invalid' : bp,
        ),
      );
      await waitUntilReady('示例世界');
      await tap('账户与商店');
      await waitUntilReady('登录微软账号');
      await tap('登录微软账号');
      expect(browsers, isEmpty);
      expect(logins, isEmpty);
      if (mode == '无效应用') {
        expect(find.byType(TextFormField), findsNWidgets(2));
        expect(find.text('应用 ID 从哪里获取？'), findsOneWidget);
        expect(find.text('用默认浏览器登录'), findsNothing);
      } else {
        expect(find.byType(TextFormField), findsNothing);
        expect(find.text('应用 ID 从哪里获取？'), findsNothing);
        if (mode == '临时登录') {
          await tap('高级设置');
          expect(find.byType(TextFormField), findsNWidgets(2));
          await tester.enterText(
            find.byType(TextFormField).last,
            'bad-version',
          );
          await tap('使用默认登录');
          await tap('加密保存登录，自动续期并缓存商城清单');
        }
        await tap('用默认浏览器登录');
        expect(logins.single, [
          mode == '临时登录' ? 'begin' : 'remember',
          bp,
          '1.26.71',
        ]);
        if (mode == '取消登录') await tap('取消登录');
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 590));
        }
        if (mode == '异常地址' || mode == '取消登录') {
          expect(browsers, isEmpty);
        } else {
          expect(browsers, ['device']);
          expect(find.text('LOCALTEST'), findsOneWidget);
          expect(find.text('用默认浏览器验证'), findsOneWidget);
        }
        if (mode == '临时登录') {
          expect(override.readAsStringSync(), rp);
        } else {
          expect(override.existsSync(), isFalse);
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
