/// Yeni ana ekran widget türlerinin saf mantığı: günün 24 bulmacası,
/// alışkanlık serisi, namaz vakti çizelgesi ve döviz kuru (ECB) ayrıştırma.
library;

import 'dart:math' as math;

import 'data/cities.dart';
import 'prayer.dart';

// ------------------------------------------------------------ günün bulmacası (24)

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Dört sayıyla 24 yapılabilir mi (kesirli ara sonuçlar dahil)?
bool solvable24(List<num> n) {
  if (n.length == 1) return (n.first - 24).abs() < 1e-9;
  for (var i = 0; i < n.length; i++) {
    for (var j = 0; j < n.length; j++) {
      if (i == j) continue;
      final rest = [for (var k = 0; k < n.length; k++) if (k != i && k != j) n[k]];
      final a = n[i].toDouble(), b = n[j].toDouble();
      final cands = [a + b, a - b, a * b, if (b.abs() > 1e-12) a / b];
      for (final c in cands) {
        if (solvable24([...rest, c])) return true;
      }
    }
  }
  return false;
}

/// Tarihten belirlenimli, çözülebilir dört sayı (1–13). Herkes aynı günü görür.
List<int> puzzleFor(DateTime day) {
  final seed = day.year * 10000 + day.month * 100 + day.day;
  final r = math.Random(seed * 7919 + 24);
  while (true) {
    final n = [for (var i = 0; i < 4; i++) 1 + r.nextInt(day.weekday >= 6 ? 13 : 9)]..sort();
    if (solvable24(n)) return n;
  }
}

/// Basit aritmetik ifade değerlendirici (+ − × ÷, parantez). Kullanılan sayılar
/// [used] listesine eklenir. Geçersizse null.
double? evalExpr(String src, List<int> used) {
  final s = src.replaceAll('×', '*').replaceAll('x', '*').replaceAll('X', '*').replaceAll('÷', '/').replaceAll('−', '-').replaceAll(' ', '');
  var i = 0;
  late double? Function() expr;
  double? atom() {
    if (i >= s.length) return null;
    if (s[i] == '(') {
      i++;
      final v = expr();
      if (v == null || i >= s.length || s[i] != ')') return null;
      i++;
      return v;
    }
    final start = i;
    while (i < s.length && RegExp(r'\d').hasMatch(s[i])) {
      i++;
    }
    if (start == i) return null;
    final n = int.parse(s.substring(start, i));
    used.add(n);
    return n.toDouble();
  }

  double? term() {
    var v = atom();
    while (v != null && i < s.length && (s[i] == '*' || s[i] == '/')) {
      final op = s[i++];
      final r = atom();
      if (r == null) return null;
      if (op == '/' && r == 0) return null;
      v = op == '*' ? v * r : v / r;
    }
    return v;
  }

  expr = () {
    var v = term();
    while (v != null && i < s.length && (s[i] == '+' || s[i] == '-')) {
      final op = s[i++];
      final r = term();
      if (r == null) return null;
      v = op == '+' ? v + r : v - r;
    }
    return v;
  };
  final v = expr();
  return (v == null || i != s.length) ? null : v;
}

/// Çözüm doğru mu: dört sayının hepsi birer kez ve sonuç 24.
bool check24(String answer, List<int> numbers) {
  final used = <int>[];
  final v = evalExpr(answer, used);
  if (v == null || (v - 24).abs() > 1e-9) return false;
  final a = [...used]..sort();
  final b = [...numbers]..sort();
  return a.length == b.length && List.generate(a.length, (k) => a[k] == b[k]).every((x) => x);
}

// ------------------------------------------------------------ alışkanlık serisi

/// [days] (yyyy-aa-gg) içinden bugün ya da dün biten ardışık gün sayısı.
int habitStreak(Iterable<String> days, DateTime now) {
  final set = days.toSet();
  var d = DateTime(now.year, now.month, now.day);
  if (!set.contains(dayKey(d))) d = d.subtract(const Duration(days: 1));
  var n = 0;
  while (set.contains(dayKey(d))) {
    n++;
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return n;
}

// ------------------------------------------------------------ namaz vakti

class PrayerCity {
  final String name;
  final double lat, lng;
  const PrayerCity(this.name, this.lat, this.lng);
}

final List<PrayerCity> kPrayerCities = [
  for (final line in kCityData.trim().split('\n'))
    () {
      final p = line.split('|');
      return PrayerCity(p[0], double.parse(p[1]), double.parse(p[2]));
    }(),
];

PrayerCity prayerCity(String name) =>
    kPrayerCities.firstWhere((c) => c.name == name, orElse: () => kPrayerCities.firstWhere((c) => c.name == 'İstanbul'));

/// Çizelge girdisi: [at] anından itibaren gösterilecek sıradaki vakit.
class PrayerSlot {
  final DateTime at;
  final int index;
  final DateTime time;
  const PrayerSlot(this.at, this.index, this.time);
}

/// [from] gününden başlayarak [days] günlük "sıradaki vakit" çizelgesi.
/// Saat dilimi cihazın o tarihteki yerel farkıdır (widget bulunduğunuz yer içindir).
List<PrayerSlot> prayerSchedule(DateTime from, PrayerCity c, String method, {int days = 2}) {
  final m = methodById(method);
  final times = <(int, DateTime)>[];
  for (var k = 0; k <= days; k++) {
    final d = DateTime(from.year, from.month, from.day + k);
    final tz = DateTime(d.year, d.month, d.day, 12).timeZoneOffset.inMinutes / 60;
    final pd = prayerTimes(d, c.lat, c.lng, tz, m);
    for (var i = 0; i < 6; i++) {
      final t = pd.times[i];
      if (t != null) times.add((i, t));
    }
  }
  final out = <PrayerSlot>[];
  var prev = from;
  for (final (i, t) in times) {
    if (!t.isAfter(from)) continue;
    out.add(PrayerSlot(prev, i, t));
    prev = t;
  }
  return out;
}

// ------------------------------------------------------------ döviz (ECB)

/// ECB günlük XML'inden (eurofxref-daily.xml) EUR tabanlı kurlar ve tarih.
({Map<String, double> rates, String date})? parseEcb(String xml) {
  final rates = <String, double>{'EUR': 1};
  for (final m in RegExp(r"currency=['\x22]([A-Z]{3})['\x22]\s+rate=['\x22]([0-9.]+)['\x22]").allMatches(xml)) {
    final v = double.tryParse(m.group(2)!);
    if (v != null && v > 0) rates[m.group(1)!] = v;
  }
  final date = RegExp(r"time=['\x22](\d{4}-\d{2}-\d{2})['\x22]").firstMatch(xml)?.group(1) ?? '';
  return rates.length < 3 ? null : (rates: rates, date: date);
}

/// Çapraz kur: 1 [base] kaç [quote].
double? crossRate(Map<String, double> rates, String base, String quote) {
  final b = rates[base], q = rates[quote];
  if (b == null || q == null) return null;
  return q / b;
}

const kEcbUrl = 'https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml';
const kFxCurrencies = [
  'EUR', 'USD', 'TRY', 'GBP', 'CHF', 'JPY', 'CNY', 'SEK', 'NOK', 'DKK', 'PLN', 'CZK', 'HUF', 'RON', 'AUD', 'CAD',
  'INR', 'IDR', 'MYR', 'THB', 'KRW', 'PHP', 'ILS', 'BRL', 'MXN', 'ZAR', 'SGD', 'HKD', 'NZD', 'ISK',
];
