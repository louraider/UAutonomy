import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/maps/my_shelters.dart';
import 'package:uautonomy/maps/poi_data.dart';
import 'package:uautonomy/maps/poi_layer.dart';
import 'package:uautonomy/maps/shared_shelters.dart';
import 'package:uautonomy/theme.dart';

const _bbox = [30.2, 50.2, 30.9, 50.6];

void main() {
  late Directory dir;
  late DateTime now;

  /// Що прийшло на сервер, і що він відповідає (`null` — немає зв'язку).
  late List<Map<String, dynamic>> sent;
  late int? code;
  late String list;

  SharedShelters make({bool enabled = true}) => SharedShelters(
    enabled: enabled,
    now: () => now,
    http: (url, body) async {
      final c = code;
      if (c == null) return null;
      if (body == null) return (c, list);
      if (c == 200) sent.add(jsonDecode(body) as Map<String, dynamic>);
      return (c, '{}');
    },
  )..init(dir.path);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('uaut-shared');
    now = DateTime(2026, 12, 23, 12);
    sent = [];
    code = 200;
    list = '{"v":1,"items":[[50.45,30.52,4,"2026-12-23"]]}';
  });
  tearDown(() {
    SharedShelters.instance = SharedShelters();
    dir.deleteSync(recursive: true);
  });

  test('без прапорця збірки нічого не надсилає і не пише на диск', () async {
    final s = make(enabled: false);
    expect(s.vote(50.45, 30.52, ShelterVote.open), isFalse);
    await s.sync();
    expect(sent, isEmpty);
    expect(s.items, isEmpty);
    expect(s.allowedIn('kyiv'), isFalse);
    expect(dir.listSync(), isEmpty);
    // Звичайна збірка саме така.
    expect(SharedShelters().enabled, isFalse);
  });

  test('без зв’язку позначка чекає і йде після перезапуску', () async {
    code = null;
    final a = make();
    expect(a.vote(50.45, 30.52, ShelterVote.closed), isTrue);
    expect(a.vote(50.45, 30.52, ShelterVote.open), isTrue);
    await pumpEventQueue();
    expect(a.waiting, 1);

    code = 200;
    final b = make();
    await b.sync();
    expect(b.waiting, 0);
    // Лише остання думка про точку, без назви й нотаток.
    expect(sent.single.keys, {'v', 'device', 'lat', 'lon', 'vote'});
    expect(sent.single['vote'], 'open');
    expect(sent.single['device'], matches(RegExp(r'^[0-9a-f]{32}$')));

    // Номер той самий: одна людина не рахується двічі.
    b.vote(50.46, 30.52, ShelterVote.open);
    await pumpEventQueue();
    expect(sent.last['device'], sent.first['device']);
  });

  test('збій сервера лишає позначку, відмова прибирає', () async {
    code = 503;
    final s = make()..vote(50.45, 30.52, ShelterVote.open);
    await pumpEventQueue();
    expect(s.waiting, 1);
    code = 422;
    await s.sync();
    expect(s.waiting, 0);
  });

  test('застаріле «відчинено» не йде, прохання прибрати йде', () async {
    code = null;
    final s = make()
      ..vote(50.45, 30.52, ShelterVote.open)
      ..vote(50.46, 30.52, ShelterVote.none);
    await pumpEventQueue();
    now = now.add(const Duration(days: 8));
    code = 200;
    await s.sync();
    expect(sent.map((x) => x['vote']), ['none']);
  });

  test('список лишається без зв’язку, але не довше пів року', () async {
    await make().sync();
    code = null;
    final s = make();
    expect(s.items.single.people, 4);
    expect(s.near(50.4502, 30.52)?.people, 4);
    expect(s.near(50.46, 30.52), isNull);
    now = now.add(const Duration(days: 182));
    expect(s.items, isEmpty);
  });

  test('хибна відповідь не стирає збережений список', () async {
    final s = make();
    await s.sync();
    now = now.add(const Duration(hours: 7));
    list = '<html>';
    await s.sync();
    expect(s.items, hasLength(1));
  });

  test('на карті: нова точка окремо, відома без другого значка', () async {
    list =
        '{"v":1,"items":[[50.45,30.52,4,"2026-12-23"],'
        '[50.5,30.6,3,"2026-12-20"],[49.84,24.03,5,"2026-12-20"]]}';
    final s = make();
    await s.sync();
    const known = Poi(lon: 30.5201, lat: 50.45, category: 'shelter');
    final set = s.addTo(const PoiSet([known]), _bbox);
    expect(set.items, hasLength(2));
    expect(set.items.last.source, Poi.people);
    expect(set.items.last.official, isFalse);
    expect(set.items.last.note, contains('Позначили користувачі: 3'));
    expect(set.items.last.note, contains('20.12.2026'));
  });

  test('області, де точками не діляться', () {
    final s = make();
    expect(s.allowedIn('kyiv'), isTrue);
    for (final r in ['donetska', 'luhanska', 'zaporizka', 'khersonska']) {
      expect(s.allowedIn(r), isFalse);
    }
    // Той самий список, що на сервері.
    final server = File('../site/api/_shelters.mjs').readAsStringSync();
    final closed = RegExp(r'CLOSED = \[(.*?)\]')
        .firstMatch(server)!
        .group(1)!
        .replaceAll('"', '')
        .split(', ')
        .toSet();
    expect(closed, sharedShelterClosedRegions);
  });

  testWidgets('картка: хто позначив, і «Там зачинено»', (tester) async {
    final s = make();
    await s.sync();
    SharedShelters.instance = s;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPoiDetails(
                context,
                s
                    .addTo(
                      const PoiSet([
                        Poi(lon: 30.8, lat: 50.5, category: 'water'),
                      ]),
                      _bbox,
                    )
                    .items
                    .last,
              ),
              child: const Text('відкрити'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('відкрити'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Позначили користувачі: 4'), findsOneWidget);
    expect(find.textContaining('її не перевіряли'), findsOneWidget);
    await tester.tap(find.text('Там зачинено'));
    await tester.pumpAndSettle();
    expect(sent.single['vote'], 'closed');
  });

  testWidgets('ділитися можна лише щойно перевіреним', (tester) async {
    var shared = 0;
    Future<void> show(ShelterNotes notes, {VoidCallback? onShare}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ShelterDetails(
                place: MyPlace(
                  name: 'Школа',
                  lat: 50.45,
                  lng: 30.52,
                  zoom: 17,
                  region: 'kyiv',
                  savedAt: DateTime(2026),
                  shelter: notes,
                ),
                onShow: () {},
                onChecked: () {},
                onEdit: () {},
                onRemove: () {},
                onShare: onShare,
                onUnshare: () {},
              ),
            ),
          ),
        );
    final button = find.text('Поділитися з усіма');
    await show(const ShelterNotes());
    expect(button, findsNothing);
    await show(const ShelterNotes(), onShare: () => shared++);
    await tester.tap(button);
    expect(shared, 0);
    expect(find.textContaining('спершу перевірте вхід'), findsOneWidget);
    await show(
      ShelterNotes(checkedAt: DateTime.now()),
      onShare: () => shared++,
    );
    await tester.tap(button);
    expect(shared, 1);
    await show(
      ShelterNotes(checkedAt: DateTime.now(), shared: true),
      onShare: () => shared++,
    );
    expect(button, findsNothing);
    expect(find.text('Більше не ділитися'), findsOneWidget);
  });
}
