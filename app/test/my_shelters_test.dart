import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/maps/my_places_list.dart';
import 'package:uautonomy/maps/my_shelters.dart';
import 'package:uautonomy/maps/poi_data.dart';
import 'package:uautonomy/maps/poi_layer.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/home_actions.dart';

MyPlace _place(
  String name, {
  double lat = 50.45,
  double lng = 30.52,
  ShelterNotes? shelter,
}) => MyPlace(
  name: name,
  lat: lat,
  lng: lng,
  zoom: 17,
  region: 'kyiv',
  savedAt: DateTime(2026, 12, 20),
  shelter: shelter,
);

final _school = _place(
  'Школа',
  shelter: ShelterNotes(
    entrance: 'З двору біля арки',
    fallback: 'Паркінг на Садовій, 3',
    checkedAt: DateTime(2026, 12, 18),
  ),
);

Future<void> _pump(WidgetTester tester, Widget body) => tester.pumpWidget(
  MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(body: body),
  ),
);

void main() {
  tearDown(() {
    appLang.value = AppLang.uk;
    MyPlacesStore.shelterCount.value = 0;
  });

  test('укриття зберігається поруч зі звичайними місцями', () {
    final dir = Directory.systemTemp.createTempSync('uaut-shelters');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(MyPlacesStore(dir.path).save([_school, _place('Бабуся')]), isTrue);
    MyPlacesStore.shelterCount.value = 0;
    final back = MyPlacesStore(dir.path).load();
    expect(MyPlacesStore.shelterCount.value, 1);
    expect(back.first.shelter?.entrance, 'З двору біля арки');
    expect(back.first.shelter?.fallback, 'Паркінг на Садовій, 3');
    expect(back.first.shelter?.checkedAt, DateTime(2026, 12, 18));
    expect(back.last.isShelter, isFalse);
  });

  test('свої укриття поруч: лише укриття, лише близькі, від найближчого', () {
    final near = nearestMyShelters(
      [
        _place('друге', lat: 50.46, shelter: const ShelterNotes()),
        _place('дім'),
        _place('перше', lat: 50.451, shelter: const ShelterNotes()),
        _place('Львів', lat: 49.84, lng: 24.03, shelter: const ShelterNotes()),
      ],
      50.45,
      30.52,
    );
    expect(near.map((r) => r.place.name), ['перше', 'друге']);
    expect(near.first.direction, 'на північ');
  });

  testWidgets('список показує, як зайти, і не обіцяє, що відчинено', (
    tester,
  ) async {
    MyPlace? opened;
    await _pump(
      tester,
      MyPlacesList(
        places: [_place('Бабуся'), _school],
        regionTitle: (id) => id,
        onGo: (_) {},
        onRemove: (_) {},
        onOpen: (p) => opened = p,
      ),
    );
    expect(find.textContaining('З двору біля арки'), findsOneWidget);
    expect(
      find.textContaining('Якщо зачинено: Паркінг на Садовій, 3'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Ви перевіряли 18.12.2026. Доступ міг змінитися.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Школа'));
    expect(opened, _school);
  });

  testWidgets('форма: назва обов’язкова, дата лише коли вхід перевірено', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final saved = <MyPlace>[];
    // Перший запис «не вдається»: форма має лишитися відкритою.
    var ok = false;
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ShelterForm(
                place: _place(''),
                onSave: (p) {
                  saved.add(p);
                  return ok;
                },
              ),
            ),
          ),
          child: const Text('додати'),
        ),
      ),
    );
    await tester.tap(find.text('додати'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Зберегти'));
    await tester.pump();
    expect(saved, isEmpty);
    expect(find.text('Напишіть назву'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Паркінг');
    await tester.tap(find.text('Зберегти'));
    await tester.pumpAndSettle();
    expect(saved.single.shelter?.checkedAt, isNull);
    expect(find.byType(ShelterForm), findsOneWidget);

    // «Назад» з незбереженим: запис знову не вдався, форма лишається.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Зберегти').last);
    await tester.pumpAndSettle();
    expect(saved, hasLength(2));
    expect(find.byType(ShelterForm), findsOneWidget);

    ok = true;
    await tester.tap(find.text('Вхід перевірено сьогодні'));
    await tester.pump();
    await tester.tap(find.text('Зберегти'));
    await tester.pumpAndSettle();
    expect(saved.last.name, 'Паркінг');
    expect(
      DateTime.now().difference(saved.last.shelter!.checkedAt!).inMinutes,
      0,
    );
    expect(find.byType(ShelterForm), findsNothing);
  });

  testWidgets('картка укриття пропонує додати його, картка аптеки ні', (
    tester,
  ) async {
    Poi? added;
    await _pump(
      tester,
      Builder(
        builder: (context) => Column(
          children: [
            for (final cat in ['shelter', 'pharmacy'])
              TextButton(
                onPressed: () => showPoiDetails(
                  context,
                  Poi(lon: 30.5, lat: 50.4, category: cat, name: 'Місце'),
                  onSaveShelter: (p) => added = p,
                ),
                child: Text(cat),
              ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('pharmacy'));
    await tester.pumpAndSettle();
    expect(find.text('Додати в мої укриття'), findsNothing);
    Navigator.of(tester.element(find.text('Місце'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('shelter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Додати в мої укриття'));
    await tester.pumpAndSettle();
    expect(added?.category, 'shelter');
  });

  testWidgets('на головній кнопка з’являється, коли є хоч одне укриття', (
    tester,
  ) async {
    addTearDown(() {
      myPlacesRequest.value = false;
      appTabRequest.value = null;
    });
    await _pump(tester, const HomeActions());
    expect(find.byType(MySheltersButton), findsNothing);
    MyPlacesStore.shelterCount.value = 1;
    await tester.pump();
    await tester.tap(find.byType(MySheltersButton));
    expect(myPlacesRequest.value, isTrue);
    expect(appTabRequest.value, AppTab.maps);
  });

  for (final lang in AppLang.values) {
    testWidgets('великий шрифт на вузькому телефоні: ${lang.name}', (
      tester,
    ) async {
      appLang.value = lang;
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await _pump(
        tester,
        ShelterDetails(
          place: _school,
          onShow: () {},
          onChecked: () {},
          onEdit: () {},
          onRemove: () {},
        ),
      );
      expect(tester.takeException(), isNull);
      await _pump(tester, ShelterForm(place: _school, onSave: (_) => true));
      expect(tester.takeException(), isNull);
    });
  }

  // Текст, що не вліз, має прокручуватися, а не обрізатися.
  for (final (name, size, open, last) in [
    (
      'видалення на вузькому екрані',
      const Size(320, 480),
      (BuildContext c) => confirmRemovePlace(c, _school),
      'Разом з укриттям',
    ),
    (
      'вибір місця в альбомній орієнтації',
      const Size(640, 320),
      askPlaceKind,
      'Наприклад, місце зустрічі',
    ),
  ]) {
    testWidgets('шрифт 200%: $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('go'),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.ancestor(
          of: find.textContaining(last),
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
    });
  }
}
