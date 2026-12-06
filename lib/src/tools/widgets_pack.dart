/// Widget paketi: saat, tarih, geri sayım, not ve pil kutucuklarından oluşan
/// bir pano. Uygulama içinde (ör. tablette masa ekranı olarak) tam ekran
/// gösterilir; her kutucuk PNG olarak kaydedilebilir. Android'de her tür,
/// ana ekran widget'ı (AppWidget) olarak da eklenir ve panodaki kendi türünün
/// ilk kutucuğunu gösterir (veri home_widget ile aktarılır). iOS WidgetKit
/// uzantısının kaynakları merkez uygulamanın ios_widget/ klasöründedir.
library;

import 'dart:async';
import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:studio_core/apps/apps.dart';

import '../common.dart';
import '../core.dart';
import '../platform/native.dart';
import '../prayer.dart' show qiblaBearing, prayerMethods;
import '../widgets_ek6.dart';

const List<String> kWidgetTypes = ['clock', 'date', 'countdown', 'note', 'battery', 'prayer', 'puzzle', 'habit', 'tally', 'fx'];

/// Kutucuğa dokununca araç içinde iş yapan türler (düzenleme uzun basışta).
const Set<String> kTapTypes = {'puzzle', 'habit', 'tally'};

class BoardItem {
  final String id;
  final String type;
  final int palette;
  final String title;
  final String text;
  final DateTime? date;

  /// Türe özgü durum: namaz {city, method}, bulmaca {solved: [gün]}, alışkanlık
  /// {days: [gün]}, sayaç {count, ts}, döviz {base, quote, rate, asOf}.
  final Map<String, Object?> extra;
  const BoardItem({
    required this.id,
    required this.type,
    this.palette = kDefaultPalette,
    this.title = '',
    this.text = '',
    this.date,
    this.extra = const {},
  });

  BoardItem withExtra(Map<String, Object?> e) =>
      BoardItem(id: id, type: type, palette: palette, title: title, text: text, date: date, extra: {...extra, ...e});

  List<String> strings(String k) => [for (final x in (extra[k] as List?) ?? const []) if (x is String) x];

  Map<String, Object?> toJson() => {
        'id': id,
        'type': type,
        'palette': palette,
        'title': title,
        'text': text,
        'date': date?.toIso8601String(),
        if (extra.isNotEmpty) 'extra': extra,
      };

  static BoardItem? fromJson(Map<String, Object?> j) {
    final type = j['type'];
    if (j['id'] is! String || type is! String || !kWidgetTypes.contains(type)) return null;
    return BoardItem(
      id: j['id'] as String,
      type: type,
      palette: ((j['palette'] as num?)?.toInt() ?? kDefaultPalette).clamp(0, kPalettes.length - 1),
      title: j['title'] as String? ?? '',
      text: j['text'] as String? ?? '',
      date: j['date'] is String ? DateTime.tryParse(j['date'] as String) : null,
      extra: j['extra'] is Map ? Map<String, Object?>.from(j['extra'] as Map) : const {},
    );
  }
}

/// Tek bir kutucuk (dakikada bir yenilenir).
class BoardTile extends StatelessWidget {
  final ToolContext t;
  final BoardItem item;
  final DateTime now;
  final int? battery;
  const BoardTile({super.key, required this.t, required this.item, required this.now, this.battery});

  @override
  Widget build(BuildContext context) {
    final p = kPalettes[item.palette];
    final loc = MaterialLocalizations.of(context);
    final fg = Color(p[3]);
    Widget big(String s) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(s, style: TextStyle(color: fg, fontSize: 56, fontWeight: FontWeight.w900, height: 1.05)),
        );
    Widget small(String s) => Text(s,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 15, fontWeight: FontWeight.w600));
    final List<Widget> body;
    switch (item.type) {
      case 'clock':
        body = [
          big(loc.formatTimeOfDay(TimeOfDay.fromDateTime(now), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))),
          small(loc.formatFullDate(now)),
        ];
      case 'date':
        body = [big('${now.day}'), small(loc.formatMonthYear(now))];
      case 'countdown':
        final d = item.date;
        if (d == null) {
          body = [small(L(t, 'pick_date'))];
        } else {
          final c = countdown(now, d);
          body = [
            small(item.title.isEmpty ? L(t, 'countdown') : item.title),
            big(c.$1 < 0 ? L(t, 'passed') : '${c.$1}'),
            if (c.$1 >= 0) small('${L(t, 'days')} · ${c.$2} ${L(t, 'hours_short')} ${c.$3} ${L(t, 'minutes_short')}'),
          ];
        }
      case 'note':
        body = [
          if (item.title.isNotEmpty) small(item.title),
          Text(item.text.isEmpty ? '…' : item.text,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: fg, fontSize: 20, fontWeight: FontWeight.w700)),
        ];
      case 'prayer':
        final city = prayerCity(item.extra['city'] as String? ?? 'İstanbul');
        final slots = prayerSchedule(now, city, item.extra['method'] as String? ?? 'diyanet', days: 1);
        final names = Ls(t, 'pr_names');
        body = slots.isEmpty
            ? [small(city.name)]
            : [
                small('${names[slots.first.index]} · ${city.name}'),
                big(loc.formatTimeOfDay(TimeOfDay.fromDateTime(slots.first.time), alwaysUse24HourFormat: true)),
                small('${L(t, 'pr_qibla')} ${qiblaBearing(city.lat, city.lng).round()}°'),
              ];
      case 'puzzle':
        final n = puzzleFor(now);
        final solved = item.strings('solved');
        body = [
          small(L(t, 'w_puzzle')),
          big(n.join('  ')),
          small('${L(t, 'pz_streak')}: ${habitStreak(solved, now)}${solved.contains(dayKey(now)) ? ' ✓' : ''}'),
        ];
      case 'habit':
        final days = item.strings('days');
        final done = days.contains(dayKey(now));
        body = [
          small(item.title.isEmpty ? L(t, 'w_habit') : item.title),
          big('${habitStreak(days, now)}'),
          small('${L(t, 'pz_streak')} · ${L(t, done ? 'hb_today' : 'hb_todo')}'),
        ];
      case 'tally':
        body = [
          small(item.title.isEmpty ? L(t, 'w_tally') : item.title),
          big('${(item.extra['count'] as num?)?.toInt() ?? 0}'),
        ];
      case 'fx':
        final base = item.extra['base'] as String? ?? 'EUR', quote = item.extra['quote'] as String? ?? 'TRY';
        final rate = (item.extra['rate'] as num?)?.toDouble();
        body = [
          small('1 $base'),
          big(rate == null ? '…' : '${fxText(rate)} $quote'),
          small(item.extra['asOf'] as String? ?? L(t, 'fx_none')),
        ];
      default:
        body = battery == null
            ? [small(t.tx(kIsWeb ? 'web_unavailable' : 'not_available'))]
            : [
                Icon(Icons.battery_std_rounded, color: fg, size: 34),
                big('%$battery'),
              ];
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(p[1]), Color(p[0])]),
        border: Border.all(color: Color(p[2]).withValues(alpha: 0.5), width: 1.5),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final w in body) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: w),
      ]),
    );
  }
}

class WidgetPackTool extends StatefulWidget {
  final ToolContext t;
  const WidgetPackTool(this.t, {super.key});
  @override
  State<WidgetPackTool> createState() => _WidgetPackState();
}

class _WidgetPackState extends State<WidgetPackTool> {
  ToolContext get t => widget.t;
  List<BoardItem> _items = [];
  DateTime _now = DateTime.now();
  Timer? _timer;
  int? _battery;
  bool _extras = false;
  bool _canPin = false;
  final Map<String, GlobalKey> _keys = {};

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    () async {
      final l = await t.store.readList('board');
      final ex = await extrasOpen(t);
      int? b;
      if (!kIsWeb) {
        try {
          b = await Battery().batteryLevel.timeout(const Duration(seconds: 2));
        } catch (_) {
          b = null;
        }
      }
      if (!mounted) return;
      setState(() {
        _items = l.map(BoardItem.fromJson).whereType<BoardItem>().toList();
        if (_items.isEmpty) {
          _items = [
            BoardItem(id: 'c', type: 'clock'),
            BoardItem(id: 'd', type: 'date', palette: 1),
          ];
        }
        _battery = b;
        _extras = ex;
      });
      if (KisiselNative.android) {
        await KisiselNative.enable(NativeFeature.widgets);
        final pin = await KisiselNative.canPinWidgets();
        if (mounted) setState(() => _canPin = pin);
      }
      await _syncTally();
      await _refreshFx();
      await _pushNative();
    }();
  }

  /// Android widget'ında dokunarak artırılan sayaç değerini geri okur.
  Future<void> _syncTally() async {
    final it = _items.where((x) => x.type == 'tally').firstOrNull;
    if (it == null) return;
    final n = await KisiselNative.readWidget('w_tally');
    if (n == null || !mounted) return;
    final count = (n['count'] as num?)?.toInt(), ts = (n['ts'] as num?)?.toInt() ?? 0;
    if (count != null && ts > ((it.extra['ts'] as num?)?.toInt() ?? 0)) {
      _set([for (final x in _items) x.id == it.id ? x.withExtra({'count': count, 'ts': ts}) : x], push: false);
    }
  }

  /// Döviz kutucukları için ECB günlük kurları (en çok 6 saatte bir).
  Future<void> _refreshFx() async {
    final fx = _items.where((x) => x.type == 'fx').toList();
    if (fx.isEmpty) return;
    final fresh = fx.every((x) => DateTime.now().millisecondsSinceEpoch - ((x.extra['fetched'] as num?)?.toInt() ?? 0) < 6 * 3600 * 1000);
    if (fresh) return;
    try {
      final r = await http.get(Uri.parse(kEcbUrl)).timeout(const Duration(seconds: 8));
      final p = r.statusCode == 200 ? parseEcb(r.body) : null;
      if (p == null || !mounted) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      _set([
        for (final x in _items)
          x.type == 'fx'
              ? x.withExtra({
                  'rate': crossRate(p.rates, x.extra['base'] as String? ?? 'EUR', x.extra['quote'] as String? ?? 'TRY'),
                  'asOf': p.date,
                  'fetched': now,
                })
              : x,
      ], push: false);
    } catch (_) {
      // Çevrimdışı: son kur gösterilmeye devam eder.
    }
  }

  /// Dokunma: bulmacayı çöz, alışkanlığı işaretle, sayacı artır; diğerleri düzenlenir.
  Future<void> _tap(BoardItem it) async {
    final today = dayKey(DateTime.now());
    switch (it.type) {
      case 'tally':
        _set([
          for (final x in _items)
            x.id == it.id
                ? x.withExtra({'count': ((x.extra['count'] as num?)?.toInt() ?? 0) + 1, 'ts': DateTime.now().millisecondsSinceEpoch})
                : x,
        ]);
      case 'habit':
        final days = it.strings('days');
        final next = days.contains(today) ? [for (final d in days) if (d != today) d] : [...days, today];
        // En çok son 400 gün tutulur.
        next.sort();
        _set([for (final x in _items) x.id == it.id ? x.withExtra({'days': next.length > 400 ? next.sublist(next.length - 400) : next}) : x]);
      case 'puzzle':
        if (it.strings('solved').contains(today)) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(L(t, 'pz_ok'))));
          return;
        }
        final ok = await solvePuzzleDialog(context, t, puzzleFor(DateTime.now()));
        if (ok == true && mounted) {
          _set([for (final x in _items) x.id == it.id ? x.withExtra({'solved': [...it.strings('solved'), today]}) : x]);
        }
      default:
        await _edit(it);
    }
  }

  /// Ana ekran widget'larına veri: her türün ilk kutucuğu.
  Future<void> _pushNative() {
    if (!KisiselNative.android && !KisiselNative.ios) return Future<void>.value();
    final data = <String, String>{};
    for (final type in kWidgetTypes) {
      final it = _items.where((x) => x.type == type).firstOrNull;
      final p = kPalettes[it?.palette ?? 0];
      data['w_$type'] = jsonEncode({
        'c0': p[0], 'c1': p[1], 'c2': p[2], 'fg': p[3],
        'title': it?.title ?? '',
        'text': it?.text ?? '',
        'date': it?.date?.millisecondsSinceEpoch ?? 0,
        'days': L(t, 'days'),
        'hours': L(t, 'hours_short'),
        'passed': L(t, 'passed'),
        'pick': L(t, 'pick_date'),
        'label': L(t, 'w_$type'),
        if (it != null) ...nativeExtra(t, it, DateTime.now()),
      });
    }
    return KisiselNative.pushWidgets(data);
  }

  Future<void> _pin(BoardItem it) async {
    // Bu kutucuk kendi türünün ilki değilse başa alınır (widget ilkini gösterir).
    final first = _items.firstWhere((x) => x.type == it.type);
    if (first.id != it.id) {
      _set([it, for (final x in _items) if (x.id != it.id) x]);
    }
    await _pushNative();
    final ok = await KisiselNative.pinWidget(it.type);
    if (!ok && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t.tx('not_available'))));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _set(List<BoardItem> l, {bool push = true}) {
    setState(() => _items = l);
    t.store.writeList('board', [for (final x in l) x.toJson()]);
    if (push) unawaited(_pushNative());
  }

  Future<void> _edit([BoardItem? e]) async {
    var type = e?.type ?? 'clock';
    var palette = e?.palette ?? 0;
    var date = e?.date ?? DateTime.now().add(const Duration(days: 30));
    var city = e?.extra['city'] as String? ?? 'İstanbul';
    var method = e?.extra['method'] as String? ?? 'diyanet';
    var base = e?.extra['base'] as String? ?? 'EUR';
    var quote = e?.extra['quote'] as String? ?? (t.lang == 'tr' ? 'TRY' : 'USD');
    final title = TextEditingController(text: e?.title ?? '');
    final text = TextEditingController(text: e?.text ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(L(t, e == null ? 'add' : 'edit')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Pick<String>(
                  label: L(t, 'widget_type'),
                  values: kWidgetTypes,
                  text: (k) => L(t, 'w_$k'),
                  value: type,
                  onChanged: (k) => set(() => type = k),
                ),
                if (type == 'countdown' || type == 'note' || type == 'tally') AppTextField(controller: title, label: L(t, 'title')),
                if (type == 'habit') AppTextField(controller: title, label: L(t, 'hb_name')),
                if (type == 'prayer') ...[
                  Pick<String>(
                    label: L(t, 'pr_city'),
                    values: [for (final c in kPrayerCities) c.name],
                    text: (k) => k,
                    value: city,
                    onChanged: (k) => set(() => city = k),
                  ),
                  Pick<String>(
                    label: L(t, 'pr_method'),
                    values: [for (final m in prayerMethods) m.id],
                    text: (k) => prayerMethods.firstWhere((m) => m.id == k).name,
                    value: method,
                    onChanged: (k) => set(() => method = k),
                  ),
                ],
                if (type == 'puzzle') Text(L(t, 'pz_rule')),
                if (type == 'fx') ...[
                  Pick<String>(label: L(t, 'fx_base'), values: kFxCurrencies, text: (k) => k, value: base, onChanged: (k) => set(() => base = k)),
                  Pick<String>(label: L(t, 'fx_quote'), values: kFxCurrencies, text: (k) => k, value: quote, onChanged: (k) => set(() => quote = k)),
                  Text(L(t, 'fx_note'), style: const TextStyle(fontSize: 12)),
                ],
                if (type == 'countdown')
                  DateRow(label: L(t, 'pick_date'), value: date, onChanged: (x) => set(() => date = x), first: DateTime(2000)),
                if (type == 'note') AppTextField(controller: text, label: L(t, 'note_text'), maxLines: 4),
                const SizedBox(height: 8),
                PaletteRow(
                  palettes: kPalettes,
                  selected: palette,
                  free: kFreePalettes,
                  unlocked: _extras,
                  onChanged: (i) => set(() => palette = i),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t.core('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t.core('ok'))),
          ],
        ),
      ),
    );
    if (ok == true) {
      final n = BoardItem(
        id: e?.id ?? '${DateTime.now().microsecondsSinceEpoch}',
        type: type,
        palette: palette,
        title: title.text.trim(),
        text: text.text.trim(),
        date: type == 'countdown' ? date : null,
        extra: {
          if (e != null && e.type == type) ...e.extra,
          if (type == 'prayer') ...{'city': city, 'method': method},
          if (type == 'fx') ...{'base': base, 'quote': quote, 'fetched': 0},
        },
      );
      _set([for (final x in _items) x.id == n.id ? n : x, if (e == null) n]);
      if (type == 'fx') unawaited(_refreshFx().then((_) => _pushNative()));
    }
    title.dispose();
    text.dispose();
  }

  Future<void> _full() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (c) => _FullBoard(t: t, items: _items, battery: _battery),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 700;
    return ToolList(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GridView.count(
          crossAxisCount: wide ? 3 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          children: [
            for (final it in _items)
              GestureDetector(
                onTap: () => _tap(it),
                onLongPress: () => _menu(it),
                child: RepaintBoundary(
                  key: _keys.putIfAbsent(it.id, GlobalKey.new),
                  child: BoardTile(t: t, item: it, now: _now, battery: _battery),
                ),
              ),
          ],
        ),
      ),
      AppButton(label: L(t, 'add'), icon: Icons.add_rounded, onPressed: () => _edit()),
      AppButton(label: L(t, 'fullscreen'), icon: Icons.fullscreen_rounded, onPressed: _items.isEmpty ? null : _full),
      if (!_extras) UnlockButton(t: t, onUnlocked: () => setState(() => _extras = true)),
      AppInfoCard(L(t, KisiselNative.android ? 'widget_note_android' : 'widget_note'), icon: Icons.info_outline_rounded),
    ]);
  }

  Future<void> _menu(BoardItem it) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (kTapTypes.contains(it.type))
            ListTile(leading: const Icon(Icons.edit_rounded), title: Text(L(t, 'edit')), onTap: () => Navigator.pop(c, 'edit')),
          if (_canPin)
            ListTile(leading: const Icon(Icons.add_to_home_screen_rounded), title: Text(L(t, 'add_home')), onTap: () => Navigator.pop(c, 'pin')),
          ListTile(leading: const Icon(Icons.download_rounded), title: Text(L(t, 'save_png')), onTap: () => Navigator.pop(c, 'png')),
          ListTile(leading: const Icon(Icons.delete_outline_rounded), title: Text(L(t, 'delete')), onTap: () => Navigator.pop(c, 'del')),
        ]),
      ),
    );
    if (!mounted) return;
    if (a == 'del') _set([for (final x in _items) if (x.id != it.id) x]);
    if (a == 'edit') await _edit(it);
    if (a == 'pin') await _pin(it);
    if (a == 'png') {
      final png = await capturePng(_keys[it.id]!);
      if (png != null && mounted) await saveBytesAs(context, t, 'widget_${it.type}.png', png);
    }
  }
}

class _FullBoard extends StatefulWidget {
  final ToolContext t;
  final List<BoardItem> items;
  final int? battery;
  const _FullBoard({required this.t, required this.items, this.battery});
  @override
  State<_FullBoard> createState() => _FullBoardState();
}

class _FullBoardState extends State<_FullBoard> {
  DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final cols = size.width > size.height ? 3 : 2;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(children: [
          GridView.count(
            padding: const EdgeInsets.all(16),
            crossAxisCount: cols,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            children: [for (final it in widget.items) BoardTile(t: widget.t, item: it, now: _now, battery: widget.battery)],
          ),
          Positioned(
            right: 8,
            top: 8,
            child: IconButton.filledTonal(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
          ),
        ]),
      ),
    );
  }
}

/// Kur metni (büyüklüğe göre hane).
String fxText(double v) => v >= 100 ? v.toStringAsFixed(1) : (v >= 1 ? v.toStringAsFixed(3) : v.toStringAsFixed(5));

/// Yerel widget için ek alanlar: [sched] (zamanla değişen satırlar; yerel taraf
/// şimdiki zamana uyanı gösterir), sayaç için count/ts.
Map<String, Object?> nativeExtra(ToolContext t, BoardItem it, DateTime now) {
  String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  switch (it.type) {
    case 'prayer':
      final city = prayerCity(it.extra['city'] as String? ?? 'İstanbul');
      final names = Ls(t, 'pr_names');
      final q = '${L(t, 'pr_qibla')} ${qiblaBearing(city.lat, city.lng).round()}°';
      return {
        'title': city.name,
        'sched': [
          for (final s in prayerSchedule(now, city, it.extra['method'] as String? ?? 'diyanet'))
            {'t': s.at.millisecondsSinceEpoch, 'big': hm(s.time), 'small': '${names[s.index]} · $q'},
        ],
      };
    case 'puzzle':
      final solved = it.strings('solved');
      final today = DateTime(now.year, now.month, now.day);
      return {
        'title': L(t, 'w_puzzle'),
        'sched': [
          for (var k = 0; k < 7; k++)
            () {
              final d = DateTime(today.year, today.month, today.day + k);
              final streak = k <= 1 ? habitStreak(solved, d) : 0;
              return {'t': d.millisecondsSinceEpoch, 'big': puzzleFor(d).join(' '), 'small': '${L(t, 'pz_streak')}: $streak'};
            }(),
        ],
      };
    case 'habit':
      final days = it.strings('days');
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = DateTime(today.year, today.month, today.day + 1);
      String line(DateTime d) => '${L(t, 'pz_streak')} · ${L(t, days.contains(dayKey(d)) ? 'hb_today' : 'hb_todo')}';
      return {
        'title': it.title.isEmpty ? L(t, 'w_habit') : it.title,
        'sched': [
          {'t': today.millisecondsSinceEpoch, 'big': '${habitStreak(days, today)}', 'small': line(today)},
          {'t': tomorrow.millisecondsSinceEpoch, 'big': '${habitStreak(days, tomorrow)}', 'small': line(tomorrow)},
        ],
      };
    case 'tally':
      return {
        'title': it.title.isEmpty ? L(t, 'w_tally') : it.title,
        'count': (it.extra['count'] as num?)?.toInt() ?? 0,
        'ts': (it.extra['ts'] as num?)?.toInt() ?? 0,
      };
    case 'fx':
      final rate = (it.extra['rate'] as num?)?.toDouble();
      final quote = it.extra['quote'] as String? ?? 'TRY';
      return {
        'title': '1 ${it.extra['base'] as String? ?? 'EUR'}',
        'sched': [
          {'t': 0, 'big': rate == null ? '…' : '${fxText(rate)} $quote', 'small': it.extra['asOf'] as String? ?? ''},
        ],
      };
  }
  return const {};
}

/// Günün 24 bulmacası çözüm penceresi.
Future<bool?> solvePuzzleDialog(BuildContext context, ToolContext t, List<int> numbers) {
  final c = TextEditingController();
  String? err;
  return showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(numbers.join('   '), textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(L(t, 'pz_rule')),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('pz-answer'),
            controller: c,
            keyboardType: TextInputType.visiblePassword,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(hintText: L(t, 'pz_answer'), errorText: err),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t.core('cancel'))),
          FilledButton(
            key: const ValueKey('pz-check'),
            onPressed: () {
              if (check24(c.text, numbers)) {
                Navigator.pop(d, true);
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(L(t, 'pz_ok'))));
              } else {
                set(() => err = L(t, 'pz_bad'));
              }
            },
            child: Text(t.core('ok')),
          ),
        ],
      ),
    ),
  );
}
