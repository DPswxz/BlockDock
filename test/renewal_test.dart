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
  testWidgets('启动立即显示上次清单，后台静默续期，定时更新且退出后停止', (tester) async {
    final calls = <String>[];
    final args = <(String, String)>[];
    final market = MarketSession(
      call: (op, id, game) async {
        calls.add(op);
        args.add((id, game));
        if (op == 'attach') return snapshot();
        if (op == 'logout') return {'phase': 'idle'};
        return op == 'renew' ? {'phase': 'renewing'} : synced();
      },
    );
    addTearDown(market.dispose);
    await market.attach(scope);
    expect(calls, ['attach', 'renew']);
    expect(market.version, '1.26.72');
    expect(market.showingCache, isTrue);
    expect(market.updated!.millisecondsSinceEpoch, last);
    expect(market.canDownload(market.offers.single), isFalse);
    expect(market.offers.single.title, '离线农场');
    await tester.pump(const Duration(milliseconds: 560));
    expect(market.connected, isTrue, reason: market.phase + market.error);
    expect(market.showingCache, isFalse);
    expect(market.offers.single.title, '在线农场');
    expect(market.canDownload(market.offers.single), isTrue);
    await market.attach(scope);
    expect(calls, ['attach', 'renew', 'state']);
    await tester.pump(const Duration(seconds: 120));
    expect(calls.last, 'renew');
    await market.logout();
    await tester.pump(const Duration(hours: 5));
    expect(calls, ['attach', 'renew', 'state', 'renew', 'logout']);
    expect(args.first, (scope, ''));
    expect(args.skip(1), everyElement(('', '')));
    expect(market.offers, isEmpty);
    expect(market.saved, isFalse);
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
        return synced();
      },
    );
    await market.attach(scope);
    expect(market.showingCache, isTrue);
    expect(market.connected, isFalse);
    expect(market.offers.single.title, '离线农场');
    await tester.pump(const Duration(seconds: 61));
    expect(market.connected, isTrue, reason: market.phase + market.error);
    expect(attempts, ['renew', 'renew']);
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
    expect(calls, ['attach', 'renew']);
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
    expect(calls, ['attach', 'renew', 'attach']);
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
