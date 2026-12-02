import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/maps/poi_data.dart';
import 'package:uautonomy/maps/poi_layer.dart';

final _json = jsonEncode({
  'v': 1,
  'source': '© учасники OpenStreetMap, ODbL-1.0',
  'items': [
    [
      30.52,
      50.45,
      'shelter',
      '',
      'Укриття',
      'вулиця Хрещатик, 1',
      '',
      '',
      'місткість 200',
    ],
    [
      30.53,
      50.46,
      'resilience',
      'Пункт незламності №3',
      'Пункт незламності',
      '',
      '',
      '',
      '',
    ],
    [30.54, 50.47, 'fuel', 'WOG', 'АЗС', '', '24/7', '', ''],
    [24.03, 49.84, 'medical', 'Лікарня', 'Лікарня', '', '', '', ''],
    [30.5, 50.4, 'future_kind', 'x', '', '', '', '', ''],
    ['bad', 50.4, 'water'],
  ],
});

void main() {
  test('pois.json: розбір, невідомі види й биті рядки пропускаються', () {
    final s = PoiSet.parse(_json);
    expect(s.items, hasLength(4));
    expect(s.counts, {'shelter': 1, 'resilience': 1, 'fuel': 1, 'medical': 1});
    expect(s.items.first.title, 'Укриття');
    expect(s.items[1].title, 'Пункт незламності №3');
    expect(s.items.first.note, 'місткість 200');
  });

  test('офіційні джерела: ключ у рядку і підпис для карти', () {
    final s = PoiSet.parse(
      jsonEncode({
        'v': 1,
        'sources': {
          'osm': {'title': 'OpenStreetMap', 'license': 'ODbL-1.0'},
          'kyiv': {
            'title': 'Захисні споруди',
            'publisher': 'Київська міська рада',
            'license': 'CC-BY-4.0',
          },
          'unused': {'publisher': 'Інша громада', 'license': 'CC-BY-4.0'},
        },
        'items': [
          [30.5, 50.4, 'shelter', '', 'Сховище', '', '', '', '', 'kyiv'],
          [30.6, 50.4, 'shelter', 'Метро', 'Станція метро', '', '', '', ''],
        ],
      }),
    );
    expect(s.items.first.official, isTrue);
    expect(s.items.last.source, 'osm');
    expect(s.officialSources.map((x) => x.credit), [
      'Київська міська рада, CC-BY-4.0',
    ]);
  });

  test('інша версія формату - порожньо', () {
    expect(PoiSet.parse('{"v":2,"items":[]}').isEmpty, isTrue);
  });

  test('видимі: лише увімкнені види в рамці, важливіші першими', () {
    final s = PoiSet.parse(_json);
    final kyiv = s.visible(
      enabled: {'fuel', 'shelter', 'medical', 'resilience'},
      west: 30.4,
      south: 50.3,
      east: 30.7,
      north: 50.6,
    );
    expect(kyiv.map((p) => p.category), ['shelter', 'resilience', 'fuel']);
    final cut = s.visible(
      enabled: {'fuel', 'shelter', 'resilience'},
      west: 30.4,
      south: 50.3,
      east: 30.7,
      north: 50.6,
      limit: 1,
    );
    expect(cut.single.category, 'shelter');
  });

  test('видимі: при обрізанні точки рівномірно по всьому екрану', () {
    // Як у Києві: у файлі спершу тисяча укриттів на півдні, потім північ.
    final items = [
      for (var i = 0; i < 1000; i++)
        Poi(
          lon: 30.40 + (i % 40) * 0.007,
          lat: 50.30 + (i ~/ 40) * 0.005,
          category: 'shelter',
        ),
      for (var i = 0; i < 300; i++)
        Poi(
          lon: 30.40 + (i % 30) * 0.009,
          lat: 50.50 + (i ~/ 30) * 0.009,
          category: 'shelter',
        ),
      // Пункт незламності посеред густих укриттів.
      const Poi(lon: 30.45, lat: 50.35, category: 'resilience'),
    ];
    final s = PoiSet(items);
    final v = s.visible(
      enabled: {'shelter', 'resilience'},
      west: 30.4,
      south: 50.3,
      east: 30.7,
      north: 50.6,
    );
    expect(v.length, 400);
    final north = v.where((p) => p.lat >= 50.5).length;
    expect(north, greaterThan(80), reason: 'північ не має зникати');
    expect(v.where((p) => p.category == 'resilience'), hasLength(1));
    // Порядок малювання: важливіші види першими (їх кладуть зверху).
    final firstResilience = v.indexWhere((p) => p.category == 'resilience');
    expect(
      v.skip(firstResilience).every((p) => p.category != 'shelter'),
      isTrue,
    );
  });

  test('АЗС за замовчуванням сховані, решта видима', () {
    final off = poiCategories.where((c) => !c.onByDefault).map((c) => c.id);
    expect(off, ['fuel']);
  });

  testWidgets('фільтри показують лише види, що є в області', (tester) async {
    final s = PoiSet.parse(_json);
    Set<String>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PoiFilterBar(
            pois: s,
            enabled: const {'shelter'},
            onChanged: (v) => changed = v,
          ),
        ),
      ),
    );
    expect(find.text('Укриття'), findsOneWidget);
    expect(find.text('Пункти незламності'), findsOneWidget);
    expect(find.text('Вода'), findsNothing);
    await tester.tap(find.text('Пункти незламності'));
    expect(changed, {'shelter', 'resilience'});
    await tester.tap(find.text('Укриття'));
    expect(changed, <String>{});
  });
}
