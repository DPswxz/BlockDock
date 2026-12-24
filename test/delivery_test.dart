import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/delivery.dart';
import 'package:bedrock_manager/installer.dart';
import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, bp, rp, third, zip;

const version = '1.26.71';
const url = 'https://files.minecraft.net/test.mcaddon?sig=private';
Json item({String link = url, List<String> ids = const [bp, rp]}) => {
  'id': third,
  'type': 'addon',
  'name': '模拟农场',
  'packIds': ids,
  'listed': true,
  'files': [
    {'url': link, 'min': '1.25.0', 'max': '1.26.71'},
  ],
};
CatalogDelivery delivery() => CatalogDelivery.read(item(), version);

void main() {
  late Layout layout;
  late Directory temp;
  late List<int> content;
  List<int> pack(String id, bool resource) => zip({
    'manifest.json': utf8.encode(
      jsonEncode(manifest(id, resource, dep: resource ? bp : rp)),
    ),
    'contents.json': [1, 3, 5],
    'signatures.json': [2, 4, 6],
  });
  setUp(() {
    temp = Directory.systemTemp.createTempSync('bd-delivery-test-');
    layout = Layout(
      temp.path,
      p.join(temp.path, 'shared'),
      '测试',
      store: (Directory(p.join(temp.path, 'premium_cache'))..createSync()).path,
    );
    content = zip({'a.mcpack': pack(bp, false), 'b.mcpack': pack(rp, true)});
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('只认目录文件和指定版本，忽略缩略图、过期版本和陌生主机', () {
    expect(delivery().available, isTrue);
    expect(CatalogDelivery.read(item(), '1.26.72').available, isFalse);
    expect(CatalogDelivery.read(item(), '1.24.99').available, isFalse);
    for (final link in [
      'https://files.minecraft.net/preview.png',
      'https://files.minecraft.net.invalid/pack.mcaddon',
      'https://files.minecraft.net@invalid.example/pack.mcaddon',
      'https://localhost/pack.mcaddon',
      'https://files.minecraft.net:444/pack.mcaddon',
      'http://files.minecraft.net/pack.mcaddon',
      'minecraft://openStore?showStoreOffer=1234',
    ]) {
      expect(
        CatalogDelivery.read(item(link: link), version).available,
        isFalse,
      );
    }
    expect(AccountOffer.parse(item(ids: [])).direct, isFalse);
    expect(AccountOffer.parse({...item(), 'listed': false}).direct, isFalse);
    expect(AccountOffer.parse({...item(), 'files': []}).direct, isFalse);
    expect(AccountOffer.parse({...item(), 'type': 'skinpack'}).direct, isFalse);
  });

  test('只有本次登录的清单能发起直装，刷新失败、换号或退出均失效', () async {
    final market = MarketSession(
      call: (op, _, _) async => op == 'begin'
          ? {
              'phase': 'done',
              'purchases': [item()],
            }
          : {'phase': 'error', 'message': '失败'},
    );
    addTearDown(market.dispose);
    await market.login(bp, version);
    final offer = market.offers.single;
    expect(market.canDownload(offer), isTrue);
    expect(market.canDownload(AccountOffer.parse(item())), isFalse);
    await market.refresh();
    expect(market.canDownload(offer), isFalse);
    await market.login(rp, version);
    expect(market.canDownload(offer), isFalse);
    final second = market.offers.single;
    await market.logout();
    expect(market.canDownload(second), isFalse);
  });

  test('分片下载嵌套双包，原样保留签名，不改世界或覆盖原有文件', () async {
    late String path;
    var finished = 0;
    final result = await CatalogTransfer().run(
      delivery(),
      fetch: (uri) async {
        expect(uri.toString(), url);
        return (
          status: 200,
          length: content.length,
          bytes: Stream.fromIterable([
            content.take(2).toList(),
            content.skip(2).toList(),
          ]),
        );
      },
      progress: (index, count, bytes, total) {
        finished = bytes;
      },
      install: (files) async {
        path = files.single;
        return installCatalog(layout, files, {bp, rp});
      },
    );
    expect(finished, content.length);
    expect(File(path).existsSync(), isFalse);
    expect(result.map((p) => p.kind).toSet(), {Kind.behavior, Kind.resource});
    expect(
      result.every((p) => p.source == Source.market && p.protected),
      isTrue,
    );
    expect(
      File(p.join(result.first.path!, 'signatures.json')).readAsBytesSync(),
      [2, 4, 6],
    );
    expect(
      File(p.join(result.first.path!, 'contents.json')).readAsBytesSync(),
      [1, 3, 5],
    );
    expect(Directory(layout.shared).existsSync(), isFalse);
    expect(Directory(layout.worlds).existsSync(), isFalse);
    final local = layout.scan(null);
    expect(local.packs.length, 2);
    final current = File(p.join(result.first.path!, 'sentinel'))
      ..writeAsStringSync('keep');
    final again = File(p.join(temp.path, 'again.zip'))
      ..writeAsBytesSync(content);
    expect(installCatalog(layout, [again.path], {rp, bp}), isEmpty);
    expect(current.readAsStringSync(), 'keep');
  });

  test('缺失配套包、标识不符和越界路径都不写入目标目录', () {
    for (final archive in [
      pack(bp, false),
      zip({'wrong.mcpack': pack(third, false)}),
      zip({
        '../other.txt': [1],
      }),
      zip({
        'a.exe': [2],
        'a.mcaddon': content,
      }),
    ]) {
      final f = File(p.join(temp.path, 'bad.zip'))..writeAsBytesSync(archive);
      expect(
        () => installCatalog(layout, [f.path], {rp, bp}),
        throwsA(isA<Problem>()),
      );
      expect(Directory(layout.store!).listSync(), isEmpty);
    }
  });
  test('重定向、拒绝访问、内容截断和伪装网页不会触发安装，也不回显签名链接', () async {
    for (final code in [302, 403, 404, 200, 206, 500, 0]) {
      var placed = false;
      final transfer = CatalogTransfer();
      final result = transfer.run(
        delivery(),
        progress: (_, _, _, _) {},
        install: (paths) async {
          placed = true;
        },
        fetch: (uri) async {
          if (code == 500) throw HttpException('private', uri: uri);
          return (
            status: code == 0 ? 200 : code,
            length: content.length + 1,
            bytes: Stream.value(code == 0 ? utf8.encode('html') : content),
          );
        },
      );
      await expectLater(
        result,
        throwsA(
          isA<Problem>().having(
            (e) => e.message,
            '错误信息',
            isNot(contains('private')),
          ),
        ),
      );
      expect(placed, isFalse);
    }
  });
  test('下载中取消，丢弃临时文件，不触发安装', () async {
    final transfer = CatalogTransfer();
    var placed = false;
    await expectLater(
      transfer.run(
        delivery(),
        progress: (_, _, _, _) => transfer.cancel(),
        fetch: (uri) async =>
            (status: 200, length: content.length, bytes: Stream.value(content)),
        install: (files) async {
          placed = true;
        },
      ),
      throwsA(isA<DownloadCancelled>()),
    );
    expect(placed, isFalse);
  });
}
