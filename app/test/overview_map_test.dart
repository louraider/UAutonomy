import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/maps/overview_map.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('межі є для кожної області з regions.rs', () async {
    final shapes = await loadRegionShapes();
    final src = File('../core/crates/uautonomy-core/src/regions.rs')
        .readAsStringSync();
    final ids = RegExp(r'id: "([a-z-]+)"')
        .allMatches(src)
        .map((m) => m.group(1)!)
        .toSet();
    expect(ids, hasLength(26));
    expect(shapes.keys.toSet(), ids);
    for (final e in shapes.entries) {
      expect(e.value, isNotEmpty, reason: e.key);
      for (final ring in e.value) {
        expect(ring.length, greaterThanOrEqualTo(4), reason: e.key);
        for (final p in ring) {
          expect(p.latitude, inInclusiveRange(44, 53), reason: e.key);
          expect(p.longitude, inInclusiveRange(22, 41), reason: e.key);
        }
      }
    }
  });

  test('область за координатами', () async {
    final shapes = await loadRegionShapes();
    for (final (id, lat, lon) in [
      ('kharkivska', 49.99, 36.23),
      ('odeska', 46.48, 30.73),
      ('zaporizka', 47.84, 35.14),
      ('lvivska', 49.84, 24.03),
      ('sumska', 50.91, 34.80),
      // Київ усередині Київської області.
      ('kyiv', 50.45, 30.52),
      ('kyivska', 49.80, 30.11),
    ]) {
      expect(regionIdAt(shapes, lat, lon), id);
    }
    // GPS глушать: телефон «опинився» в Лімі чи Варшаві.
    expect(regionIdAt(shapes, -12.05, -77.04), isNull);
    expect(regionIdAt(shapes, 52.23, 21.01), isNull);
  });

  testWidgets('натискання на карту вибирає область', (tester) async {
    String? tapped;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 580,
              height: 400,
              child: UkraineOverviewMap(
                selected: null,
                installed: const {},
                onTap: (id) => tapped = id,
              ),
            ),
          ),
        ),
      ),
    );
    // Межі читаються з asset асинхронно.
    await tester.runAsync(() => loadRegionShapes());
    await tester.pumpAndSettle();
    // Середина карти - центр України, Кіровоградщина чи Черкащина.
    await tester.tap(find.byType(UkraineOverviewMap));
    await tester.pump();
    expect(tapped, isIn(['kirovohradska', 'cherkaska']));
  });
}
