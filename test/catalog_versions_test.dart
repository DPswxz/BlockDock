import 'package:bedrock_manager/delivery.dart';
import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:flutter_test/flutter_test.dart';

import 'core_test.dart' show bp, rp, third;

void main() {
  const game = '1.26.71';
  const generic = 'https://content2.prod.catalog.playfab.com/default.zip';
  const optimized = 'https://content2.prod.catalog.playfab.com/optimized.zip';
  const xforge = 'https://xforgeassets002.xboxlive.com/addon.zip';
  Json file(String url, {String? tag, String? min}) => {
    'url': url,
    'type': 'resourcebinary',
    'min': ?min,
    'optimizedFor': ?tag,
  };
  CatalogDelivery delivery(List<Json> files, {String version = game}) =>
      CatalogDelivery.read({'files': files}, version);
  test('仅接受商城的指定 XForge 主机，仿冒域名、非 HTTPS 和带账号的地址不接受', () {
    expect(delivery([file(xforge)]).files.single.toString(), xforge);
    for (final uri in [
      'http://xforgeassets002.xboxlive.com/a.zip',
      'https://xforgeassets002.xboxlive.com.invalid/a.zip',
      'https://other.xboxlive.com/a.zip',
      'https://evil@xforgeassets002.xboxlive.com/a.zip',
    ]) {
      expect(delivery([file(uri)]).issue, DeliveryIssue.untrusted);
    }
  });
  test('区分无附件、目录详情缺失、无有效链接、游戏版本及格式问题', () {
    expect(delivery([]).issue, DeliveryIssue.noContent);
    expect(
      CatalogDelivery.read({'listed': false}, game).issue,
      DeliveryIssue.missing,
    );
    expect(
      CatalogDelivery.read({'files': [], 'contentCount': 1}, game).issue,
      DeliveryIssue.noLink,
    );
    expect(
      delivery([file('https://files.minecraft.net/image.jpg')]).issue,
      DeliveryIssue.unsupported,
    );
    final incompatible = delivery([file(generic, min: '1.27.0')]);
    expect(incompatible.issue, DeliveryIssue.incompatible);
    expect(incompatible.reason, contains('1.27.0'));
    expect(incompatible.reason, contains(game));
  });
  test('优先选择兼容的优化版，不同时下载普通版，保留独立附件', () {
    final files = [
      file(generic),
      file(optimized, tag: '1.26.60', min: '1.26.60'),
    ];
    expect(delivery(files).files.single.toString(), optimized);
    expect(
      delivery(files, version: '1.26.59').files.single.toString(),
      generic,
    );
    expect(delivery([file(generic), file(xforge)]).files, hasLength(2));
    expect(delivery([file(optimized, tag: '1.27.0')]).available, isFalse);
    expect(
      delivery([
        ...files,
        {'url': xforge, 'type': 'behaviorpack'},
      ]).files,
      hasLength(2),
    );
  });
  test('旧文件域名的 HEAD 只标记 404 和 410，其余情况允许用户重试', () async {
    var count = 0;
    final legacy = delivery([file(xforge)]);
    for (final code in [200, 403, 404, 405, 410, 500]) {
      final result = await checkAttachment(
        legacy,
        head: (uri) async {
          count++;
          return code;
        },
      );
      expect(result, code == 404 || code == 410 ? code : null);
    }
    expect(
      await checkAttachment(
        delivery([file(generic)]),
        head: (_) async {
          count++;
          return 404;
        },
      ),
      isNull,
    );
    expect(count, 6);
    expect(
      await checkAttachment(
        legacy,
        head: (_) async => throw Exception('temporary'),
      ),
      isNull,
    );
  });
  test('预计下载量只合计选中的附件，不支持读取长度时显示未知', () async {
    final d = delivery([
      file(generic),
      file(xforge),
      {...file(optimized), 'type': 'skinbinary'},
    ]);
    expect(d.files.length, 2);
    expect(
      await estimateDownload(
        d,
        head: (url) async =>
            url.host == 'xforgeassets002.xboxlive.com' ? 10 : 140,
      ),
      150,
    );
    expect(
      await estimateDownload(
        d,
        head: (url) async =>
            url.host == 'xforgeassets002.xboxlive.com' ? null : 140,
      ),
      isNull,
    );
    expect(
      await estimateDownload(
        d,
        head: (_) async => throw Exception('unavailable'),
      ),
      isNull,
    );
  });
  test('商城皮肤不能凭 ZIP 后缀参与模组安装，不能丢弃未明确分类的 ID', () {
    final purchase = AccountOffer.parse({
      'type': 'resourcepack',
      'packIds': [bp, rp, third],
      'packIdentity': [
        {'uuid': bp, 'type': 'skinpack', 'version': '1.0.0'},
        {'uuid': rp, 'type': 'resourcepack', 'version': '1.0.0'},
      ],
      'files': [
        {...file(generic), 'type': 'skinbinary'},
        {...file(optimized), 'type': 'previewvideo'},
      ],
    });
    expect(purchase.skinIds, {bp});
    expect(purchase.packIds, {rp, third});
    expect(purchase.direct, isFalse);
  });
  test('文件实际返回 404，提示链接失效且不触发安装', () async {
    var installed = false;
    await expectLater(
      CatalogTransfer().run(
        delivery([file(xforge)]),
        progress: (_, _, _, _) {},
        install: (files) async {
          installed = true;
        },
        fetch: (_) async =>
            (status: 404, length: 0, bytes: const Stream<List<int>>.empty()),
      ),
      throwsA(isA<MissingAttachment>().having((x) => x.status, 'HTTP', 404)),
    );
    expect(installed, isFalse);
  });

  final mod = Mod([
    for (final id in [bp, rp])
      Pack(
        id: id,
        name: '模组 6.0',
        source: Source.local,
        version: '1.0.9',
        kind: id == bp ? Kind.behavior : Kind.resource,
      ),
  ]);
  final index = OfferIndex([mod], [], {}, scanned: true);
  Json identity(String id, String version) => {
    'uuid': id,
    'version': version,
    'type': id == bp ? 'behaviorpack' : 'resourcepack',
  };
  OfferMatch match(List<Json> rows) => index.compare(
    AccountOffer.parse({
      'name': '模组 1.0',
      'type': 'addon',
      'packIds': [bp, rp],
      'packIdentity': rows,
      'files': [file(generic, min: '1.26.60')],
    }),
  )!;
  test('逐一按库中包 ID 比较两个包，标题和客户端版本不参与，缓存有标记', () {
    final newer = match([identity(rp, '1.0.11'), identity(bp, '1.0.11')]);
    expect(newer.status, CatalogStatus.newer);
    expect(newer.versionLine(cached: false), contains('商城 v1.0.11'));
    expect(newer.versionLine(cached: true), contains('上次同步'));
    expect(
      match([identity(bp, '1.0.9'), identity(rp, '1.0.9')]).status,
      CatalogStatus.current,
    );
    expect(
      match([identity(bp, '1.0.8'), identity(rp, '1.0.8')]).status,
      CatalogStatus.older,
    );
    expect(
      match([identity(bp, '1.0.10'), identity(rp, '1.0.8')]).status,
      CatalogStatus.mixed,
    );
  });
  test('整套只有确实升版才出现更新入口，已是同版只展示一次版本号', () {
    for (final (behavior, resource, show) in [
      ('1.0.9', '1.0.9', false),
      ('1.0.8', '1.0.8', false),
      ('1.0.10', '1.0.8', false),
      ('1.0.11', '不完整', false),
      ('1.0.9', '1.0.11', true),
      ('1.0.11', '1.0.11', true),
    ]) {
      final row = match([identity(bp, behavior), identity(rp, resource)]);
      expect(row.hasUpdate, show);
      expect(
        row.needsVersionReview,
        resource == '1.0.8' && behavior == '1.0.10' || resource == '不完整',
      );
      if (row.status == CatalogStatus.current) {
        expect(row.versionLine(cached: false), 'v1.0.9');
      }
    }
  });
  test('缺失、重复冲突、包类型不符或错误的版本号不作更新判断', () {
    for (final additional in [
      <Json>[],
      [identity(third, '1.0.10')],
      [identity(bp, '新版')],
      [identity(bp, '1.0.11'), identity(bp, '1.0.20')],
      [
        {...identity(bp, '1.0.11'), 'type': 'resourcepack'},
      ],
    ]) {
      expect(
        match([identity(rp, '1.0.10'), ...additional]).status,
        CatalogStatus.unknown,
      );
    }
  });
}
