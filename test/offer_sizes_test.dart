import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/delivery.dart';
import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/offer_covers.dart';
import 'package:bedrock_manager/offer_sizes.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/widgets.dart' show Tap;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, bp, rp, third;
import 'offer_covers_test.dart' show sampleCover;

const _mb = 1024 * 1024;
const _host = 'https://content2.prod.catalog.playfab.com';

void main() {
  test('大小合计不把未知当成零，升降序稳定且未知置底', () {
    expect(totalMB([_mb, 2 * _mb, null]), '≥ 3.00 MB');
    expect(totalMB([null]), '大小未知');
    expect(libraryMB(4), '< 0.01 MB');
    final sizes = {'a': 2, 'b': null, 'c': 1, 'd': 2, 'e': null};
    final names = sizes.keys.toList();
    SizeOrder.largest.sort(names, (n) => sizes[n]);
    expect(names, ['a', 'd', 'c', 'b', 'e']);
    SizeOrder.smallest.sort(names, (n) => sizes[n]);
    expect(names, ['c', 'a', 'd', 'b', 'e']);
  });

  test('容量缓存只记摘要与字节数，跨启动、离线可用，附件或版本变化失效', () {
    final tmp = Directory.systemTemp.createTempSync('bd-mb-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    OfferSizeCache load() =>
        OfferSizeCache(tmp.path, '0123456789abcdef', '1.26.71');
    AccountOffer item({
      String rev = '1.0.0',
      String file = 'sample',
      String signature = 'value',
      bool offline = false,
    }) => AccountOffer.parse({
      'id': third,
      'name': 'My Private Title',
      'type': 'addon',
      'packIds': [rp],
      'packIdentity': [
        {'uuid': rp, 'type': 'resourcepack', 'version': rev},
      ],
      if (!offline)
        'files': [
          {'url': '$_host/$file.zip?sig=$signature', 'type': 'resourcebinary'},
        ],
    });
    load()
      ..remember(item(), 3 * _mb)
      ..save();
    final content = (tmp.listSync().single as File).readAsStringSync();
    for (final text in [
      'My Private Title',
      'sample',
      'sig',
      third,
      rp,
      _host,
    ]) {
      expect(content, isNot(contains(text)));
    }
    final book = load();
    expect(book.lookup(item(offline: true)), 3 * _mb);
    expect(book.lookup(item(signature: 'renewed')), 3 * _mb);
    expect(book.lookup(item(rev: '1.0.1')), isNull);
    expect(book.lookup(item(file: 'other')), isNull);
    book.clear();
    expect(load().lookup(item()), isNull);
  });

  test('整批请求去重、限制并发，漏一个附件时不显示局部字节数', () async {
    final urls = List.generate(25, (n) => Uri.parse('$_host/$n.zip'));
    var active = 0, calls = 0, max = 0;
    final headers = await attachmentHeads(
      [...urls, ...urls, Uri.parse('https://example.com/a.zip')],
      head: (uri) async {
        active++;
        if (active > max) max = active;
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 1));
        active--;
        return uri == urls.last ? null : _mb;
      },
    );
    expect(calls, 25);
    expect(max, inInclusiveRange(2, 6));
    expect(attachmentTotal(urls, headers), isNull);
    expect(attachmentTotal(urls.take(24), headers), 24 * _mb);
  });

  testWidgets('我的库首屏合计双包，排序与隐藏不下载，和已安装、世界共用隐藏状态', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('bd-size-view-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = p.join(tmp.path, 'Users', '123', 'games', 'com.mojang');
    final path = p.join(root, 'minecraftWorlds', 'abc');
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'level.dat')).writeAsStringSync('fixture');
    File(p.join(path, 'levelname.txt')).writeAsStringSync('测试存档');
    final layout = Layout.custom(root);
    Directory(layout.store!).createSync();
    final prefs = Preferences(p.join(tmp.path, 'app'))
      ..account = root
      ..world = path
      ..save();
    for (final id in [rp, bp]) {
      final dir = p.join(
        layout.store!,
        (id == rp ? Kind.resource : Kind.behavior).folder,
        id,
      );
      final doc = manifest(id, id == rp, dep: id == rp ? bp : rp);
      doc['header']['name'] = '本机双包';
      saveJson(p.join(dir, 'manifest.json'), doc);
      final data = File(p.join(dir, 'size.bin')).openSync(mode: FileMode.write);
      data.truncateSync(_mb);
      data.closeSync();
    }
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const channel = MethodChannel('blockdock/windows');
    final messenger = tester.binding.defaultBinaryMessenger;
    var syncs = 0, downloads = 0;
    final heads = <String>[];
    const cover = '$_host/cover.png';
    // 模拟上次运行已缓存的商城封面，不需要访问真实商城。
    await tester.runAsync(() async {
      final png = await sampleCover();
      final cache = OfferCovers(
        prefs.home,
        layout.key,
        fetch: (uri) async =>
            (status: 200, length: png.length, bytes: Stream.value(png)),
      );
      final bytes = await cache.load(
        AccountOffer.parse({
          'id': third,
          'packIds': [third],
          'thumbnail': cover,
          'type': 'addon',
          'packIdentity': [
            {'uuid': third, 'type': 'resourcepack', 'version': '1.0.0'},
          ],
        }),
        online: true,
        saved: true,
      );
      expect(bytes, isNotNull);
      cache.dispose();
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'marketplace') return null;
      final op = call.arguments.first;
      if (op == 'sync') syncs++;
      if (call.arguments.first == 'renewSession') {
        return jsonEncode({'phase': 'ready', 'saved': true, 'renewable': true});
      }
      final attach = op == 'attach';
      return jsonEncode({
        'phase': attach ? 'cached' : 'done',
        'name': '模拟',
        'appId': third,
        'version': '1.26.71',
        'saved': true,
        'renewable': attach,
        'cachedAt': 1,
        'purchases': [
          {
            'id': 'edition',
            'type': 'Durable',
            'name': 'Minecraft for Windows Deluxe Japan Durable 2.0',
            'packIds': [bp, rp],
          },
          {
            'id': bp,
            'type': 'addon',
            'name': 'A 本机',
            'packIds': [rp, bp],
            'packIdentity': [
              {'uuid': rp, 'type': 'resourcepack', 'version': '1.0.3'},
              {'uuid': bp, 'type': 'behaviorpack', 'version': '1.0.3'},
            ],
            'files': [
              {'url': '$_host/local.zip', 'type': 'resourcebinary'},
            ],
          },
          {
            'id': third,
            'type': 'addon',
            'name': 'B 未下载',
            if (!attach) 'thumbnail': cover,
            'packIds': [third],
            'packIdentity': [
              {'uuid': third, 'type': 'resourcepack', 'version': '1.0.0'},
            ],
            'files': [
              {'url': '$_host/one.zip', 'type': 'resourcebinary'},
              {'url': '$_host/two.zip', 'type': 'behaviorpack'},
              {'url': '$_host/three.zip', 'type': 'skinbinary'},
            ],
          },
        ],
      });
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> waitFor(String text) async {
      for (
        var i = 0;
        i < 110 && find.text(text).hitTestable().evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 55)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(text).hitTestable(), findsWidgets, reason: text);
      await tester.pumpAndSettle();
    }

    Future<void> press(Finder f) async {
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }

    Future<void> hide(String name) async {
      final row = find
          .ancestor(of: find.text(name), matching: find.byType(Tap))
          .first;
      await press(find.descendant(of: row, matching: find.byTooltip('更多操作')));
      await press(find.text('隐藏模组'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }

    Future<void> openLibrary() async {
      await tester.tap(find.text('账户与商店').first);
      await tester.pump();
      await waitFor('下载并安装');
    }

    await tester.pumpWidget(
      BlockDock(
        dataHome: prefs.home,
        contentLength: (uri) async {
          heads.add(uri.path);
          return uri.path == '/one.zip' ? 3 * _mb : 4 * _mb;
        },
        fetchContent: (uri) async {
          downloads++;
          throw StateError('不应下载');
        },
      ),
    );
    await waitFor('本机双包');
    await openLibrary();
    expect(heads, unorderedEquals(['/one.zip', '/two.zip']));
    expect(find.text('我的库 2'), findsOneWidget);
    expect(find.text('9.00 MB'), findsNothing);
    expect(find.byTooltip(RegExp(r'^9\.00 MB\n')), findsOneWidget);
    expect(find.text('2.00 MB'), findsOneWidget);
    expect(find.text('7.00 MB'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d+ 个包$')), findsNothing);
    void firstIs(String a, String b) => expect(
      tester.getTopLeft(find.text(a)).dy,
      lessThan(tester.getTopLeft(find.text(b)).dy),
    );
    await press(find.byTooltip('按容量从大到小'));
    firstIs('B 未下载', 'A 本机');
    final image = find.byWidgetPredicate(
      (w) => w is Image && w.image is MemoryImage,
    );
    void checkCover() {
      expect(image, findsOneWidget);
      expect(tester.getSize(image), const Size(45, 45));
      expect(
        (tester.getCenter(image).dy - tester.getCenter(find.text('B 未下载')).dy)
            .abs(),
        lessThan(23),
      );
    }

    for (var i = 0; i < 50 && image.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    checkCover();
    await press(find.byTooltip('按容量从小到大'));
    firstIs('A 本机', 'B 未下载');
    checkCover();
    await press(find.byTooltip('恢复默认排序'));
    tester.view.physicalSize = const Size(880, 540);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('7.00 MB').hitTestable(), findsOneWidget);
    expect(find.byTooltip('查看已隐藏的模组').hitTestable(), findsOneWidget);
    final query = find.byType(TextField);
    await tester.enterText(query, 'B 未下载');
    await tester.pumpAndSettle();
    expect(find.text('7.00 MB'), findsOneWidget);
    expect(find.byTooltip(RegExp(r'^7\.00 MB\n')), findsOneWidget);
    expect(find.text('我的库 2'), findsOneWidget);
    expect(find.text('A 本机'), findsNothing);
    await tester.enterText(query, '');
    tester.view.physicalSize = const Size(1280, 820);
    await tester.pumpAndSettle();
    await hide('B 未下载');
    expect(Preferences.load(prefs.home).hidden, contains(third));
    expect(find.text('B 未下载'), findsNothing);
    expect(find.text('2.00 MB'), findsOneWidget);
    expect(find.byTooltip(RegExp(r'^2\.00 MB\n')), findsOneWidget);
    expect(find.text('我的库 1'), findsOneWidget);
    await press(find.byTooltip('查看已隐藏的模组'));
    expect(find.text('B 未下载'), findsOneWidget);
    await press(find.byTooltip('返回我的库'));
    await press(find.text('已安装 1'));
    expect(find.text('已隐藏 1'), findsOneWidget);
    await press(find.byTooltip('查看已隐藏的模组'));
    expect(find.text('B 未下载'), findsOneWidget);
    await press(find.text('返回模组库'));
    expect(find.text('B 未下载'), findsNothing);
    expect(find.text('已隐藏 1'), findsOneWidget);
    await press(find.byTooltip('查看已隐藏的模组'));
    expect(find.text('B 未下载'), findsOneWidget);
    await press(find.byTooltip('取消隐藏'));
    expect(Preferences.load(prefs.home).hidden, isEmpty);
    await press(find.byTooltip('返回模组库'));
    await press(find.text('市场'));
    await press(find.text('查看我的库'));
    expect(syncs, 1);
    expect(find.text('B 未下载'), findsOneWidget);
    await hide('A 本机');
    expect(Preferences.load(prefs.home).hidden, unorderedEquals([rp, bp]));
    expect(find.text('已隐藏 1'), findsOneWidget);
    await press(find.text('其它'));
    expect(find.textContaining('Durable'), findsNothing);
    await press(find.byTooltip('查看已隐藏的模组'));
    expect(find.text('A 本机'), findsOneWidget);
    expect(find.textContaining('Durable'), findsNothing);
    expect(find.byTooltip('取消隐藏'), findsOneWidget);
    await press(find.byTooltip('返回我的库'));
    await press(find.text('已安装 0'));
    expect(find.text('本机双包'), findsNothing);
    await press(find.byTooltip('查看已隐藏的模组'));
    expect(find.text('本机双包'), findsOneWidget);
    await press(find.text('返回模组库'));
    expect(find.text('本机双包'), findsNothing);
    await press(find.byTooltip('查看已隐藏的模组'));
    await press(find.byTooltip('取消隐藏'));
    expect(Preferences.load(prefs.home).hidden, isEmpty);
    await press(find.byTooltip('返回模组库'));
    expect(find.text('本机双包'), findsOneWidget);
    expect(syncs, 1);
    await openLibrary();
    expect(syncs, 1);
    expect(find.text('我的库 2'), findsOneWidget);
    expect(find.text('9.00 MB'), findsNothing);
    expect(find.byTooltip(RegExp(r'^9\.00 MB\n')), findsOneWidget);
    expect(heads, hasLength(2));
    expect(downloads, 0);
    expect(World.read(path).config.length, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
