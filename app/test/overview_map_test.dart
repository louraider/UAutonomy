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
