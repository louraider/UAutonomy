// Позначка «Ви тут» не має лишатися на старому місці, коли людина вже поза
// завантаженими картами (аудит 21.12). Ядро підмінене, карта без тайлів.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/maps/nearest.dart';
import 'package:uautonomy/screens/maps_screen.dart';
import 'package:uautonomy/src/rust/api/maps.dart';
import 'package:uautonomy/src/rust/frb_generated.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/home_actions.dart';

import 'fake_packs.dart';

class _Core implements RustLibApi {
  _Core(this.mapPath);

  /// `null`, поки карту Києва не завантажено.
  String? mapPath;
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
    RegionView(
      id: 'lvivska',
      title: 'Львівська',
      bbox: Float64List.fromList([22.6, 48.7, 25.5, 50.7]),
      centerLat: 49.84,
      centerLon: 24.03,
      packId: 'map-lvivska',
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

  testWidgets(
    'без карти: завантажити її можна просто з «Укриття»',
    (tester) =>
        runZoned(() => _runNoMap(tester), zoneSpecification: ignoreCancelled),
  );

  testWidgets(
    'стара карта без місць каже про це і веде в «Пакети»',
    (tester) =>
        runZoned(() => _runOldMap(tester), zoneSpecification: ignoreCancelled),
  );

  testWidgets(
    'своє укриття стоїть першим у «Найближчих» і відкривається без GPS',
    (tester) =>
        runZoned(() => _runMine(tester), zoneSpecification: ignoreCancelled),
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

  DownloadManager.instance = DownloadManager(
    FakeBackend([pack('map-lvivska', 'map', region: 'lvivska')]),
  );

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
  // Названо область, де людина, і є що натиснути, а не лише повідомлення.
  expect(find.text('Потрібна карта: Львівська'), findsOneWidget);
  expect(find.text('Завантажити карту · 1 КБ'), findsOneWidget);
  expect(find.text('Правило двох стін'), findsOneWidget);
  expect(here, findsNothing);
  await tester.pumpWidget(const SizedBox());
  await settle();
}

Future<void> _runNoMap(WidgetTester tester) async {
  final dir = Directory.systemTemp.createTempSync('map');
  addTearDown(() => dir.deleteSync(recursive: true));
  File(
    '${dir.path}/pois.json',
  ).writeAsStringSync('{"v":1,"items":[[30.521,50.451,"shelter","Укриття"]]}');
  final core = _Core(null);
  RustLib.initMock(api: core);
  addTearDown(RustLib.dispose);
  final packs = FakeBackend([pack('map-kyiv', 'map', region: 'kyiv')]);
  DownloadManager.instance = DownloadManager(packs);
  final version = ValueNotifier(0);
  var at = const Located(lat: 50.45, lon: 30.52);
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
          version: version,
          onOpenPacks: () {},
          locate: () async => at,
        ),
      ),
    ),
  );
  await settle();
  // Як кнопка «Укриття» на головній.
  addTearDown(() => appTabRequest.value = null);
  openNearestShelter(tester.element(find.byType(MapsScreen)));
  await settle();
  expect(find.text('Потрібна карта: Київ'), findsOneWidget);
  await tester.tap(find.text('Завантажити карту · 1 КБ').last);
  await settle();
  expect(packs.started, ['map-kyiv']);
  expect(find.text('Знайти укриття'), findsNothing);

  // Завантажилось: пошук продовжується з того самого вікна.
  core.mapPath = '${dir.path}/kyiv.pmtiles';
  await packs.finish('map-kyiv');
  version.value++;
  await settle();
  await tester.tap(find.text('Знайти укриття'));
  await settle();
  expect(find.textContaining('Потрібна карта'), findsNothing);
  expect(
    find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Ви тут',
    ),
    findsOneWidget,
  );

  // GPS глушать: телефон показує Ліму. Точку можна вибрати на карті.
  Navigator.of(tester.element(find.byType(MapsScreen))).pop();
  await settle();
  at = const Located(lat: -12.05, lon: -77.04);
  await tester.tap(find.text('Найближче укриття'));
  await settle();
  expect(find.text('Телефон показує місце поза Україною'), findsOneWidget);
  await tester.tap(find.text('Вибрати точку на карті'));
  await settle();
  expect(find.textContaining('Пересуньте карту так'), findsOneWidget);
  await tester.pumpWidget(const SizedBox());
  await settle();
}

Future<void> _runOldMap(WidgetTester tester) async {
  final dir = Directory.systemTemp.createTempSync('map');
  addTearDown(() => dir.deleteSync(recursive: true));
  RustLib.initMock(api: _Core('${dir.path}/kyiv.pmtiles'));
  addTearDown(RustLib.dispose);
  var opened = 0;
  Future<void> show(ValueNotifier<int> version) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: MapsScreen(version: version, onOpenPacks: () => opened++),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  final version = ValueNotifier(0);
  final notice = find.textContaining('У цій карті немає укриттів');
  await show(version);
  expect(notice, findsOneWidget);
  await tester.tap(find.text('Пакети'));
  expect(opened, 1);

  // Після оновлення карти підказка зникає.
  File(
    '${dir.path}/pois.json',
  ).writeAsStringSync('{"v":1,"items":[[30.521,50.451,"shelter","Укриття"]]}');
  version.value++;
  await show(version);
  expect(notice, findsNothing);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

Future<void> _runMine(WidgetTester tester) async {
  final dir = Directory.systemTemp.createTempSync('map');
  addTearDown(() => dir.deleteSync(recursive: true));
  addTearDown(() => MyPlacesStore.shelterCount.value = 0);
  File('${dir.path}/pois.json')
      .writeAsStringSync('{"v":1,"items":[[30.521,50.451,"shelter","Школа"]]}');
  MyPlacesStore(dir.path).save([
    MyPlace(
      name: 'Паркінг',
      lat: 50.452,
      lng: 30.52,
      zoom: 17,
      region: 'kyiv',
      savedAt: DateTime(2026, 12, 20),
      shelter: const ShelterNotes(entrance: 'Заїзд з двору'),
    ),
  ]);
  RustLib.initMock(api: _Core('${dir.path}/kyiv.pmtiles'));
  addTearDown(RustLib.dispose);
  var at = const Located(lat: 50.45, lon: 30.52);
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
        // Як у застосунку: кнопка з головної і вже відкриті «Карти».
        body: Column(
          children: [
            const MySheltersButton(),
            Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(body: MySheltersButton()),
                  ),
                ),
                child: const Text('картка'),
              ),
            ),
            Expanded(
              child: MapsScreen(
                version: ValueNotifier(0),
                onOpenPacks: () {},
                prefs: DownloadPrefs(dir.path),
                locate: () async => at,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await settle();
  void close() => Navigator.of(tester.element(find.byType(MapsScreen))).pop();

  await tester.tap(find.text('Найближче укриття'));
  await settle();
  expect(find.text('Ваші укриття'), findsOneWidget);
  expect(find.textContaining('Заїзд з двору'), findsOneWidget);
  expect(
    tester.getTopLeft(find.text('Паркінг').last).dy,
    lessThan(tester.getTopLeft(find.textContaining('Школа').last).dy),
  );
  close();
  await settle();

  // GPS вимкнено: список своїх укриттів усе одно під рукою.
  at = const Located(problem: LocateProblem.off);
  await tester.tap(find.text('Найближче укриття'));
  await settle();
  await tester.tap(find.text('Мої укриття'));
  await settle();
  expect(find.textContaining('Заїзд з двору'), findsOneWidget);
  close();
  await settle();

  // З головної, теж без визначення місця.
  addTearDown(() => appTabRequest.value = null);
  await tester.tap(find.byType(MySheltersButton));
  await settle();
  expect(find.textContaining('Заїзд з двору'), findsOneWidget);
  close();
  await settle();

  // З картки поверх вкладок: картка закривається, список лишається.
  await tester.tap(find.text('картка'));
  await settle();
  await tester.tap(find.byType(MySheltersButton).last);
  await settle();
  expect(find.text('картка'), findsOneWidget);
  expect(find.textContaining('Заїзд з двору'), findsOneWidget);
  await tester.tap(find.text('Паркінг').last);
  await settle();
  await tester.tap(find.text('Вхід перевірено сьогодні'));
  await settle();
  expect(MyPlacesStore(dir.path).load().single.shelter?.checkedAt, isNotNull);

  // Видалення перепитує: «Скасувати» нічого не чіпає.
  await tester.tap(find.byType(MySheltersButton));
  await settle();
  await tester.tap(find.text('Паркінг').last);
  await settle();
  await tester.ensureVisible(find.text('Видалити'));
  await tester.tap(find.text('Видалити'));
  await settle();
  await tester.tap(find.text('Скасувати'));
  await settle();
  expect(MyPlacesStore(dir.path).load(), hasLength(1));
  await tester.tap(find.text('Видалити'));
  await settle();
  await tester.tap(find.widgetWithText(FilledButton, 'Видалити'));
  await settle();
  expect(MyPlacesStore(dir.path).load(), isEmpty);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}
