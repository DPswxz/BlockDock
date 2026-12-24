import 'dart:async';

import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/trash.dart';
import 'package:flutter_test/flutter_test.dart';

import 'core_test.dart' show bp, rp, third;

void main() {
  test('库默认列出模组、世界和混搭，待核对与非模组内容只进其它', () {
    final index = OfferIndex([], [], {}, scanned: true);
    for (final type in [
      'addon',
      'resourcepack',
      'world',
      'worldtemplate',
      'mashup',
      'persona',
      'skinpack',
      'BundleOffer_V2.0',
      'unknown',
    ]) {
      final row = index.compare(
        AccountOffer.parse({
          'type': type,
          'packIds': ['11111111-1111-1111-1111-111111111111'],
        }),
      )!;
      final isMod = [
        'addon',
        'resourcepack',
        'world',
        'worldtemplate',
        'mashup',
      ].contains(type);
      expect(AccountFilter.mods.accepts(row), isMod, reason: type);
      expect(AccountFilter.other.accepts(row), !isMod, reason: type);
      expect(AccountFilter.incomplete.accepts(row), isMod, reason: type);
    }
    final unknown = index.compare(
      AccountOffer.parse({'type': 'addon', 'packIds': []}),
    )!;
    expect(AccountFilter.values.where((f) => f.accepts(unknown)), [
      AccountFilter.other,
    ]);
  });
  final mod = Mod([
    for (final id in [bp, rp])
      Pack(
        id: id,
        name: '农场',
        source: Source.market,
        path: 'packs/$id',
        version: '1.0.0',
        kind: id == bp ? Kind.behavior : Kind.resource,
      ),
  ]);
  AccountOffer item(List<String> ids, {String kind = 'addon'}) =>
      AccountOffer.parse({
        'id': 'product',
        'name': '农场',
        'type': kind,
        'packIds': ids,
        'creator': 'Block Farm',
      });
  test('按准确包 ID 比对双包和缺失文件，组合包内多个 ID 保留一项', () {
    final index = OfferIndex([mod], [], {}, scanned: true);
    final both = index.compare(item([bp.toUpperCase(), rp, rp]))!;
    expect(both.state, MatchState.installed);
    expect(both.groups, hasLength(1));
    expect(both.offer.matches('block'), true);
    expect(index.compare(item([rp, third]))!.state, MatchState.partial);
    expect(index.compare(item([third]))!.state, MatchState.absent);
    expect(
      index.compare(item([third], kind: 'skinpack'))!.state,
      MatchState.unknown,
    );
    expect(index.compare(item(['']))!.state, MatchState.unknown);
    expect(index.compare(item([rp, '']))!.state, MatchState.partial);
    expect(index.compare(item(['not-a-pack-id']))!.state, MatchState.unknown);
    expect(
      OfferIndex([], [], {}, scanned: false).compare(item([third]))!.state,
      MatchState.unknown,
    );
    expect(
      OfferIndex([mod], [], {bp}, scanned: true).compare(item([rp])),
      isNull,
    );
  });

  test('只有对应整套文件时提供恢复按钮，隐藏状态同步', () {
    final t = TrashItem('saved', [bp, rp], mod.parts);
    final index = OfferIndex([], [t], {}, scanned: true);
    expect(index.compare(item([bp, rp]))!.restorable, t);
    expect(index.compare(item([bp, rp, third]))!.restorable, isNull);
    expect(
      OfferIndex([], [t], {rp}, scanned: true).compare(item([bp])),
      isNull,
    );
  });

  test('未配置应用 ID 不发请求，加载清单不依赖本地文件，下架商品保留 ID', () async {
    var calls = 0;
    final session = MarketSession(
      call: (cmd, id, version) async {
        calls++;
        return {
          'phase': 'done',
          'name': '本地测试',
          'purchases': [
            {
              'id': 'offer',
              'packIds': [rp, bp],
              'type': 'addon',
              'name': '农场',
            },
            {'id': 'removed', 'packIds': []},
          ],
        };
      },
    );
    await session.login('invalid', '1.26.71');
    await session.login('00000000-0000-0000-0000-000000000000', '1.26.71');
    expect(calls, 0);
    await session.login(bp, '1.26.71');
    expect(session.connected, true);
    expect(session.offers, hasLength(2));
    expect(session.offers.last.displayName, contains('removed'));
    await session.logout();
    expect(session.offers, isEmpty);
    expect(session.connected, false);
    expect(session.name, isEmpty);
    session.dispose();
  });

  test('退出后迟到的结果不覆盖下一账户', () async {
    final first = Completer<Json>();
    final session = MarketSession(
      call: (cmd, id, version) async {
        if (cmd == 'logout') return {'phase': 'idle'};
        if (id == bp) return first.future;
        return {'phase': 'done', 'name': 'B', 'purchases': []};
      },
    );
    final pending = session.login(bp, '1.26.71');
    await session.logout();
    await session.login(rp, '1.26.71');
    first.complete({'phase': 'done', 'name': 'A', 'purchases': []});
    await pending;
    expect(session.name, 'B');
    session.dispose();
  });
  test('微软旧验证页仍可用，取消后清空登录代码和地址', () async {
    final session = MarketSession(
      call: (op, _, _) async => {
        'phase': 'prompt',
        'page': 'device',
        'code': 'LOCALTEST',
      },
    );
    addTearDown(session.dispose);
    await session.login(bp, '1.26.71');
    expect(session.verificationAddress, 'www.microsoft.com/devicelogin');
    expect(session.code, 'LOCALTEST');
    await session.logout();
    expect(session.verificationAddress, isEmpty);
    expect(session.code, isEmpty);
  });

  test('未知验证地址不显示登录代码', () async {
    final session = MarketSession(
      call: (op, _, _) async => {
        'phase': 'prompt',
        'page': 'https://other.invalid/',
        'code': 'LOCALTEST',
      },
    );
    addTearDown(session.dispose);
    await session.login(bp, '1.26.71');
    expect(session.phase, 'error');
    expect(session.verificationPage, isEmpty);
    expect(session.code, isEmpty);
  });

  test('同为 HTTP 401，用户验证、XSTS、PlayFab 和库查询分开提示', () async {
    var stage = 'user';
    Object? xerr = 0x8015dc09;
    final session = MarketSession(
      call: (op, _, _) async => op == 'logout'
          ? {'phase': 'idle'}
          : {
              'phase': 'error',
              'stage': stage,
              'message': 'HTTP 401',
              'xerr': xerr,
            },
    );
    addTearDown(session.dispose);
    await session.login(bp, '1.26.71');
    expect(session.failureTitle, 'Xbox 用户验证失败');
    expect(session.xboxAdvice, contains('创建玩家档案'));
    stage = 'xsts';
    xerr = 0x8015dc0e;
    await session.login(bp, '1.26.71');
    expect(session.failureTitle, contains('XSTS'));
    expect(session.xboxAdvice, contains('家庭组'));
    xerr = '不可信的错误描述';
    await session.login(bp, '1.26.71');
    expect(session.xboxError, isNull);
    expect(session.xboxAdvice, isEmpty);
    stage = 'playfab';
    xerr = 0x8015dc09;
    await session.login(bp, '1.26.71');
    expect(session.failureTitle, 'PlayFab 登录失败');
    expect(session.xboxError, isNull);
    stage = 'inventory';
    await session.login(bp, '1.26.71');
    expect(session.failureTitle, '读取库失败');
    await session.logout();
    expect(session.failureStage, isEmpty);
  });

  test('刷新失败保留同一账户最后一次成功结果并提示错误', () async {
    final session = MarketSession(
      call: (cmd, id, version) async {
        if (cmd == 'begin') {
          return {
            'phase': 'done',
            'name': 'A',
            'purchases': [
              {
                'id': 'x',
                'packIds': [bp],
              },
            ],
          };
        }
        return {'phase': 'error', 'connected': true, 'message': '商城访问失败'};
      },
    );
    await session.login(bp, '1.26.71');
    await session.refresh();
    expect(session.error, '商城访问失败');
    expect(session.offers.single.id, 'x');
    expect(session.connected, true);
    session.dispose();
  });
}
