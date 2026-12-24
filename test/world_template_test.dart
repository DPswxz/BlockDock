import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/installer.dart';
import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/delivery.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, zip;

void main() {
  test('仅允许两台已确认的 Xbox 文件主机', () {
    for (final host in [
      'xforgeassets001.xboxlive.com',
      'xforgeassets002.xboxlive.com',
    ]) {
      expect(isLegacyAttachment(Uri.parse('https://$host/file.zip')), isTrue);
      expect(
        trustedContent(Uri.parse('https://$host.example.org/file.zip')),
        isFalse,
      );
    }
  });
  test('模板独立安装、识别、拒绝重复安装和包 ID 不匹配', () {
    final dir = Directory.systemTemp.createTempSync('template-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final layout = Layout(
      p.join(dir.path, 'user'),
      p.join(dir.path, 'shared'),
      'test',
      store: p.join(dir.path, 'store'),
    );
    Directory(layout.store!).createSync();
    final offer = AccountOffer.parse({
      'type': 'worldtemplate',
      'packIds': [bp],
      'id': third,
      'packIdentity': [
        {'uuid': bp, 'type': 'worldtemplate', 'version': '1.1.32'},
      ],
      'files': [
        {
          'url': 'https://content2.prod.catalog.playfab.com/one.zip',
          'type': 'resourcebinary',
        },
        {
          'url': 'https://content2.prod.catalog.playfab.com/two.zip',
          'type': 'resourcebinary',
          'optimizedFor': '1.26.60',
        },
      ],
    });
    OfferMatch compare() => OfferIndex(
      [],
      [],
      {},
      scanned: true,
      templates: WorldTemplate.scan(layout),
    ).compare(offer)!;
    expect(compare().state, MatchState.absent);
    expect(offer.direct, isTrue);
    expect(offer.delivery.files.single.path, '/two.zip');
    final plan = inspectWorldPlan((layout, compare().comparisons));
    final file = File(p.join(dir.path, 'template.zip'));
    void install(String id, String type) {
      file.writeAsBytesSync(
        zip({
          'world/manifest.json': utf8.encode(
            jsonEncode({
              'header': {
                'uuid': id,
                'version': [1, 1, 32],
              },
              'modules': [
                {'type': type},
              ],
            }),
          ),
          'world/level.dat': [1, 2],
        }),
      );
      installWorldPlan((layout, plan, [file.path]));
    }

    expect(() => install(rp, 'world_template'), throwsA(isA<Problem>()));
    expect(() => install(bp, 'resources'), throwsA(isA<Problem>()));
    expect(WorldTemplate.scan(layout), isEmpty);
    install(bp, 'world_template');
    expect(compare().status, CatalogStatus.current);
    expect(compare().complete, isTrue);
    expect(() => install(bp, 'world_template'), throwsA(isA<Problem>()));
    expect(Directory(layout.worlds).existsSync(), isFalse);
  });
}
