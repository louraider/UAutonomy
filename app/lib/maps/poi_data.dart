import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';

/// Вид важливого місця на карті: значок, колір, назва фільтра.
class PoiCategory {
  const PoiCategory(
    this.id,
    this.labelUk,
    this.icon,
    this.color, {
    required this.labelEn,
    this.onByDefault = true,
  });

  final String id;
  final String labelUk;
  final String labelEn;
  String get label => tr(labelUk, labelEn);
  final IconData icon;
  final Color color;

  /// АЗС за замовчуванням сховані: їх багато, а в біді вони рідше потрібні.
  final bool onByDefault;
}

/// Порядок тут - порядок фільтрів над картою. Ідентифікатори збігаються з
/// tools/maps/pois.py (CATEGORIES).
const poiCategories = <PoiCategory>[
  PoiCategory(
    'shelter',
    'Укриття',
    Icons.shield,
    Color(0xFF5B3FC4),
    labelEn: 'Shelters',
  ),
  PoiCategory(
    'resilience',
    'Пункти незламності',
    Icons.bolt,
    Color(0xFFB8860B),
    labelEn: 'Invincibility points (heat, power)',
  ),
  PoiCategory(
    'medical',
    'Лікарні',
    Icons.local_hospital,
    Color(0xFFC42B1C),
    labelEn: 'Hospitals',
  ),
  PoiCategory(
    'pharmacy',
    'Аптеки',
    Icons.medication,
    Color(0xFF1E8A4C),
    labelEn: 'Pharmacies',
  ),
  PoiCategory(
    'water',
    'Вода',
    Icons.water_drop,
    Color(0xFF1F6FD1),
    labelEn: 'Water',
  ),
  PoiCategory(
    'police',
    'Поліція',
    Icons.local_police,
    Color(0xFF1B2F6B),
    labelEn: 'Police',
  ),
  PoiCategory(
    'fire',
    'Пожежні',
    Icons.fire_truck,
    Color(0xFFD9541E),
    labelEn: 'Fire stations',
  ),
  PoiCategory(
    'fuel',
    'АЗС',
    Icons.local_gas_station,
    Color(0xFF55606E),
    labelEn: 'Petrol stations',
    onByDefault: false,
  ),
];

PoiCategory? poiCategory(String id) =>
    poiCategories.where((c) => c.id == id).firstOrNull;

/// Одне місце з pois.json.
class Poi {
  const Poi({
    required this.lon,
    required this.lat,
    required this.category,
    this.name = '',
    this.kind = '',
    this.address = '',
    this.hours = '',
    this.phone = '',
    this.note = '',
    this.source = 'osm',
  });

  final double lon;
  final double lat;
  final String category;
  final String name;
  final String kind;
  final String address;
  final String hours;
  final String phone;
  final String note;

  /// Ключ джерела в [PoiSet.sources]: "osm" або офіційний набір громади.
  final String source;

  /// Джерело точок, які позначили користувачі застосунку.
  static const people = 'people';

  bool get official => source != 'osm' && source != people;

  /// Заголовок для картки: назва, а якщо її немає - вид («Укриття»).
  String get title => name.isNotEmpty ? name : kind;
}

/// Звідки дані: назва набору, хто видав, ліцензія.
class PoiSource {
  const PoiSource({
    this.title = '',
    this.publisher = '',
    this.license = '',
    this.url = '',
  });

  final String title;
  final String publisher;
  final String license;
  final String url;

  /// «Київська міська рада, CC-BY-4.0».
  String get credit => [
    publisher.isNotEmpty ? publisher : title,
    license,
  ].where((s) => s.isNotEmpty).join(', ');
}

/// Важливі місця однієї області (файл pois.json у пакеті карти).
class PoiSet {
  const PoiSet(this.items, {this.source = '', this.sources = const {}});

  static const empty = PoiSet([]);

  final List<Poi> items;
  final String source;
  final Map<String, PoiSource> sources;

  /// Офіційні джерела, які справді є серед точок (для підпису на карті).
  List<PoiSource> get officialSources {
    final used = {for (final p in items) p.source};
    return [
      for (final e in sources.entries)
        if (e.key != 'osm' && used.contains(e.key)) e.value,
    ];
  }

  bool get isEmpty => items.isEmpty;

  /// Скільки місць кожного виду (для підписів фільтрів).
  Map<String, int> get counts {
    final m = <String, int>{};
    for (final p in items) {
      m[p.category] = (m[p.category] ?? 0) + 1;
    }
    return m;
  }

  /// Місця увімкнених видів у прямокутнику, не більше [limit].
  ///
  /// Коли місць більше за [limit]:
  /// - кожен вид отримує свою частку, тож кілька пунктів незламності не
  ///   губляться серед тисяч укриттів; невикористане віддаємо важливішим
  ///   видам (порядок [poiCategories]);
  /// - у межах виду беремо місця рівномірно по екрану: рамку ділимо на
  ///   клітинки й по черзі беремо з кожної наступне. Раніше бралися перші
  ///   [limit] з файлу, і в Києві на весь екран було видно лише південь.
  ///
  /// Результат упорядковано за видом: шар малює його задом наперед, тож
  /// укриття лягають зверху.
  List<Poi> visible({
    required Set<String> enabled,
    required double west,
    required double south,
    required double east,
    required double north,
    int limit = 400,
  }) {
    final groups = <List<Poi>>[
      for (final c in poiCategories)
        if (enabled.contains(c.id))
          [
            for (final p in items)
              if (p.category == c.id &&
                  p.lon >= west &&
                  p.lon <= east &&
                  p.lat >= south &&
                  p.lat <= north)
                p,
          ],
    ]..removeWhere((g) => g.isEmpty);
    final total = groups.fold<int>(0, (n, g) => n + g.length);
    if (total <= limit) return [for (final g in groups) ...g];

    // Частки: порівну, потім залишок по черзі важливішим видам.
    final quota = [
      for (final g in groups) math.min<int>(g.length, limit ~/ groups.length),
    ];
    var left = limit - quota.fold<int>(0, (n, q) => n + q);
    while (left > 0) {
      var gave = false;
      for (var i = 0; i < groups.length && left > 0; i++) {
        if (quota[i] < groups[i].length) {
          final add = math.min<int>(left, groups[i].length - quota[i]);
          quota[i] += add;
          left -= add;
          gave = true;
        }
      }
      if (!gave) break;
    }
    return [
      for (var i = 0; i < groups.length; i++)
        ..._spread(groups[i], quota[i], west, south, east, north),
    ];
  }

  /// [n] місць із [l], рівномірно по рамці.
  static List<Poi> _spread(
    List<Poi> l,
    int n,
    double west,
    double south,
    double east,
    double north,
  ) {
    if (l.length <= n) return l;
    // Клітинок приблизно стільки, скільки місць треба взяти.
    final side = math.max(1, math.sqrt(n).ceil());
    final w = (east - west) / side, h = (north - south) / side;
    final cells = <int, List<Poi>>{};
    for (final p in l) {
      final x = w > 0 ? math.min(side - 1, ((p.lon - west) / w).floor()) : 0;
      final y = h > 0 ? math.min(side - 1, ((p.lat - south) / h).floor()) : 0;
      (cells[y * side + x] ??= []).add(p);
    }
    final queues = cells.values.toList();
    final out = <Poi>[];
    for (var round = 0; out.length < n; round++) {
      var any = false;
      for (final q in queues) {
        if (round >= q.length) continue;
        any = true;
        out.add(q[round]);
        if (out.length == n) break;
      }
      if (!any) break;
    }
    return out;
  }

  static PoiSet parse(String text) {
    final doc = jsonDecode(text);
    if (doc is! Map<String, dynamic> || doc['v'] != 1) return empty;
    String s(List<dynamic> r, int i) =>
        i < r.length && r[i] is String ? r[i] as String : '';
    final items = <Poi>[];
    for (final r in (doc['items'] as List<dynamic>? ?? const [])) {
      if (r is! List<dynamic> || r.length < 3) continue;
      final lon = r[0], lat = r[1];
      if (lon is! num || lat is! num) continue;
      final cat = s(r, 2);
      // Невідомий вид (новіший файл, старіший застосунок) пропускаємо.
      if (poiCategory(cat) == null) continue;
      items.add(
        Poi(
          lon: lon.toDouble(),
          lat: lat.toDouble(),
          category: cat,
          name: s(r, 3),
          kind: s(r, 4),
          address: s(r, 5),
          hours: s(r, 6),
          phone: s(r, 7),
          note: s(r, 8),
          source: s(r, 9).isEmpty ? 'osm' : s(r, 9),
        ),
      );
    }
    final sources = <String, PoiSource>{};
    final raw = doc['sources'];
    if (raw is Map<String, dynamic>) {
      for (final e in raw.entries) {
        final v = e.value;
        if (v is! Map<String, dynamic>) continue;
        String f(String k) => v[k] is String ? v[k] as String : '';
        sources[e.key] = PoiSource(
          title: f('title'),
          publisher: f('publisher'),
          license: f('license'),
          url: f('url'),
        );
      }
    }
    return PoiSet(
      items,
      source: doc['source'] as String? ?? '',
      sources: sources,
    );
  }

  /// pois.json лежить у тій самій теці пакета, що й файл `.pmtiles`.
  /// Старі пакети карт його не мають - тоді позначок просто немає.
  static Future<PoiSet> loadBeside(String mapPath) async {
    final file = File('${File(mapPath).parent.path}/pois.json');
    try {
      if (!await file.exists()) return empty;
      final text = await file.readAsString();
      // Розбір у фоні: у великих містах це тисячі записів.
      return await Isolate.run(() => parse(text));
    } catch (_) {
      return empty;
    }
  }
}
