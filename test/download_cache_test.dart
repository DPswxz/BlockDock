import 'dart:io';

import 'package:bedrock_manager/delivery.dart';
import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, zip;

void main() {
  late Directory temp;
  late DownloadCache cache;
  late List<String> requests;
  final bytes = zip({
    'demo/manifest.json': [1, 2, 3, 4],
  });
  setUp(() {
    temp = Directory.systemTemp.createTempSync('bd-cache-test-');
    cache = DownloadCache(temp.path);
    requests = [];
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<CacheRequest> request({
    String account = 'a',
    String version = '1.2.3',
    String directory = 'layout',
    String token = 'private',
    String content = 'first',
    bool pair = false,
    bool noId = false,
  }) async {
    final session = MarketSession(
      call: (_, _, _) async => {
        'phase': 'done',
        'cacheScope': account * 64,
        'purchases': [
          {
            'name': '测试商品',
            'id': third,
            'type': 'addon',
            'packIds': [bp, if (pair) rp],
            'packIdentity': [
              {'uuid': bp, 'type': 'behaviorpack', 'version': version},
              if (pair)
                {'uuid': rp, 'type': 'resourcepack', 'version': version},
            ],
            'files': [
              {
                'url': 'https://cdn.playfab.com/a.zip?sig=$token',
                if (!noId) 'contentId': content,
              },
              if (pair)
                {
                  'url': 'https://cdn.playfab.com/b.zip?sig=$token',
                  'contentId': 'second',
                },
            ],
          },
        ],
      },
    );
    await session.login(bp, '1.26.71');
    final item = session.offers.single;
    final response = session.cacheRequest(item, directory);
    session.dispose();
    return response;
  }

  Future<List<int>> run(
    DownloadSelection chosen, {
    bool failInstall = false,
    bool failSecond = false,
    List<int>? data,
    int? expected,
  }) async {
    return CatalogTransfer().run(
      chosen.request.delivery,
      cache: chosen,
      progress: (_, _, _, _) {},
      fetch: (url) async {
        requests.add(url.path);
        final value = data ?? bytes;
        final status = failSecond && url.path == '/b.zip' ? 503 : 200;
        return (
          status: status,
          length: expected ?? value.length,
          bytes: Stream.value(value),
        );
      },
      install: (files) async {
        if (failInstall) throw Problem('模拟写入失败');
        return [for (final path in files) File(path).lengthSync()];
      },
    );
  }

  test('安装失败后重建会话，签名地址变化仍零下载，账号、版本、附件、目录分别隔离', () async {
    final chosen = await cache.inspect(await request());
    await expectLater(run(chosen, failInstall: true), throwsA(isA<Problem>()));
    expect(cache.usage(), (count: 1, bytes: bytes.length));
    final disk = DownloadCache(temp.path);
    final hit = await disk.inspect(await request(token: 'rotated'));
    expect(hit.allCached, isTrue);
    expect(hit.remaining.files, isEmpty);
    expect(await run(hit), [bytes.length]);
    expect(requests, ['/a.zip']);
    for (final req in [
      await request(account: 'b'),
      await request(directory: 'other'),
      await request(version: '1.2.4'),
      await request(content: 'changed'),
    ]) {
      expect((await disk.inspect(req)).cachedCount, 0);
    }
    final file = temp.listSync(recursive: true).whereType<File>().single;
    expect(
      p.basename(file.path),
      matches(RegExp(r'^[a-f0-9]{64}-[a-f0-9]{64}\.zip$')),
    );
    expect(file.readAsBytesSync(), bytes);
  });
  test('没有附件 ID 时使用路径和包版本，强制重下仍需显式选择', () async {
    await run(await cache.inspect(await request(noId: true)));
    final req = await request(noId: true, token: 'changed');
    expect((await cache.inspect(req)).allCached, isTrue);
    final forced = await cache.inspect(req, ignore: true);
    expect(forced.remaining.files.length, 1);
    expect(requests.length, 1);
    await run(forced);
    expect(requests.length, 2);
    expect(cache.usage().count, 1);
  });
  test('第二个附件失败，重试只请求缺少的附件并保持安装顺序', () async {
    final req = await request(pair: true);
    await expectLater(
      run(await cache.inspect(req), failSecond: true),
      throwsA(isA<Problem>()),
    );
    final chosen = await cache.inspect(req);
    expect(chosen.cachedCount, 1);
    expect(chosen.remaining.files.single.path, '/b.zip');
    expect(await run(chosen), [bytes.length, bytes.length]);
    expect(requests, ['/a.zip', '/b.zip', '/b.zip']);
    expect(cache.usage().count, 2);
  });
  test('截断或只有 ZIP 文件头的响应不会进入缓存', () async {
    final req = await request();
    await expectLater(
      run(await cache.inspect(req), expected: bytes.length + 1),
      throwsA(isA<Problem>()),
    );
    await expectLater(
      run(
        await cache.inspect(req),
        data: [80, 75, 3, 4, 0, 0],
        failInstall: true,
      ),
      throwsA(isA<Problem>()),
    );
    expect(cache.usage().count, 0);
    expect(temp.listSync(recursive: true).whereType<File>(), isEmpty);
  });
  test('同长度缓存损坏可识别，确认后被改动时停止，不隐式改成网络下载', () async {
    final req = await request();
    Future<void> damage() async {
      final file = temp.listSync(recursive: true).whereType<File>().single;
      final data = await file.readAsBytes();
      data[14] ^= 0xff;
      await file.writeAsBytes(data);
    }

    await run(await cache.inspect(req));
    await damage();
    expect((await cache.inspect(req)).allCached, isFalse);
    await run(await cache.inspect(req));
    final chosen = await cache.inspect(req);
    await damage();
    await expectLater(run(chosen), throwsA(isA<Problem>()));
    expect(requests.length, 2);
    expect(cache.usage().count, 0);
  });
  test('达到上限时逐出较久未使用的附件，清理不删除无关文件', () async {
    final small = DownloadCache(temp.path, maxBytes: bytes.length * 2);
    final a = await request(),
        b = await request(version: '1.2.4'),
        c = await request(version: '1.2.5');
    await run(await small.inspect(a));
    final first = temp.listSync(recursive: true).whereType<File>().single;
    await run(await small.inspect(b));
    first.setLastModifiedSync(DateTime(2000));
    await run(await small.inspect(c));
    expect((await small.inspect(a)).cachedCount, 0);
    expect((await small.inspect(b)).cachedCount, 1);
    expect((await small.inspect(c)).cachedCount, 1);
    final other = File(p.join(first.parent.path, 'keep.zip'))
      ..writeAsStringSync('keep');
    expect(small.clear().count, 0);
    expect(other.readAsStringSync(), 'keep');
  });
}
