import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/poi_data.dart';

/// Відстань між двома точками в метрах (формула гаверсинуса).
double distanceMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// Напрям з першої точки на другу: «на північ», «на південний схід».
String directionText(double lat1, double lon1, double lat2, double lon2) {
  double rad(double d) => d * math.pi / 180;
  final y = math.sin(rad(lon2 - lon1)) * math.cos(rad(lat2));
  final x =
      math.cos(rad(lat1)) * math.sin(rad(lat2)) -
      math.sin(rad(lat1)) * math.cos(rad(lat2)) * math.cos(rad(lon2 - lon1));
  final deg = (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  final names = isEn
      ? const [
          'north',
          'north-east',
          'east',
          'south-east',
          'south',
          'south-west',
          'west',
          'north-west',
        ]
      : const [
          'на північ',
          'на північний схід',
          'на схід',
          'на південний схід',
          'на південь',
          'на південний захід',
          'на захід',
          'на північний захід',
        ];
  return names[((deg + 22.5) ~/ 45) % 8];
}

/// «80 м», «1,2 км», «14 км» (як на сторінці «Укриття поруч» сайту).
String distanceText(double m) {
  if (m < 1000) return '${math.max(10, (m / 10).round() * 10)} ${tr('м', 'm')}';
  final km = m / 1000;
  return km < 10
      ? '${isEn ? km.toStringAsFixed(1) : km.toStringAsFixed(1).replaceAll('.', ',')} ${tr('км', 'km')}'
      : '${km.round()} ${tr('км', 'km')}';
}

/// Укриття з відстанню від людини.
class NearPoi {
  const NearPoi(this.poi, this.meters, this.direction);

  final Poi poi;
  final double meters;
  final String direction;
}

/// Укриття не для всіх: офіційні дані позначають шкільні «лише для
/// учасників освітнього процесу».
bool restrictedPoi(Poi p) => p.note.contains('лише для');

/// Найближчі [n] місць вибраних видів, від найближчого. Укриття «лише
/// для своїх» не займають місця відкритих: якщо таке ближче за перше
/// відкрите, воно додається в кінець, з приміткою.
List<NearPoi> nearestPois(
  List<Poi> items,
  double lat,
  double lon, {
  Set<String> categories = const {'shelter'},
  int n = 3,
}) {
  final rows = [
    for (final p in items)
      if (categories.contains(p.category))
        NearPoi(
          p,
          distanceMeters(lat, lon, p.lat, p.lon),
          directionText(lat, lon, p.lat, p.lon),
        ),
  ]..sort((a, b) => a.meters.compareTo(b.meters));
  final open = rows.where((r) => !restrictedPoi(r.poi)).take(n).toList();
  final closed = rows.where((r) => restrictedPoi(r.poi)).firstOrNull;
  if (closed != null &&
      (open.length < n || closed.meters < open.first.meters)) {
    return [...open, closed];
  }
  return open;
}

/// Далі цього найближче відоме укриття означає, що наших даних про
/// місцевість замало: у більшості обласних центрів відкритих наборів
/// немає, і «найближче» опиняється за десятки кілометрів.
const sparseShelterMeters = 3000.0;

/// Чи варто попередити, що поруч укриттів у наших даних немає.
bool shelterDataSparse(List<NearPoi> near) =>
    near.isEmpty || near.first.meters > sparseShelterMeters;

/// Остання відома позиція старша за це вже не годиться для пошуку
/// укриття: людина могла переїхати.
const maxFixAge = Duration(minutes: 10);

/// Чи можна довіряти позиції, визначеній о [fixedAt].
bool isFreshFix(DateTime fixedAt, DateTime now) =>
    now.difference(fixedAt) <= maxFixAge;

/// Чи лежить точка в межах [bbox] = [захід, південь, схід, північ].
bool insideBbox(List<double> bbox, double lat, double lon) =>
    bbox.length == 4 &&
    lon >= bbox[0] &&
    lat >= bbox[1] &&
    lon <= bbox[2] &&
    lat <= bbox[3];

/// Де людина: координати і точність у метрах, або пояснення, чому ні.
class Located {
  const Located({
    this.lat,
    this.lon,
    this.accuracy,
    this.problem,
    this.fixedAt,
  });

  final double? lat;
  final double? lon;
  final double? accuracy;
  final LocateProblem? problem;

  /// Коли визначено позицію, якщо це остання відома, а не свіжа.
  final DateTime? fixedAt;

  /// Чому місце не визначено, словами для людини.
  String? get error => problem?.message;

  /// Людина заборонила доступ назавжди: допоможуть лише налаштування.
  bool get needsSettings => problem == LocateProblem.deniedForever;
}

enum LocateProblem {
  off,
  denied,
  deniedForever,
  failed;

  String get message => switch (this) {
    off => tr(
      'Геолокацію вимкнено. Увімкніть її (GPS) у налаштуваннях пристрою '
          'й спробуйте ще раз. Інтернет для цього не потрібен.',
      'Location is off. Turn it on (GPS) in the device settings and try '
          'again. No internet is needed.',
    ),
    denied => tr(
      'Без дозволу на геолокацію застосунок не знає, де ви. Місце нікуди '
          'не надсилається, воно потрібне лише для пошуку укриття на карті.',
      'Without location permission the app does not know where you are. '
          'Your location is not sent anywhere; it is only used to find a '
          'shelter on the map.',
    ),
    deniedForever => tr(
      'Доступ до геолокації заборонено. Дозвольте його в налаштуваннях '
          'застосунку, щоб шукати найближче укриття.',
      'Location access is blocked. Allow it in the app settings to find '
          'the nearest shelter.',
    ),
    failed => tr(
      'Не вдалося визначити місце. Відійдіть від стін і вікон ближче до '
          'відкритого неба й спробуйте ще раз.',
      'Could not find your location. Move away from walls towards open '
          'sky and try again.',
    ),
  };
}

typedef Locator = Future<Located> Function();

/// Визначає місце через GPS пристрою. Працює без інтернету, хоч у
/// приміщенні може бути довго: тоді беремо останнє відоме місце, але
/// лише не старше [maxFixAge]. Старіше могло лишитися в іншому місті.
Future<Located> locateMe() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return const Located(problem: LocateProblem.off);
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.deniedForever) {
      return const Located(problem: LocateProblem.deniedForever);
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.unableToDetermine) {
      return const Located(problem: LocateProblem.denied);
    }
    Position? p;
    DateTime? fixedAt;
    try {
      p = await Geolocator.getCurrentPosition(
        locationSettings: Platform.isAndroid
            // Системний GPS, а не Google: без запиту «Точність геолокації»
            // від Google (відмова в ньому ламала пошук) і без Play-сервісів.
            ? AndroidSettings(
                accuracy: LocationAccuracy.high,
                timeLimit: const Duration(seconds: 40),
                forceLocationManager: true,
              )
            : const LocationSettings(
                accuracy: LocationAccuracy.high,
                timeLimit: Duration(seconds: 40),
              ),
      );
    } on TimeoutException {
      final last = await Geolocator.getLastKnownPosition(
        forceAndroidLocationManager: true,
      );
      if (last != null && isFreshFix(last.timestamp, DateTime.now())) {
        p = last;
        fixedAt = last.timestamp;
      }
    }
    if (p == null) return const Located(problem: LocateProblem.failed);
    return Located(
      lat: p.latitude,
      lon: p.longitude,
      accuracy: p.accuracy,
      fixedAt: fixedAt,
    );
  } catch (_) {
    return const Located(problem: LocateProblem.failed);
  }
}

/// Відкрити налаштування дозволів застосунку.
Future<void> openLocationSettings() async {
  try {
    await Geolocator.openAppSettings();
  } catch (_) {}
}

/// Пошук місць на карті за назвою, адресою чи видом («аптека Шевченка»):
/// кожне слово запиту має трапитися хоч у чомусь.
List<Poi> searchPois(List<Poi> items, String query, {int limit = 30}) {
  final words = query
      .toLowerCase()
      .replaceAll('’', "'")
      .split(RegExp(r'\s+'))
      .where((w) => w.length >= 2)
      .toList();
  if (words.isEmpty) return const [];
  final out = <Poi>[];
  for (final p in items) {
    final c = poiCategory(p.category);
    final cat = c == null ? '' : '${c.labelUk} ${c.labelEn}';
    final hay = '${p.name} ${p.kind} ${p.address} $cat'
        .toLowerCase()
        .replaceAll('’', "'");
    if (words.every(hay.contains)) {
      out.add(p);
      if (out.length >= limit) break;
    }
  }
  return out;
}
