// Таймер джгута в картці кровотечі: час накладання і скільки минуло.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/widgets/tourniquet_timer.dart';

void main() {
  test('тексти часу', () {
    final now = DateTime(2026, 12, 2, 20, 0);
    expect(tourniquetTimeText(DateTime(2026, 12, 2, 19, 5), now), '19:05');
    expect(
      tourniquetTimeText(DateTime(2026, 12, 1, 23, 50), now),
      '01.12 23:50',
    );
    expect(elapsedText(const Duration(minutes: 7)), '7 хв');
    expect(elapsedText(const Duration(minutes: 125)), '2 год 05 хв');
  });

  testWidgets('запам’ятати час, показати, скинути', (tester) async {
    final dir = Directory.systemTemp.createTempSync('uaut-tq');
    addTearDown(() => dir.deleteSync(recursive: true));
    var now = DateTime(2026, 12, 2, 19, 42);
    final c = TourniquetClock()..now = (() => now);
    await tester.runAsync(() => c.init(dir.path));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TourniquetTimer(clock: c),
              TourniquetButton(clock: c),
            ],
          ),
        ),
      ),
    );
    expect(find.textContaining('Джгут накладено'), findsNothing);
    await tester.tap(find.text('Час джгута'));
    await tester.pump();
    expect(find.text('Джгут накладено о 19:42'), findsOneWidget);
    expect(File('${dir.path}/tourniquet.txt').existsSync(), isTrue);

    // Після перезапуску час на місці.
    final again = TourniquetClock()..now = (() => now);
    await tester.runAsync(() => again.init(dir.path));
    expect(again.appliedAt.value, DateTime(2026, 12, 2, 19, 42));

    now = now.add(const Duration(minutes: 75));
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('Минуло 1 год 15 хв'), findsOneWidget);

    await tester.tap(find.text('Скинути'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Скинути').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Джгут накладено'), findsNothing);
    expect(File('${dir.path}/tourniquet.txt').existsSync(), isFalse);
  });
}
