// Помилки з телефона, збірка 228 (22.12): темна карта показувала світлі
// ділянки, оновлена старі, а «Пакети» стару версію до перезапуску.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/screens/maps_screen.dart';
import 'package:uautonomy/screens/packs_screen.dart';
import 'package:uautonomy/src/rust/api/device.dart';
import 'package:uautonomy/src/rust/api/maps.dart';
import 'package:uautonomy/src/rust/api/packs.dart';
import 'package:uautonomy/src/rust/frb_generated.dart';
import 'package:uautonomy/theme.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';

import 'fake_packs.dart';

class _Core implements RustLibApi {
  String mapPath = '';
  List<PackView> packs = const [];
  static final _bbox = Float64List.fromList([30.2, 50.2, 30.9, 50.6]);

  @override
  List<PackView> crateApiPacksInstalledPacks() => packs;

  @override
  Future<RecommendationView> crateApiDeviceRecommendation() =>
      Completer<RecommendationView>().future;

  @override
  Future<HardwareView> crateApiDeviceHardwareInfo() =>
      Completer<HardwareView>().future;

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
  final core = _Core();
  setUpAll(() => RustLib.initMock(api: core));
  tearDownAll(RustLib.dispose);

  final ignoreCancelled = ZoneSpecification(
    handleUncaughtError: (self, parent, zone, error, stack) {
      if ('$error' != 'Cancelled') {
        parent.handleUncaughtError(zone, error, stack);
      }
    },
  );

  testWidgets(
    'у кожної теми й версії карти свій кеш намальованих тайлів',
    (tester) => runZoned(() async {
      final dir = Directory.systemTemp.createTempSync('map');
      addTearDown(() => dir.deleteSync(recursive: true));
      final map = File('${dir.path}/kyiv.pmtiles')..writeAsStringSync('стара');
      core.mapPath = map.path;
      final version = ValueNotifier(0);

      Future<String> themeId(Brightness b) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(b),
            home: Scaffold(
              body: MapsScreen(version: version, onOpenPacks: () {}),
            ),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        return tester
            .widget<VectorTileLayer>(find.byType(VectorTileLayer))
            .theme
            .id;
      }

      final day = await themeId(Brightness.light);
      final night = await themeId(Brightness.dark);
      expect(night, isNot(day));
      expect(await themeId(Brightness.light), day);

      map.writeAsStringSync('нова версія');
      version.value++;
      final updated = await themeId(Brightness.light);
      expect(updated, isNot(day));
      expect(updated, isNot(night));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, zoneSpecification: ignoreCancelled),
  );

  testWidgets('«Пакети» показують нову версію одразу після оновлення', (
    tester,
  ) async {
    PackView kyiv(String version) => PackView(
      id: 'map-kyiv',
      tier: 'family',
      kind: 'map',
      title: 'Карта: Київ',
      description: '',
      version: version,
      sizeBytes: BigInt.from(1000),
      installed: true,
      region: 'kyiv',
    );
    core.packs = [kyiv('2026.12.14')];
    final m = DownloadManager(FakeBackend([]));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: PacksScreen(onChanged: () {}, manager: m),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('v2026.12.14'), findsOneWidget);

    core.packs = [kyiv('2026.12.22')];
    m.refreshInstalled();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('v2026.12.22'), findsOneWidget);
    expect(find.textContaining('v2026.12.14'), findsNothing);
  });
}
