import 'dart:convert';
import 'dart:io';

import 'package:uautonomy/safe_file.dart';

/// Особиста позначка на офлайн-карті: місце зустрічі родини, дім бабусі.
/// Це нотатка людини, а не перевірене укриття: застосунок не обіцяє, що
/// там безпечно чи відчинено.
class MyPlace {
  const MyPlace({
    required this.name,
    required this.lat,
    required this.lng,
    required this.zoom,
    required this.region,
    required this.savedAt,
  });

  final String name;
  final double lat;
  final double lng;
  final double zoom;

  /// Область, на карті якої місце збережене.
  final String region;
  final DateTime savedAt;

  Map<String, Object> toJson() => {
    'name': name,
    'lat': lat,
    'lng': lng,
    'zoom': zoom,
    'region': region,
    'saved_at': savedAt.toIso8601String(),
  };

  static MyPlace? fromJson(Object? v) {
    if (v is! Map) return null;
    final name = v['name'];
    final lat = v['lat'];
    final lng = v['lng'];
    final region = v['region'];
    if (name is! String || lat is! num || lng is! num || region is! String) {
      return null;
    }
    final zoom = v['zoom'];
    return MyPlace(
      name: name,
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      zoom: zoom is num ? zoom.toDouble() : 15,
      region: region,
      savedAt:
          DateTime.tryParse(v['saved_at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// Дата збереження для людини: «12.03.2026».
  String get savedText {
    String two(int x) => x.toString().padLeft(2, '0');
    final d = savedAt.toLocal();
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }
}

/// «Мої місця» лежать у `my_places.json` у теці даних. Обмін роздає лише
/// пакети з теки `packs`, тож особисті позначки на інші пристрої не йдуть.
class MyPlacesStore {
  MyPlacesStore(this.dir);

  final String dir;

  File get _file => File('$dir/my_places.json');

  List<MyPlace> load() {
    try {
      final v = jsonDecode(_file.readAsStringSync());
      if (v is! List) return [];
      return [for (final x in v) ?MyPlace.fromJson(x)];
    } catch (_) {
      return [];
    }
  }

  /// `false`: запис не вдався, на пристрої лишається попередній список.
  bool save(List<MyPlace> places) =>
      saveRecord(_file, jsonEncode([for (final p in places) p.toJson()]));
}
