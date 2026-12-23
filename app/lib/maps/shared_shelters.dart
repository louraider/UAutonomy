/// Спільні позначки укриттів: людина ділиться укриттям, яке перевірила, а
/// всі бачать точку, щойно її позначили троє різних людей.
///
/// Вимкнено, доки збірка не має `--dart-define=UAUTONOMY_SHARED_SHELTERS=true`:
/// тоді застосунок нічого не надсилає, не завантажує і не показує кнопок.
///
/// Сервер: site/api/shelters.mjs, правила підрахунку в site/api/_shelters.mjs.
/// Надсилаються лише точка, «відчинено / зачинено / прибрати» і випадковий
/// номер, щоб одна людина не рахувалася двічі. Назва й нотатки лишаються на
/// пристрої. Без зв'язку позначка чекає в черзі, а точки беруться з файлу.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/maps/nearest.dart';
import 'package:uautonomy/maps/poi_data.dart';
import 'package:uautonomy/safe_file.dart';

/// Області, де точок від людей немає з міркувань безпеки (як і в «Дії»), і
/// окупований Крим. Той самий список, що CLOSED на сервері.
const sharedShelterClosedRegions = {
  'donetska',
  'luhanska',
  'zaporizka',
  'khersonska',
  'krym',
};

/// Точки ближчі за це (метри) вважаємо тим самим укриттям, як і сервер.
const sharedShelterRadius = 40.0;

/// Укриття, яке підтвердили користувачі.
class SharedShelter {
  const SharedShelter(this.lat, this.lon, this.people, this.lastSeen);

  final double lat;
  final double lon;
  final int people;

  /// День останнього підтвердження.
  final DateTime lastSeen;

  static SharedShelter? fromJson(Object? v) {
    if (v is! List || v.length < 4) return null;
    final lat = v[0], lon = v[1], n = v[2], day = v[3];
    if (lat is! num || lon is! num || n is! int || day is! String) return null;
    final at = DateTime.tryParse(day);
    if (at == null) return null;
    return SharedShelter(lat.toDouble(), lon.toDouble(), n, at);
  }

  List<Object> toJson() => [
    lat,
    lon,
    people,
    lastSeen.toIso8601String().substring(0, 10),
  ];

  /// «Позначили користувачі: 4, востаннє 23.12.2026».
  String get text => tr(
    'Позначили користувачі: $people, востаннє ${dateText(lastSeen)}',
    'Marked by users: $people, last on ${dateText(lastSeen)}',
  );
}

enum ShelterVote { open, closed, none }

class _Queued {
  _Queued(this.lat, this.lon, this.vote, this.at);

  final double lat;
  final double lon;
  final ShelterVote vote;
  final DateTime at;

  Map<String, Object> toJson() => {
    'lat': lat,
    'lon': lon,
    'vote': vote.name,
    'at': at.toIso8601String(),
  };

  static _Queued? fromJson(Object? v) {
    if (v is! Map) return null;
    final lat = v['lat'], lon = v['lon'];
    final vote = ShelterVote.values.where((x) => x.name == v['vote']);
    final at = DateTime.tryParse('${v['at']}');
    if (lat is! num || lon is! num || vote.isEmpty || at == null) return null;
    return _Queued(lat.toDouble(), lon.toDouble(), vote.first, at);
  }
}

/// Відповідь сервера: код і текст, або `null` без мережі.
typedef SharedHttp = Future<(int, String)?> Function(Uri url, String? body);

Future<(int, String)?> _http(Uri url, String? body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = body == null
        ? await client.getUrl(url)
        : await client.postUrl(url);
    req.headers.set(HttpHeaders.userAgentHeader, 'uautonomy');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(body));
    }
    final res = await req.close().timeout(const Duration(seconds: 30));
    final text = await utf8
        .decodeStream(res)
        .timeout(const Duration(seconds: 30));
    return (res.statusCode, text);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

class SharedShelters {
  SharedShelters({
    this.enabled = const bool.fromEnvironment('UAUTONOMY_SHARED_SHELTERS'),
    SharedHttp? http,
    DateTime Function()? now,
  }) : _send = http ?? _http,
       _now = now ?? DateTime.now;

  static SharedShelters instance = SharedShelters();

  static final _url = Uri.parse('https://uautonomy.app/api/shelters');

  /// Як часто оновлювати список, коли є зв'язок.
  static const refreshEvery = Duration(hours: 6);

  /// Позначка, що чекала на зв'язок довше, вже не каже про «сьогодні».
  static const maxQueueAge = Duration(days: 7);

  /// Після цього підтвердження застаріло (KEEP_DAYS на сервері). Важливо
  /// для телефона, який давно не був у мережі.
  static const keep = Duration(days: 180);

  final bool enabled;
  final SharedHttp _send;
  final DateTime Function() _now;

  /// Змінюється, коли прийшов новий список.
  final version = ValueNotifier<int>(0);

  File? _file;
  String? _device;
  List<SharedShelter> _items = const [];
  List<_Queued> _queue = const [];
  DateTime? _fetched;
  bool _syncing = false;
  bool _again = false;

  List<SharedShelter> get items => [
    for (final s in _items)
      if (_now().difference(s.lastSeen) <= keep) s,
  ];

  /// Скільки позначок ще чекає на зв'язок.
  int get waiting => _queue.length;

  void init(String dir) {
    if (!enabled) return;
    _file = File('$dir/shared_shelters.json');
    try {
      final v = jsonDecode(_file!.readAsStringSync());
      if (v is! Map) return;
      if (v['device'] case final String d) _device = d;
      _items = [
        for (final x in v['items'] as List? ?? const [])
          ?SharedShelter.fromJson(x),
      ];
      _queue = [
        for (final x in v['queue'] as List? ?? const []) ?_Queued.fromJson(x),
      ];
      _fetched = DateTime.tryParse('${v['fetched']}');
    } catch (_) {
      // Файлу ще немає або він зіпсований: почнемо з порожнього.
    }
  }

  bool _save() {
    final f = _file;
    if (f == null) return false;
    return saveRecord(
      f,
      jsonEncode({
        'device': ?_device,
        'items': [for (final x in _items) x.toJson()],
        'queue': [for (final x in _queue) x.toJson()],
        'fetched': ?_fetched?.toIso8601String(),
      }),
    );
  }

  /// Чи можна ділитися укриттям у цій області.
  bool allowedIn(String region) =>
      enabled && !sharedShelterClosedRegions.contains(region);

  /// Укриття від людей поруч із точкою, найближче.
  SharedShelter? near(double lat, double lon) {
    SharedShelter? best;
    var min = sharedShelterRadius;
    for (final s in items) {
      final d = distanceMeters(lat, lon, s.lat, s.lon);
      if (d <= min) {
        min = d;
        best = s;
      }
    }
    return best;
  }

  /// Ставить позначку в чергу й одразу пробує надіслати. `false`: чергу не
  /// вдалося записати, позначка не піде.
  bool vote(double lat, double lon, ShelterVote vote) {
    if (!enabled) return false;
    final before = _queue;
    _device ??= _randomId();
    _queue = [
      for (final q in _queue)
        if (q.lat != lat || q.lon != lon) q,
      _Queued(lat, lon, vote, _now()),
    ];
    if (!_save()) {
      _queue = before;
      return false;
    }
    unawaited(sync());
    return true;
  }

  /// Надсилає чергу й оновлює список, якщо він застарів.
  Future<void> sync() async {
    if (!enabled) return;
    // Нова позначка під час обміну: підемо ще раз, щойно він скінчиться.
    if (_syncing) {
      _again = true;
      return;
    }
    _syncing = true;
    try {
      await _flush();
      final last = _fetched;
      if (last == null || _now().difference(last) >= refreshEvery) {
        await _fetch();
      }
    } finally {
      _syncing = false;
    }
    if (_again) {
      _again = false;
      await sync();
    }
  }

  Future<void> _flush() async {
    // Прохання прибрати позначку не старіє.
    _queue = [
      for (final q in _queue)
        if (q.vote == ShelterVote.none ||
            _now().difference(q.at) <= maxQueueAge)
          q,
    ];
    while (_queue.isNotEmpty) {
      final q = _queue.first;
      final res = await _send(
        _url,
        jsonEncode({
          'v': 1,
          'device': _device,
          'lat': q.lat,
          'lon': q.lon,
          'vote': q.vote.name,
        }),
      );
      final code = res?.$1;
      // Немає зв'язку, забагато запитів чи збій: спробуємо пізніше.
      if (code == null || code == 429 || code >= 500) break;
      // Поки надсилали, людина могла змінити цю саму позначку.
      _queue = [
        for (final x in _queue)
          if (!identical(x, q)) x,
      ];
    }
    _save();
  }

  Future<void> _fetch() async {
    final res = await _send(_url, null);
    if (res == null || res.$1 != 200) return;
    try {
      final v = jsonDecode(res.$2);
      if (v is! Map || v['v'] != 1 || v['items'] is! List) return;
      _items = [for (final x in v['items'] as List) ?SharedShelter.fromJson(x)];
    } catch (_) {
      return;
    }
    _fetched = _now();
    _save();
    version.value++;
  }

  /// Додає до місць області точки від людей. Де укриття вже є на карті,
  /// другого значка не ставимо: підтвердження видно в його картці.
  PoiSet addTo(PoiSet pois, List<double> bbox) {
    if (!enabled || pois.isEmpty) return pois;
    final known = [
      for (final p in pois.items)
        if (p.category == 'shelter') p,
    ];
    final extra = [
      for (final s in items)
        if (insideBbox(bbox, s.lat, s.lon) &&
            !known.any(
              // Спершу дешева перевірка: укриттів в області тисячі.
              (p) =>
                  (p.lat - s.lat).abs() < 0.001 &&
                  distanceMeters(p.lat, p.lon, s.lat, s.lon) <=
                      sharedShelterRadius,
            ))
          Poi(
            lon: s.lon,
            lat: s.lat,
            category: 'shelter',
            kind: tr('Укриття від користувачів', 'Shelter added by users'),
            note: s.text,
            source: Poi.people,
          ),
    ];
    if (extra.isEmpty) return pois;
    return PoiSet(
      [...pois.items, ...extra],
      source: pois.source,
      sources: pois.sources,
    );
  }
}

String _randomId() {
  final r = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
