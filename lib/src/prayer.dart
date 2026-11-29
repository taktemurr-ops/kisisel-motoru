/// Namaz vakti ve kıble widget'ı için gök hesapları (saf Dart, cihazda).
/// Eğitim motorundaki hesapla aynıdır (egitim-motoru lib/src/astro.dart);
/// yöntem açıları kurumların yayımladığı değerlerdir. Dini hüküm vermez.
library;

import 'dart:math' as math;

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;
double _fix(double a, double b) {
  final r = a - b * (a / b).floorToDouble();
  return r < 0 ? r + b : r;
}

double _fixHour(double h) => _fix(h, 24);
double _fixAngle(double a) => _fix(a, 360);

/// Miladi tarihin (öğlen değil, gün başı UT) Jülyen günü.
double julianDay(int y, int m, int d) {
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = (y / 100).floor();
  final b = 2 - a + (a / 4).floor();
  return (365.25 * (y + 4716)).floorToDouble() + (30.6001 * (m + 1)).floorToDouble() + d + b - 1524.5;
}

/// Güneşin sapması (derece) ve zaman denklemi (saat).
({double decl, double eqt}) sunPosition(double jd) {
  final d = jd - 2451545.0;
  final g = _fixAngle(357.529 + 0.98560028 * d);
  final q = _fixAngle(280.459 + 0.98564736 * d);
  final l = _fixAngle(q + 1.915 * math.sin(_rad(g)) + 0.020 * math.sin(_rad(2 * g)));
  final e = 23.439 - 0.00000036 * d;
  final ra = _deg(math.atan2(math.cos(_rad(e)) * math.sin(_rad(l)), math.cos(_rad(l)))) / 15;
  final decl = _deg(math.asin(math.sin(_rad(e)) * math.sin(_rad(l))));
  final eqt = q / 15 - _fixHour(ra);
  return (decl: decl, eqt: eqt);
}

// ------------------------------------------------------------ namaz

/// Bir hesaplama yöntemi. Açılar derece; `ishaMinutes` doluysa yatsı, akşamdan
/// sonra sabit dakikadır. [adjust]: imsak, güneş, öğle, ikindi, akşam, yatsı
/// için dakika düzeltmesi (temkin).
class PrayerMethod {
  final String id;
  final String name;
  final double fajr;
  final double? isha;
  final int? ishaMinutes;
  final double maghribAngle;
  final List<int> adjust;
  const PrayerMethod(this.id, this.name, this.fajr,
      {this.isha, this.ishaMinutes, this.maghribAngle = 0, this.adjust = const [0, 0, 0, 0, 0, 0]});

  /// Ekranda gösterilen parametre özeti.
  String get summary {
    final i = ishaMinutes != null ? '${ishaMinutes}min' : '${isha!.toStringAsFixed(isha! % 1 == 0 ? 0 : 1)}°';
    final f = fajr.toStringAsFixed(fajr % 1 == 0 ? 0 : 1);
    final adj = adjust.any((a) => a != 0) ? ' · ±${adjust.join('/')}' : '';
    return '$f° / $i$adj';
  }
}

/// Yaygın yöntemler. Değerler kurumların yayımladığı açılardır.
const List<PrayerMethod> prayerMethods = [
  PrayerMethod('diyanet', 'Diyanet (Türkiye)', 18, isha: 17, adjust: [0, -7, 5, 4, 7, 0]),
  PrayerMethod('mwl', 'Muslim World League', 18, isha: 17),
  PrayerMethod('isna', 'ISNA (North America)', 15, isha: 15),
  PrayerMethod('egypt', 'Egyptian General Authority', 19.5, isha: 17.5),
  PrayerMethod('makkah', 'Umm al-Qura (Makkah)', 18.5, ishaMinutes: 90),
  PrayerMethod('karachi', 'Univ. of Islamic Sciences, Karachi', 18, isha: 18),
  PrayerMethod('tehran', 'Inst. of Geophysics, Tehran', 17.7, isha: 14, maghribAngle: 4.5),
  PrayerMethod('kuwait', 'Kuwait', 18, isha: 17.5),
  PrayerMethod('qatar', 'Qatar', 18, ishaMinutes: 90),
  PrayerMethod('singapore', 'MUIS (Singapore)', 20, isha: 18),
  PrayerMethod('france', 'UOIF (France)', 12, isha: 12),
];

PrayerMethod methodById(String id) => prayerMethods.firstWhere((m) => m.id == id, orElse: () => prayerMethods.first);

/// Bir günün vakitleri (yerel saat, `null`: o gün oluşmuyor).
class PrayerDay {
  final DateTime date;

  /// imsak, güneş, öğle, ikindi, akşam, yatsı
  final List<DateTime?> times;

  /// Kutup bölgesinde (güneş batmıyor/doğmuyor) oluşmayan vakitler "en yakın
  /// enlem" yöntemiyle bu enlemden alındıysa o enlem; aksi hâlde null.
  final double? nearestLat;
  const PrayerDay(this.date, this.times, {this.nearestLat});
  bool get approximated => nearestLat != null;
  DateTime? get fajr => times[0];
  DateTime? get sunrise => times[1];
  DateTime? get dhuhr => times[2];
  DateTime? get asr => times[3];
  DateTime? get maghrib => times[4];
  DateTime? get isha => times[5];
}

/// Namaz vakitlerini hesaplar. [tz]: o tarihteki UTC farkı (saat).
/// [hanafi]: ikindi için gölge oranı 2 (aksi 1).
///
/// Kutup bölgesinde güneş o gün hiç batmıyor ya da doğmuyorsa bazı vakitler
/// oluşmaz. Bu durumda, yüksek enlemli ülkelerdeki müftülüklerin ve Diyanet'in
/// yurt dışı takvimlerinde yaygın olan "en yakın enlem" (akrabü'l-bilad)
/// yöntemi uygulanır: oluşmayan vakitler, aynı boylamda bütün vakitlerin
/// oluştuğu en yakın enlemden alınır ve [PrayerDay.nearestLat] doldurulur.
PrayerDay prayerTimes(DateTime date, double lat, double lng, double tz, PrayerMethod m, {bool hanafi = false}) {
  final d = _prayerTimesAt(date, lat, lng, tz, m, hanafi);
  if (!d.times.contains(null)) return d;
  for (var step = 1; step <= 180; step++) {
    final l = lat - lat.sign * step * 0.5;
    if (l.sign != lat.sign && l != 0) break;
    final near = _prayerTimesAt(date, l, lng, tz, m, hanafi);
    if (_ordered(near)) {
      // Tutarlı bir dizi olsun diye öğle dışındaki bütün vakitler o enlemden alınır.
      return PrayerDay(d.date, [for (var i = 0; i < 6; i++) i == 2 ? (d.times[2] ?? near.times[2]) : near.times[i]],
          nearestLat: l);
    }
  }
  return d;
}

/// Bütün vakitler var, aynı takvim gününde ve sıralı mı?
bool _ordered(PrayerDay p) {
  final t = p.times;
  if (t.contains(null)) return false;
  for (var i = 0; i < 6; i++) {
    if (t[i]!.day != p.date.day) return false;
    if (i > 0 && !t[i]!.isAfter(t[i - 1]!)) return false;
  }
  return true;
}

PrayerDay _prayerTimesAt(DateTime date, double lat, double lng, double tz, PrayerMethod m, bool hanafi) {
  final jd = julianDay(date.year, date.month, date.day) - lng / (15 * 24);

  double midDay(double t) => _fixHour(12 - sunPosition(jd + t).eqt);

  double? angleTime(double angle, double t, {bool ccw = false}) {
    final decl = sunPosition(jd + t).decl;
    final noon = midDay(t);
    final c = (-math.sin(_rad(angle)) - math.sin(_rad(decl)) * math.sin(_rad(lat))) /
        (math.cos(_rad(decl)) * math.cos(_rad(lat)));
    if (c < -1 || c > 1) return null;
    final v = _deg(math.acos(c)) / 15;
    return noon + (ccw ? -v : v);
  }

  double? asrTime(double factor, double t) {
    final decl = sunPosition(jd + t).decl;
    final angle = -_deg(math.atan(1 / (factor + math.tan(_rad((lat - decl).abs())))));
    return angleTime(angle, t);
  }

  // İki yinelemeli kestirim (PrayTimes ile aynı).
  var est = <double?>[5, 6, 12, 13, 18, 18, 18];
  for (var it = 0; it < 2; it++) {
    final p = est.map((h) => (h ?? 12) / 24).toList();
    est = [
      angleTime(m.fajr, p[0], ccw: true),
      angleTime(0.833, p[1], ccw: true),
      midDay(p[2]),
      asrTime(hanafi ? 2 : 1, p[3]),
      angleTime(0.833, p[4]),
      m.maghribAngle > 0 ? angleTime(m.maghribAngle, p[5]) : angleTime(0.833, p[5]),
      m.isha != null ? angleTime(m.isha!, p[6]) : null,
    ];
  }
  final sunrise = est[1], sunset = est[4];
  double? fajr = est[0], isha = est[6];
  var maghrib = est[5];
  if (m.ishaMinutes != null && sunset != null) isha = sunset + m.ishaMinutes! / 60;

  // Yüksek enlem: açıya dayalı gece payı (vakit oluşmazsa ya da aşırı uzarsa).
  if (sunrise != null && sunset != null) {
    final night = 24 - (sunset - sunrise);
    final fp = m.fajr / 60 * night;
    if (fajr == null || (sunrise - fajr) > fp) fajr = sunrise - fp;
    if (m.isha != null) {
      final ip = m.isha! / 60 * night;
      if (isha == null || (isha - sunset) > ip) isha = sunset + ip;
    }
  }
  maghrib ??= sunset;

  final raw = <double?>[fajr, sunrise, est[2], est[3], maghrib, isha];
  final out = <DateTime?>[];
  final base = DateTime.utc(date.year, date.month, date.day);
  for (var i = 0; i < 6; i++) {
    final h = raw[i];
    if (h == null || h.isNaN) {
      out.add(null);
      continue;
    }
    final local = h + tz - lng / 15 + m.adjust[i] / 60;
    final minutes = (local * 60).round();
    final u = base.add(Duration(minutes: minutes));
    out.add(DateTime(u.year, u.month, u.day, u.hour, u.minute));
  }
  return PrayerDay(DateTime(date.year, date.month, date.day), out);
}

// ------------------------------------------------------------ kıble

const double kaabaLat = 21.422487, kaabaLng = 39.826206;

/// Kuzeyden saat yönünde kıble açısı (büyük daire).
double qiblaBearing(double lat, double lng) {
  final p1 = _rad(lat), p2 = _rad(kaabaLat), dl = _rad(kaabaLng - lng);
  final y = math.sin(dl);
  final x = math.cos(p1) * math.tan(p2) - math.sin(p1) * math.cos(dl);
  return _fixAngle(_deg(math.atan2(y, x)));
}
