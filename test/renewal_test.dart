import 'dart:async';

import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'core_test.dart' show bp, rp, third;

const scope = 'aaaaaaaaaaaaaaaa';
const secondScope = 'bbbbbbbbbbbbbbbb';
const last = 1700000000000;
Json snapshot({bool renew = true}) => {
  'phase': 'cached',
  'renewable': renew,
  'saved': true,
  'appId': bp,
  'version': '1.26.72',
  'cachedAt': last,
  'name': '测试账户',
  'purchases': [
    {
      'id': third,
      'name': '离线农场',
      'packIds': [bp, rp],
      'type': 'addon',
    },
  ],
};
Json synced() => {
  'phase': 'done',
  'name': '测试账户',
  'saved': true,
  'renewable': true,
  'renewIn': 120,
  'purchases': [
    {
      'id': third,
      'name': '在线农场',
      'packIds': [bp, rp],
      'type': 'addon',
      'files': [
        {'url': 'https://files.minecraft.net/test.mcaddon'},
      ],
    },
  ],
};
void main() {
  testWidgets('自动比对限制频率，清单没变化时保留对象、更新时间和界面', (tester) async {
    var now = DateTime.utc(2026);
    final calls = <String>[];
    final market = MarketSession(
      clock: () => now,
      call: (op, _, _) async {
        calls.add(op);
        return switch (op) {
          'attach' => snapshot(),
          'renewSession' => {'phase': 'ready', 'renewable': true},
          'check' => {'phase': 'checking'},
          'state' => {'phase': 'unchanged', 'renewIn': 3000},
          _ => synced(),
        };
      },
    );
    addTearDown(market.dispose);
    await market.attach(scope);
    await market.refresh(compare: true);
    final original = market.offers;
    final updated = market.updated;
    var events = 0;
    market.addListener(() => events++);
    now = now.add(const Duration(minutes: 4, seconds: 59));
    await market.refresh(compare: true);
    expect(calls, ['attach', 'renewSession', 'sync']);
    now = now.add(const Duration(seconds: 1));
    await market.refresh(compare: true);
    await market.refresh(compare: true);
    expect(market.loading, isFalse);
    expect(market.canDownload(original.single), isTrue);
    await tester.pump(const Duration(milliseconds: 560));
    await market.refresh(compare: true);
    expect(calls, ['attach', 'renewSession', 'sync', 'check', 'state']);
    expect(market.updated, updated);
    expect(market.offers, same(original));
    expect(events, 0);
    await market.refresh();
    expect(calls.last, 'sync');
    expect(market.offers, isNot(same(original)));
  });

  test('增量更新复用原始商品，移除商品后清单变空，切换目录重置检查间隔', () async {
    var now = DateTime.utc(2026);
    var count = 0;
    final market = MarketSession(
      clock: () => now,
      call: (op, _, _) async {
        if (op == 'attach') return snapshot();
        if (op == 'renewSession') return {'phase': 'ready', 'renewable': true};
        if (op != 'check') return synced();
        if (++count == 1) {
          final data = synced();
          data['reused'] = [third];
          (data['purchases'] as List).add({
            'id': bp,
            'name': '新购商品',
            'packIds': [third],
            'type': 'addon',
          });
          return data;
        }
        return {...synced(), 'purchases': [], 'reused': []};
      },
    );
    addTearDown(market.dispose);
    await market.attach(scope);
    await market.refresh(compare: true);
    final before = market.offers.single;
    now = now.add(const Duration(minutes: 5));
    await market.refresh(compare: true);
    expect(market.offers, contains(before));
    expect(market.offers.map((o) => o.title), contains('新购商品'));
    now = now.add(const Duration(minutes: 5));
    await market.refresh(compare: true);
    expect(market.offers, isEmpty);
    expect(market.canDownload(before), isFalse);
    await market.attach(secondScope);
    await market.refresh(compare: true);
    expect(market.offers.single.title, '在线农场');
    expect(market.offers.single, isNot(same(before)));
  });

  testWidgets('后台比对过程中多次点手动刷新只补一次完整查询', (tester) async {
    var now = DateTime.utc(2026);
    final calls = <String>[];
    final market = MarketSession(
      clock: () => now,
      call: (op, _, _) async {
        calls.add(op);
        return switch (op) {
          'check' => {'phase': 'checking'},
          'state' => {'phase': 'unchanged'},
          _ => synced(),
        };
      },
    );
    addTearDown(market.dispose);
    await market.login(bp, '1.26.72');
    now = now.add(const Duration(minutes: 5));
    await market.refresh(compare: true);
    await market.refresh();
    await market.refresh();
    await tester.pump(const Duration(milliseconds: 560));
    expect(calls, ['begin', 'check', 'state', 'sync']);
    expect(market.phase, 'done');
  });

  test('服务限流后保留清单，五分钟内自动和手动都不再请求', () async {
    var now = DateTime.utc(2026);
    final calls = <String>[];
    final market = MarketSession(
      clock: () => now,
      call: (op, _, _) async {
        calls.add(op);
        if (op == 'check') {
          return {
            'phase': 'error',
            'connected': true,
            'stage': 'inventory',
            'limited': true,
            'message': 'HTTP 429',
          };
        }
        return synced();
      },
    );
    addTearDown(market.dispose);
    await market.login(bp, '1.26.72');
    final before = market.offers;
    now = now.add(const Duration(minutes: 5));
    await market.refresh(compare: true);
    expect(market.rateLimited, isTrue);
    expect(market.error, contains('429'));
    expect(market.offers, same(before));
    await market.refresh();
    await market.refresh(compare: true);
    expect(calls, ['begin', 'check']);
    now = now.add(const Duration(minutes: 5));
    await market.refresh();
    expect(market.rateLimited, isFalse);
    expect(market.phase, 'done');
    expect(calls.length, 3);
  });

  testWidgets('启动和后台续期不刷新清单，点刷新后才换清单，退出后停止续期', (tester) async {
    final calls = <String>[];
    final args = <(String, String)>[];
    final market = MarketSession(
      call: (op, id, game) async {
        calls.add(op);
        args.add((id, game));
        if (op == 'attach') return snapshot();
        if (op == 'logout') return {'phase': 'idle'};
        if (op == 'renewSession') return {'phase': 'renewing'};
        if (op == 'state') {
          return {
            'phase': 'ready',
            'name': 'Bedrock42',
            'saved': true,
            'renewable': true,
            'renewIn': 120,
          };
        }
        return synced();
      },
    );
    addTearDown(market.dispose);
    await market.attach(scope);
    expect(calls, ['attach', 'renewSession']);
    expect(market.version, '1.26.72');
    expect(market.showingCache, isTrue);
    expect(market.updated!.millisecondsSinceEpoch, last);
    expect(market.canDownload(market.offers.single), isFalse);
    expect(market.offers.single.title, '离线农场');
    await tester.pump(const Duration(milliseconds: 560));
    expect(market.connected, isTrue, reason: market.phase + market.error);
    expect(market.showingCache, isTrue);
    expect(market.updated!.millisecondsSinceEpoch, last);
    expect(market.offers.single.title, '离线农场');
    await market.refresh();
    expect(market.showingCache, isFalse);
    expect(market.offers.single.title, '在线农场');
    expect(market.canDownload(market.offers.single), isTrue);
    await market.attach(scope);
    expect(calls, ['attach', 'renewSession', 'state', 'sync']);
    final before = market.offers;
    var changes = 0;
    market.addListener(() => changes++);
    await tester.pump(const Duration(seconds: 120));
    expect(calls.last, 'renewSession');
    await tester.pump(const Duration(milliseconds: 560));
    expect(market.offers, same(before));
    expect(market.name, 'Bedrock42');
    expect(changes, 1);
    expect(market.canDownload(before.single), isTrue);
    await market.logout();
    await tester.pump(const Duration(hours: 5));
    expect(calls, [
      'attach',
      'renewSession',
      'state',
      'sync',
      'renewSession',
      'state',
      'logout',
    ]);
    expect(args.first, (scope, ''));
    expect(args.skip(1), everyElement(('', '')));
    expect(market.offers, isEmpty);
    expect(market.saved, isFalse);
  });

  testWidgets('续期期间多次点击刷新只同步一次', (tester) async {
    final calls = <String>[];
    final market = MarketSession(
      call: (op, _, _) async {
        calls.add(op);
        return switch (op) {
          'attach' => snapshot(),
          'renewSession' => {'phase': 'renewing'},
          'state' => {'phase': 'ready', 'renewable': true, 'saved': true},
          _ => synced(),
        };
      },
    );
    addTearDown(market.dispose);
    await market.attach(scope);
    await market.refresh();
    await market.refresh();
    await tester.pump(const Duration(milliseconds: 600));
    expect(calls, ['attach', 'renewSession', 'state', 'sync']);
    expect(market.offers.single.title, '在线农场');
  });

  testWidgets('断网保留缓存，网络恢复自动重试，不弹登录代码', (tester) async {
    final attempts = <String>[];
    final market = MarketSession(
      call: (op, _, _) async {
        if (op == 'attach') return snapshot();
        attempts.add(op);
        if (attempts.length == 1) {
          return {
            'phase': 'error',
            'stage': 'renewal',
            'message': '网络错误',
            'renewable': true,
          };
        }
        return {'phase': 'ready', 'renewable': true, 'saved': true};
      },
    );
    await market.attach(scope);
    expect(market.showingCache, isTrue);
    expect(market.connected, isFalse);
    expect(market.offers.single.title, '离线农场');
    await tester.pump(const Duration(seconds: 61));
    expect(market.connected, isTrue, reason: market.phase + market.error);
    expect(attempts, ['renewSession', 'renewSession']);
    market.dispose();
  });

  testWidgets('微软撤销授权后只展示缓存，不循环验证', (tester) async {
    final calls = <String>[];
    final market = MarketSession(
      call: (op, _, _) async {
        calls.add(op);
        return op == 'attach'
            ? snapshot()
            : {
                'phase': 'error',
                'stage': 'reauth',
                'message': '请重新登录',
                'renewable': false,
              };
      },
    );
    await market.attach(scope);
    await tester.pump(const Duration(days: 100));
    expect(calls, ['attach', 'renewSession']);
    expect(market.reauthorize, isTrue);
    expect(market.showingCache, isTrue);
    expect(market.canDownload(market.offers.single), isFalse);
    market.dispose();
  });

  test('切换游戏目录不主动删除原记录，也不显示迟到的上一账号清单', () async {
    final delayed = Completer<Json>();
    final calls = <String>[];
    final market = MarketSession(
      call: (op, id, _) async {
        calls.add(op);
        if (op == 'attach') return id == scope ? snapshot() : {'phase': 'idle'};
        return delayed.future;
      },
    );
    addTearDown(market.dispose);
    final old = market.attach(scope);
    await Future<void>.delayed(Duration.zero);
    await market.attach(secondScope);
    delayed.complete(synced());
    await old;
    expect(market.offers, isEmpty);
    expect(market.name, isEmpty);
    expect(market.appId, isEmpty);
    expect(calls, ['attach', 'renewSession', 'attach']);
  });

  test('新增登录默认为界面选择的记住方式，临时登录不请求续期，清除失败明确提示', () async {
    final calls = <String>[];
    final market = MarketSession(
      call: (op, _, _) async {
        calls.add(op);
        if (op == 'logout') return {'phase': 'error', 'message': '无法清除'};
        return {'phase': 'error', 'message': '已取消'};
      },
    );
    addTearDown(market.dispose);
    await market.login(bp, '1.26.71', remember: true);
    await market.login(bp, '1.26.71', remember: false);
    await market.logout();
    expect(calls, ['remember', 'begin', 'logout']);
    expect(market.failureStage, 'vault');
    expect(market.error, '无法清除');
  });
}
