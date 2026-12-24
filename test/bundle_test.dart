import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:flutter_test/flutter_test.dart';

import 'core_test.dart' show bp, rp, third;

void main() {
  Pack pack(String id, String name) => Pack(
    name: name,
    id: id,
    version: '1.1.28',
    kind: id == bp ? Kind.behavior : Kind.resource,
    source: Source.market,
    description: 'by Some Game Studio',
  );
  final farm = Mod([
    pack(bp, 'Sample Farm Add-On'),
    pack(rp, 'Sample Farm Add-On'),
  ]);
  final garden = Mod([pack(third, 'Garden')]);
  OfferIndex index([Set<String> hidden = const {}]) =>
      OfferIndex([farm, garden], [], hidden, scanned: true);
  Json product(
    String id,
    List<String> ids,
    String version, {
    bool bundle = false,
  }) => {
    'id': id,
    'name': bundle
        ? 'Sample Garden Bundle'
        : ids.contains(bp)
        ? '农作物示例 1.1'
        : 'Garden',
    'creator': bundle ? 'Minecraft' : 'Some Game Studio',
    'type': bundle
        ? 'BundleOffer_V2.0'
        : ids.contains(bp)
        ? 'addon'
        : 'resourcepack',
    'packIds': ids,
    'packIdentity': [
      for (final uuid in ids)
        {
          'uuid': uuid,
          'version': version,
          'type': uuid == bp ? 'behaviorpack' : 'resourcepack',
        },
    ],
    'files': [
      {
        'type': 'resourcebinary',
        'url': 'https://content2.prod.catalog.playfab.com/$id.zip',
      },
    ],
  };
  final parent = product('bundle', [bp, rp, third], '9.0.0', bundle: true);
  for (final cached in [false, true]) {
    test('礼包多商品按包匹配，保留独立版本和作者，缓存=$cached', () async {
      final session = MarketSession(
        call: (op, a, v) async => {
          'phase': cached ? 'cached' : 'done',
          'version': '1.26.71',
          'appId': third,
          'name': 'test',
          'purchases': [
            parent,
            product('other', [bp, rp], '1.1.26', bundle: true),
            product(third, [bp, rp], '1.1.28'),
            product(rp, [third], '1.2.0'),
          ],
        },
      );
      addTearDown(session.dispose);
      if (cached) {
        await session.attach('test');
      } else {
        await session.login(third, '1.26.71');
      }
      final rows = index().compareAll(session.offers).toList();
      expect(rows, hasLength(2));
      final catalog = index().catalog(session).toList();
      expect(catalog.where(AccountFilter.mods.accepts), hasLength(2));
      final bundles = catalog.where(AccountFilter.other.accepts);
      expect(bundles, hasLength(2));
      expect(bundles.every((x) => x.label == '礼包' && !x.hasUpdate), isTrue);
      expect(index({bp}).catalog(session).single.title, 'Garden');
      final row = rows.singleWhere((r) => r.offer.id == third);
      expect(row.title, 'Sample Farm Add-On');
      expect(row.creator, 'Some Game Studio');
      expect(row.matches('sample garden'), isTrue);
      expect(row.matches('农作物'), isTrue);
      expect(row.status, CatalogStatus.current);
      expect(row.comparisons.map((p) => p.remote), ['1.1.28', '1.1.28']);
      final other = rows.singleWhere((r) => r.offer.id == rp);
      expect(other.hasUpdate, isTrue);
      expect(session.canDownload(other.offer), !cached);
      expect(index({bp}).compareAll(session.offers).single.title, 'Garden');
    });
  }
  test('只有礼包时按本机分组，禁用礼包版本和附件', () {
    final offers = resolveOffers([AccountOffer.parse(parent)]);
    final rows = index().compareAll(offers);
    expect(rows, hasLength(2));
    expect(rows.first.title, 'Sample Farm Add-On');
    expect(rows.first.creator, 'Some Game Studio');
    expect(
      rows.every((r) => !r.offer.direct && r.status == CatalogStatus.unknown),
      isTrue,
    );
    expect(index({bp}).compareAll(offers).single.title, 'Garden');
    expect(
      OfferIndex([], [], {}, scanned: true).compareAll(offers).single.state,
      MatchState.unknown,
    );
  });
  test('部分商品有独立资料时保留剩余包', () {
    final offers = resolveOffers([
      AccountOffer.parse(parent),
      AccountOffer.parse(product(third, [bp, rp], '1.1.29')),
    ]);
    final rows = index().compareAll(offers);
    expect(rows.first.hasUpdate, isTrue);
    expect(rows.last.offer.packIds, {third});
    expect(rows.last.hasUpdate, isFalse);
  });
}
