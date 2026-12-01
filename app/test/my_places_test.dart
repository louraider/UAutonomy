import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/maps/my_places_list.dart';
import 'package:uautonomy/theme.dart';

MyPlace _place(String name, {String region = 'kyiv'}) => MyPlace(
  name: name,
  lat: 50.45,
  lng: 30.52,
  zoom: 15.5,
  region: region,
  savedAt: DateTime(2026, 3, 12, 10),
);

void main() {
  test('Мої місця зберігаються локально, зіпсований файл не ламає карту', () {
    final dir = Directory.systemTemp.createTempSync('uaut-places');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = MyPlacesStore(dir.path);
    expect(store.load(), isEmpty);
    store.save([_place('Місце зустрічі'), _place('Бабуся', region: 'lvivska')]);
    final back = MyPlacesStore(dir.path).load();
    expect(back.map((p) => p.name), ['Місце зустрічі', 'Бабуся']);
    expect(back.first.zoom, 15.5);
    expect(back.first.savedText, '12.03.2026');
    // Поза пакетами: обмін роздає лише теку packs.
    expect(File('${dir.path}/my_places.json').existsSync(), isTrue);

    File('${dir.path}/my_places.json').writeAsStringSync('[{"name": 1}, 7');
    expect(MyPlacesStore(dir.path).load(), isEmpty);
    File('${dir.path}/my_places.json').writeAsStringSync(
      '[{"name": 1}, {"name":"Дім","lat":1,"lng":2,"region":"kyiv"}]',
    );
    expect(MyPlacesStore(dir.path).load().single.name, 'Дім');
  });

  testWidgets('Список місць: перейти, видалити, підказка коли порожньо', (
    tester,
  ) async {
    final places = [_place('Місце зустрічі')];
    MyPlace? went;
    MyPlace? removed;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: MyPlacesList(
            places: places,
            regionTitle: (id) => id == 'kyiv' ? 'Київ' : id,
            onGo: (p) => went = p,
            onRemove: (p) => removed = p,
          ),
        ),
      ),
    );
    expect(find.textContaining('не потрапляють в обмін'), findsOneWidget);
    expect(find.text('Київ · збережено 12.03.2026'), findsOneWidget);
    await tester.tap(find.text('Місце зустрічі'));
    expect(went, places.first);
    await tester.tap(find.byTooltip('Видалити «Місце зустрічі»'));
    expect(removed, places.first);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MyPlacesList(
            places: const [],
            regionTitle: (id) => id,
            onGo: (_) {},
            onRemove: (_) {},
          ),
        ),
      ),
    );
    expect(find.textContaining('Довгий дотик на карті'), findsOneWidget);
  });

  testWidgets('Назва місця: за замовчуванням «Місце зустрічі»', (tester) async {
    String? name = 'не викликано';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => name = await askPlaceName(context),
            child: const Text('додати'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('додати'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Під мостом');
    await tester.tap(find.text('Зберегти'));
    await tester.pumpAndSettle();
    expect(name, 'Під мостом');
  });
}
