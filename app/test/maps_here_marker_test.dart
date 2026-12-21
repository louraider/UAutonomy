// Позначка «Ви тут» не має лишатися на старому місці, коли людина вже поза
// завантаженими картами (аудит 21.12). Ядро підмінене, карта без тайлів.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/maps/nearest.dart';
import 'package:uautonomy/screens/maps_screen.dart';
import 'package:uautonomy/src/rust/api/maps.dart';
import 'package:uautonomy/src/rust/frb_generated.dart';
import 'package:uautonomy/theme.dart';

class _Core implements RustLibApi {
  _Core(this.mapPath);

  final String mapPath;
  static final _bbox = Float64List.fromList([30.2, 50.2, 30.9, 50.6]);

  @override
  List<RegionView> crateApiMapsMapRegions() => [
    RegionView(
      id: 'kyiv',
      title: 'Київ',
      bbox: _bbox,
      centerLat: 50.45,
      centerLon: 30.52,
      packId: 'map-kyiv',
      mapPath: mapPath,
    ),
  ];

  @override
  Future<MapHeader> crateApiMapsMapHeader({required String path}) async =>
      MapHeader(
        minZoom: 0,
        maxZoom: 14,
        bounds: _bbox,
        centerLat: 50.45,
        centerLon: 30.52,
        vector: true,
      );

  @override
  Future<Uint8List?> crateApiMapsMapTile({
    required String path,
    required int z,
    required int x,
    required int y,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // vector_map_tiles скасовує завантаження тайлів, коли карта рухається, і
  // кидає про це виняток повз усі await. Для цього тесту він нічого не значить.
  final ignoreCancelled = ZoneSpecification(
    handleUncaughtError: (self, parent, zone, error, stack) {
      if ('$error' != 'Cancelled') {
        parent.handleUncaughtError(zone, error, stack);
      }
    },
  );

  testWidgets(
    'поза завантаженими картами стара позначка зникає',
    (tester) =>
        runZoned(() => _run(tester), zoneSpecification: ignoreCancelled),
  );
}

Future<void> _run(WidgetTester tester) async {
  final dir = Directory.systemTemp.createTempSync('map');
  addTearDown(() => dir.deleteSync(recursive: true));
  File(
    '${dir.path}/pois.json',
  ).writeAsStringSync('{"v":1,"items":[[30.521,50.451,"shelter","Укриття"]]}');
  RustLib.initMock(api: _Core('${dir.path}/kyiv.pmtiles'));
  addTearDown(RustLib.dispose);

  var at = const Located(lat: 50.45, lon: 30.52);
  // Файл укриттів читається справжнім введенням-виведенням і в ізоляті.
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: MapsScreen(
          version: ValueNotifier(0),
          onOpenPacks: () {},
          locate: () async => at,
        ),
      ),
    ),
  );
  await settle();
  await tester.tap(find.text('Найближче укриття'));
  await settle();
  final here = find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == 'Ви тут',
  );
  expect(here, findsOneWidget);

  // Закриваємо список укриттів і шукаємо знову, вже зі Львова.
  Navigator.of(tester.element(find.byType(MapsScreen))).pop();
  await settle();
  at = const Located(lat: 49.84, lon: 24.03);
  await tester.tap(find.text('Найближче укриття'));
  await settle();
  expect(find.textContaining('поза завантаженими картами'), findsOneWidget);
  expect(here, findsNothing);
  await tester.pumpWidget(const SizedBox());
  await settle();
}
