import 'package:bedrock_manager/delivery.dart';
import 'package:bedrock_manager/i18n.dart';
import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'core_test.dart' show bp, rp, third;

void main() {
  tearDown(() => appLanguage = 'zh');

  test('已缓存的商品及所属礼包即时换语言，名称可跨语言搜索，商品标识不变', () async {
    var calls = 0;
    final session = MarketSession(
      call: (op, scope, version) async {
        calls++;
        return {
          'phase': 'cached',
          'version': '1.26.71',
          'appId': third,
          'purchases': [
            {
              'id': 'parent',
              'type': 'BundleOffer_V2.0',
              'name': '村庄合集',
              'titles': {
                'en-US': 'Village Bundle',
                'zh-CN': '村庄合集',
                'ja-JP': '村のセット',
              },
              'packIds': [rp, bp],
            },
            {
              'id': third,
              'type': 'addon',
              'name': '村民新闻',
              'titles': {
                'en-US': '§aVillager News§r',
                'zh-CN': '村民新闻',
                'ja-JP': '村人ニュース',
              },
              'packIds': [rp, bp],
            },
          ],
        };
      },
    );
    addTearDown(session.dispose);
    await session.attach('fixture');
    final row = OfferIndex(
      [],
      [],
      {},
      scanned: true,
    ).compare(session.offers.single)!;
    expect(row.title, '村民新闻');
    expect(row.offer.bundleNames, {'村庄合集'});
    Pack local(Source source) => Pack(
      name: 'Original',
      id: rp,
      kind: Kind.resource,
      source: source,
      version: '1.0.0',
      localizedNames: {'en_us': 'Local News', 'ja_JP': 'Local News'},
    );
    final installed = local(Source.market);
    final external = local(Source.local);
    final library = Library([installed, external], {}, []);
    final pair = Mod([installed]);
    session.localizeInstalled(library, []);
    expect(pair.name, '村民新闻');
    expect(external.name, 'Local News');
    expect(installed.nameText.translations, {
      'en_us': 'Local News',
      'ja_JP': 'Local News',
    });
    appLanguage = 'en';
    expect(pair.name, 'Local News');
    expect(row.title, 'Villager News');
    expect(row.offer.bundleNames, {'Village Bundle'});
    expect(row.matches('村民新闻'), isTrue);
    expect(row.matches('村のセット'), isTrue);
    expect(session.error, tr('请重新授权微软账户以继续同步。'));
    appLanguage = 'ja';
    expect(pair.name, '村人ニュース');
    expect(row.title, '村人ニュース');
    expect(row.offer.bundleNames, {'村のセット'});
    expect(row.matches('villager'), isTrue);
    expect(row.offer.packIds, {rp, bp});
    expect(session.error, tr('请重新授权微软账户以继续同步。'));
    expect(calls, 1);
    await session.logout();
    session.localizeInstalled(library, []);
    expect(pair.name, 'Local News');
  });

  test('商店补齐重复使用英文的语言文件，保留本地已有的独立译名', () {
    final merged = withStoreTitles(
      {'en_US': 'Villager News', 'ja_JP': 'Villager News', 'zh_CN': '村民新闻'},
      {'en-US': 'Villager News 1.1', 'ja-JP': 'ビレジャーニュース', 'zh-CN': '村民新闻 1.1'},
    );
    expect(localizedName(merged, '', language: 'ja'), 'ビレジャーニュース');
    expect(localizedName(merged, '', language: 'zh'), '村民新闻');
    expect(localizedName(merged, '', language: 'en'), 'Villager News');
  });

  test('旧版单语缓存借用匹配到的模组和模板译名，新版优先显示对应商城标题', () {
    final mod = Mod([
      Pack(
        name: '原名',
        id: rp,
        kind: Kind.resource,
        source: Source.market,
        version: '1.0.0',
        localizedNames: {'en_US': 'Better Structures RP', 'ja_JP': '建物'},
      ),
    ]);
    final index = OfferIndex(
      [mod],
      [],
      {},
      scanned: true,
      templates: [
        WorldTemplate(
          bp,
          '1.0.0',
          'demo',
          localizedNames: {'en_US': 'Better on Bedrock'},
        ),
      ],
    );
    OfferMatch match(
      String id,
      String type,
      String name, [
      Map<String, String>? titles,
    ]) => index.compare(
      AccountOffer.parse({
        'id': third,
        'type': type,
        'name': name,
        'packIds': [id],
        'titles': titles,
      }),
    )!;
    final old = match(rp, 'resourcepack', '更好的结构');
    final template = match(bp, 'worldtemplate', '基岩更佳');
    final live = match(rp, 'resourcepack', '更好的结构', {
      'en-US': 'Better Structures 2.1',
    });
    expect(old.title, '更好的结构');
    expect(template.title, '基岩更佳');
    appLanguage = 'en';
    expect(old.title, 'Better Structures');
    expect(template.title, 'Better on Bedrock');
    expect(live.title, 'Better Structures 2.1');
    appLanguage = 'ja';
    expect(old.title, '建物');
    expect(live.title, '建物');
    expect(template.title, 'Better on Bedrock');
  });

  test('缺少翻译按英文、通用名、原名回退，忽略空白和异常值', () {
    appLanguage = 'ja';
    String title(Object? titles) => AccountOffer.parse({
      'name': 'Original',
      'type': 'addon',
      'packIds': [bp],
      'titles': titles,
    }).displayName;
    expect(
      title({'ja-JP': '  ', 'en-US': 'English', 'NEUTRAL': 'Neutral'}),
      'English',
    );
    expect(title({'ja-JP': 1, 'en-US': null, 'NEUTRAL': 'Neutral'}), 'Neutral');
    expect(title({'ja-JP': '§r', 'en-US': '  '}), 'Original');
    expect(title(null), 'Original');
    expect(title(true), 'Original');
  });

  test('兼容性说明和限流信息在切换后按新语言显示，状态码保持不变', () {
    final delivery = CatalogDelivery.read({
      'files': [
        {
          'url': 'https://content2.prod.catalog.playfab.com/test.zip',
          'type': 'resourcebinary',
          'min': '1.40.0',
        },
      ],
    }, '1.26.71');
    const limited = '商城请求受限，已暂停同步 5 分钟（HTTP 429）。';
    expect(delivery.reason, contains('不限'));
    for (final code in ['en', 'ja']) {
      appLanguage = code;
      expect(delivery.reason, contains(code == 'ja' ? '制限なし' : 'Any'));
      expect(delivery.reason, isNot(contains('不限')));
      expect(nativeText(limited), tr(limited));
      expect(nativeText(limited), contains('429'));
    }
  });
}
