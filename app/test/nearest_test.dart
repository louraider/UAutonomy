import 'package:flutter_test/flutter_test.dart';
import 'package:uautonomy/maps/nearest.dart';
import 'package:uautonomy/maps/poi_data.dart';

void main() {
  // Майдан Незалежності.
  const lat = 50.4501, lon = 30.5234;

  test('відстань: Київ — Львів близько 470 км', () {
    final m = distanceMeters(50.4501, 30.5234, 49.8397, 24.0297);
    expect(m, inInclusiveRange(465000, 475000));
  });

  test('напрям по сторонах світу', () {
    expect(directionText(lat, lon, lat + 0.01, lon), 'на північ');
    expect(directionText(lat, lon, lat, lon + 0.01), 'на схід');
    expect(
      directionText(lat, lon, lat - 0.01, lon - 0.015),
      'на південний захід',
    );
  });

  test('відстань словами', () {
    expect(distanceText(3), '10 м');
    expect(distanceText(84), '80 м');
    expect(distanceText(1234), '1,2 км');
    expect(distanceText(14400), '14 км');
  });

  test('найближчі укриття від найближчого, без інших видів', () {
    final items = [
      const Poi(lon: lon, lat: lat + 0.02, category: 'shelter', name: 'далеко'),
      const Poi(
        lon: lon,
        lat: lat + 0.001,
        category: 'pharmacy',
        name: 'аптека',
      ),
      const Poi(
        lon: lon + 0.002,
        lat: lat,
        category: 'shelter',
        name: 'близько',
      ),
      const Poi(
        lon: lon,
        lat: lat - 0.005,
        category: 'shelter',
        name: 'середнє',
      ),
      const Poi(lon: lon, lat: lat + 0.5, category: 'shelter', name: 'зовсім'),
    ];
    final near = nearestPois(items, lat, lon);
    expect(
      [for (final n in near) n.poi.name],
      ['близько', 'середнє', 'далеко'],
    );
    expect(near.first.direction, 'на схід');
  });

  test('межі області', () {
    const kyiv = [29.2, 49.2, 32.2, 51.6];
    expect(insideBbox(kyiv, lat, lon), isTrue);
    expect(insideBbox(kyiv, 49.84, 24.03), isFalse);
    expect(insideBbox(const [], lat, lon), isFalse);
  });

  test('заборона назавжди веде в налаштування', () {
    expect(
      const Located(problem: LocateProblem.deniedForever).needsSettings,
      isTrue,
    );
    expect(const Located(problem: LocateProblem.off).needsSettings, isFalse);
  });

  test('пошук на карті: усі слова, будь-яке поле', () {
    const items = [
      Poi(
        lon: 0,
        lat: 0,
        category: 'pharmacy',
        name: 'Аптека Добробут',
        address: 'вул. Шевченка, 5',
      ),
      Poi(
        lon: 0,
        lat: 0,
        category: 'shelter',
        kind: 'Підвал',
        address: 'вул. Шевченка, 12',
      ),
      Poi(
        lon: 0,
        lat: 0,
        category: 'medical',
        name: 'Лікарня №3',
        address: 'просп. Перемоги, 1',
      ),
    ];
    expect(searchPois(items, 'шевченка').length, 2);
    expect(searchPois(items, 'аптека шевченка').single.name, 'Аптека Добробут');
    expect(searchPois(items, 'укриття').single.kind, 'Підвал');
    expect(searchPois(items, 'а'), isEmpty);
  });

  test('шкільне укриття «лише для своїх» не витісняє відкриті', () {
    const school = Poi(
      lon: lon,
      lat: lat + 0.0005,
      category: 'shelter',
      name: 'школа',
      note: 'лише для учасників освітнього процесу',
    );
    final items = [
      school,
      for (var i = 1; i <= 4; i++)
        Poi(lon: lon, lat: lat + 0.002 * i, category: 'shelter', name: 'в$i'),
    ];
    final near = nearestPois(items, lat, lon);
    expect([for (final n in near) n.poi.name], ['в1', 'в2', 'в3', 'школа']);
    final far = nearestPois([...items.skip(1), school.copyFar()], lat, lon);
    expect([for (final n in far) n.poi.name], ['в1', 'в2', 'в3']);
  });

  test('стара остання позиція не годиться для пошуку укриття', () {
    final now = DateTime(2026, 12, 17, 12);
    expect(isFreshFix(now.subtract(const Duration(minutes: 3)), now), isTrue);
    expect(isFreshFix(now.subtract(const Duration(minutes: 10)), now), isTrue);
    expect(isFreshFix(now.subtract(const Duration(minutes: 11)), now), isFalse);
    expect(isFreshFix(now.subtract(const Duration(hours: 5)), now), isFalse);
  });

  test('попередження, коли найближче відоме укриття далеко', () {
    const near = Poi(lon: lon, lat: lat + 0.01, category: 'shelter');
    const far = Poi(lon: lon, lat: lat + 0.4, category: 'shelter');
    expect(shelterDataSparse(nearestPois([near, far], lat, lon)), isFalse);
    expect(shelterDataSparse(nearestPois([far], lat, lon)), isTrue);
    expect(shelterDataSparse(const []), isTrue);
  });
}

extension on Poi {
  Poi copyFar() =>
      Poi(lon: lon, lat: lat + 1, category: category, name: name, note: note);
}
