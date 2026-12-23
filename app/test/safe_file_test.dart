// Особисті записи: збій запису видно, а попередня версія лишається.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/ai/report.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/safe_file.dart';
import 'package:uautonomy/widgets/family_plan.dart';
import 'package:uautonomy/widgets/med_card.dart';
import 'package:uautonomy/widgets/tourniquet_timer.dart';

/// Тека на місці тимчасового файла: запис падає так само, як на повному диску.
void _breakWrites(Directory dir, String name) =>
    Directory('${dir.path}/$name.tmp/x').createSync(recursive: true);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('uaut-safe'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('збій запису не чіпає попередню версію', () {
    final f = File('${dir.path}/a.json');
    expect(saveRecord(f, 'перша'), isTrue);
    expect(saveRecord(f, 'друга'), isTrue);
    expect(f.readAsStringSync(), 'друга');
    expect(File('${f.path}.tmp').existsSync(), isFalse);

    _breakWrites(dir, 'a.json');
    expect(saveRecord(f, 'третя'), isFalse);
    expect(f.readAsStringSync(), 'друга');

    expect(saveRecord(f, null), isTrue);
    expect(f.existsSync(), isFalse);
    expect(saveRecord(f, null), isTrue);
  });

  test('«Мої місця»: невдалий запис повертає false', () {
    final store = MyPlacesStore(dir.path);
    expect(store.save(const []), isTrue);
    _breakWrites(dir, 'my_places.json');
    expect(store.save(const []), isFalse);
  });

  testWidgets('медкартка: не збереглася, форма й текст лишаються', (
    tester,
  ) async {
    await tester.runAsync(() => MedCard.init(dir.path));
    addTearDown(() => MedCard.save(const {}));
    MedCard.save(const {});
    _breakWrites(dir, 'med_card.json');
    await tester.pumpWidget(const MaterialApp(home: MedCardScreen()));
    final blood = find.widgetWithText(TextField, 'Група крові й резус');
    await tester.enterText(blood, 'II (A) Rh+');
    await tester.scrollUntilVisible(
      find.text('Зберегти'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Зберегти'));
    await tester.pump();
    expect(find.textContaining('Не вдалося зберегти зміни'), findsOne);
    expect(find.text('Зберегти'), findsOne);
    expect(MedCard.isEmpty, isTrue);

    // Місце звільнили: та сама кнопка зберігає введене.
    Directory('${dir.path}/med_card.json.tmp').deleteSync(recursive: true);
    await tester.tap(find.text('Зберегти'));
    await tester.pump();
    expect(MedCard.data.value['blood'], 'II (A) Rh+');
    expect(File('${dir.path}/med_card.json').existsSync(), isTrue);
  });

  testWidgets('сімейний план: не зберігся, попередній лишається', (
    tester,
  ) async {
    await tester.runAsync(() => FamilyPlan.init(dir.path));
    addTearDown(() => FamilyPlan.save(const FamilyPlanData()));
    expect(FamilyPlan.save(const FamilyPlanData(meetNear: 'Школа')), isTrue);
    _breakWrites(dir, 'family_plan.json');
    expect(FamilyPlan.save(const FamilyPlanData(meetNear: 'Парк')), isFalse);
    expect(FamilyPlan.data.value.meetNear, 'Школа');
  });

  testWidgets('час джгута не записався: екран просить записати вручну', (
    tester,
  ) async {
    final c = TourniquetClock();
    await tester.runAsync(() => c.init(dir.path));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TourniquetTimer(clock: c)),
      ),
    );
    _breakWrites(dir, 'tourniquet.txt');
    c.mark();
    await tester.pump();
    expect(find.textContaining('Джгут накладено о'), findsOne);
    expect(find.textContaining('Час не зберігся на пристрої'), findsOne);

    Directory('${dir.path}/tourniquet.txt.tmp').deleteSync(recursive: true);
    c.clear();
    c.mark();
    await tester.pump();
    expect(find.textContaining('Час не зберігся'), findsNothing);
  });

  testWidgets('скарга на GitHub: розмови в адресі немає, текст у буфері', (
    tester,
  ) async {
    String? copied;
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => m.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showReportSheet(
                context,
                question: 'таємне запитання',
                answer: 'відповідь',
              ),
              child: const Text('скарга'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('скарга'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Написати на GitHub'));
    await tester.tap(find.text('Написати на GitHub'));
    await tester.pumpAndSettle();
    expect(copied, contains('таємне запитання'));
    expect(
      Uri.decodeFull('${githubReportUri()}'),
      contains('Вставте сюди скопійований текст'),
    );
  });
}
