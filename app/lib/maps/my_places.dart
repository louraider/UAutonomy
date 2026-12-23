import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:uautonomy/safe_file.dart';

/// Що людина записала про укриття, до якого ходила сама: як зайти й куди
/// йти, якщо зачинено.
class ShelterNotes {
  const ShelterNotes({
    this.entrance = '',
    this.fallback = '',
    this.checkedAt,
    this.shared = false,
  });

  /// «З двору біля арки, металеві двері, 12 сходинок униз».
  final String entrance;

  /// Куди йти, якщо зачинено.
  final String fallback;

  /// Коли людина востаннє перевірила вхід. `null` — ще не перевіряла.
  final DateTime? checkedAt;

  /// Людина поділилася цією точкою з усіма (див. shared_shelters.dart).
  final bool shared;

  ShelterNotes copyWith({DateTime? checkedAt, bool? shared}) => ShelterNotes(
    entrance: entrance,
    fallback: fallback,
    checkedAt: checkedAt ?? this.checkedAt,
    shared: shared ?? this.shared,
  );

  Map<String, Object> toJson() => {
    'entrance': entrance,
    'fallback': fallback,
    if (checkedAt case final at?) 'checked_at': at.toIso8601String(),
    if (shared) 'shared': true,
  };

  static ShelterNotes? fromJson(Object? v) {
    if (v is! Map) return null;
    String s(String k) => v[k] is String ? v[k] as String : '';
    return ShelterNotes(
      entrance: s('entrance'),
      fallback: s('fallback'),
      checkedAt: DateTime.tryParse(s('checked_at')),
      shared: v['shared'] == true,
    );
  }
}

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
    this.shelter,
  });

  final String name;
  final double lat;
  final double lng;
  final double zoom;

  /// Область, на карті якої місце збережене.
  final String region;
  final DateTime savedAt;

  /// Є лише в «Моїх укриттів»; у звичайного місця `null`.
  final ShelterNotes? shelter;

  bool get isShelter => shelter != null;

  MyPlace withShelter(String name, ShelterNotes shelter) => MyPlace(
    name: name,
    lat: lat,
    lng: lng,
    zoom: zoom,
    region: region,
    savedAt: savedAt,
    shelter: shelter,
  );

  Map<String, Object> toJson() => {
    'name': name,
    'lat': lat,
    'lng': lng,
    'zoom': zoom,
    'region': region,
    'saved_at': savedAt.toIso8601String(),
    if (shelter case final s?) 'shelter': s.toJson(),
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
      shelter: ShelterNotes.fromJson(v['shelter']),
    );
  }

  /// Дата збереження для людини: «12.03.2026».
  String get savedText => dateText(savedAt);
}

/// «12.03.2026».
String dateText(DateTime at) {
  String two(int x) => x.toString().padLeft(2, '0');
  final d = at.toLocal();
  return '${two(d.day)}.${two(d.month)}.${d.year}';
}

/// «Мої місця» лежать у `my_places.json` у теці даних. Обмін роздає лише
/// пакети з теки `packs`, тож особисті позначки на інші пристрої не йдуть.
class MyPlacesStore {
  MyPlacesStore(this.dir);

  final String dir;

  /// Скільки збережено «Моїх укриттів»: головна показує до них кнопку.
  static final shelterCount = ValueNotifier<int>(0);

  static List<MyPlace> _count(List<MyPlace> places) {
    shelterCount.value = places.where((p) => p.isShelter).length;
    return places;
  }

  File get _file => File('$dir/my_places.json');

  List<MyPlace> load() {
    try {
      final v = jsonDecode(_file.readAsStringSync());
      if (v is! List) return [];
      return _count([for (final x in v) ?MyPlace.fromJson(x)]);
    } catch (_) {
      return [];
    }
  }

  /// `false`: запис не вдався, на пристрої лишається попередній список.
  bool save(List<MyPlace> places) {
    final ok = saveRecord(
      _file,
      jsonEncode([for (final p in places) p.toJson()]),
    );
    if (ok) _count(places);
    return ok;
  }
}
