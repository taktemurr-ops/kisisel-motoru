import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kisisel_motoru/kisisel_motoru.dart';
import 'package:kisisel_motoru/src/prayer.dart';
import 'package:kisisel_motoru/src/tools/widgets_pack.dart';
import 'package:kisisel_motoru/src/tx.dart';
import 'package:kisisel_motoru/src/widgets_ek6.dart';
import 'package:studio_core/app/services/ads.dart';
import 'package:studio_core/app/services/purchases.dart';
import 'package:studio_core/apps/apps.dart';
import 'package:studio_core/core/save_store.dart';

void main() {
  test('yeni widget etiketleri 33 dilde, namaz adları 6 parça', () {
    for (final k in ['w_prayer', 'w_puzzle', 'w_habit', 'w_tally', 'w_fx', 'pr_names', 'pz_rule', 'fx_note']) {
      expect(kKisL[k]!.length, 33, reason: k);
    }
    for (final v in kKisL['pr_names']!) {
      expect(v.split(',').length, 6, reason: v);
    }
    expect(kWidgetTypes.length, 10);
  });

  test('günün bulmacası: her gün çözülebilir ve belirlenimli', () {
    var d = DateTime(2026, 1, 1);
    for (var i = 0; i < 400; i++) {
      final n = puzzleFor(d);
      expect(n.length, 4);
      expect(solvable24(n), isTrue, reason: '$d $n');
      expect(puzzleFor(d), n);
      d = DateTime(d.year, d.month, d.day + 1);
    }
    expect(puzzleFor(DateTime(2026, 3, 1)), isNot(puzzleFor(DateTime(2026, 3, 2))));
  });

  test('24 çözüm denetimi', () {
    expect(check24('(8-4)*(7-1)', [1, 4, 7, 8]), isTrue);
    expect(check24('8 × 3 × 1 × 1', [1, 1, 3, 8]), isTrue);
    expect(check24('8/(3-8/3)', [3, 3, 8, 8]), isTrue);
    expect(check24('24', [1, 4, 7, 8]), isFalse);
    expect(check24('(8-4)*(7-1)', [1, 4, 7, 9]), isFalse);
    expect(check24('8*3', [1, 1, 3, 8]), isFalse, reason: 'tüm sayılar kullanılmadı');
    expect(check24('((8-4)*(7-1)', [1, 4, 7, 8]), isFalse);
    expect(check24('8/0+24', [0, 8, 24, 1]), isFalse);
    expect(solvable24([1, 1, 1, 1]), isFalse);
  });

  test('alışkanlık serisi', () {
    final now = DateTime(2026, 11, 29, 15);
    expect(habitStreak(['2026-11-27', '2026-11-28', '2026-11-29'], now), 3);
    expect(habitStreak(['2026-11-27', '2026-11-28'], now), 2, reason: 'bugün henüz yapılmadı, seri sürüyor');
    expect(habitStreak(['2026-11-26', '2026-11-27'], now), 0);
    expect(habitStreak(['2026-02-28', '2026-03-01'], DateTime(2026, 3, 1)), 2);
  });

  test('namaz çizelgesi: sıralı, gelecekte, kıble İstanbul ≈ 151°', () {
    final c = prayerCity('İstanbul');
    final from = DateTime(2026, 6, 1, 13, 30);
    final s = prayerSchedule(from, c, 'diyanet');
    expect(s.length, greaterThanOrEqualTo(10));
    expect(s.first.at, from);
    expect(s.first.time.isAfter(from), isTrue);
    expect(s.first.index, 3, reason: '13:30 sonrası sıradaki ikindi');
    for (var i = 1; i < s.length; i++) {
      expect(s[i].at, s[i - 1].time);
      expect(s[i].time.isAfter(s[i - 1].time), isTrue);
    }
    expect(qiblaBearing(c.lat, c.lng), closeTo(151.6, 1.5));
    expect(kPrayerCities.length, greaterThan(100));
  });

  test('ECB XML ayrıştırma ve çapraz kur', () {
    const xml = '''<gesmes:Envelope><Cube><Cube time='2026-11-27'>
<Cube currency='USD' rate='1.0512'/><Cube currency='TRY' rate='36.20'/><Cube currency='JPY' rate='158.3'/></Cube></Cube></gesmes:Envelope>''';
    final p = parseEcb(xml)!;
    expect(p.date, '2026-11-27');
    expect(p.rates['EUR'], 1);
    expect(crossRate(p.rates, 'EUR', 'TRY'), 36.20);
    expect(crossRate(p.rates, 'USD', 'TRY')!, closeTo(34.437, 0.001));
    expect(crossRate(p.rates, 'XXX', 'TRY'), isNull);
    expect(parseEcb('<html>hata</html>'), isNull);
    expect(fxText(36.2), '36.200');
    expect(fxText(158.31), '158.3');
  });

  Future<void> pumpPack(WidgetTester tester, String lang, Size size, List<Map<String, Object?>> board) async {
    final s = AppServices(hubId: 'm', backend: MemoryBackend(), ads: NoAdsService(), purchases: NoPurchaseService());
    final ctx = ToolContext(toolId: 'uyg-widget-paketi', lang: lang, store: s.storeFor('uyg-widget-paketi'), services: s);
    await ctx.store.writeList('board', board);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        child: AppLook(style: kisiselHubStyle, child: Scaffold(body: WidgetPackTool(ctx))),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    // Pil eklentisi testte yok; okuma 2 sn zaman aşımıyla düşer.
    await tester.pump(const Duration(seconds: 3));
  }

  final board = <Map<String, Object?>>[
    {'id': 'p', 'type': 'prayer', 'extra': {'city': 'Ankara', 'method': 'diyanet'}},
    {'id': 'z', 'type': 'puzzle'},
    {'id': 'h', 'type': 'habit', 'title': 'Kitap', 'extra': {'days': <String>[]}},
    {'id': 't', 'type': 'tally', 'title': 'Su'},
    {'id': 'f', 'type': 'fx', 'extra': {'base': 'EUR', 'quote': 'TRY', 'rate': 36.2, 'asOf': '2026-11-27', 'fetched': 9999999999999}},
  ];

  for (final (lang, size) in [('tr', const Size(1080, 2400)), ('ar', const Size(1080, 2400)), ('ja', const Size(2560, 1600))]) {
    testWidgets('yeni widget kutucukları: $lang ${size.width.toInt()}', (tester) async {
      await pumpPack(tester, lang, size, board);
      expect(find.text('36.200 TRY'), findsOneWidget);
      expect(find.textContaining(kKisL['pr_qibla']![lang == 'tr' ? 0 : (lang == 'ar' ? 5 : 23)]), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('dokununca sayaç artar, alışkanlık işaretlenir', (tester) async {
    await pumpPack(tester, 'tr', const Size(1080, 2400), board);
    await tester.tap(find.text('Su'));
    await tester.pump();
    await tester.tap(find.text('Su'));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.text('Kitap'));
    await tester.pump();
    expect(find.textContaining('Bugün yapıldı'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
