import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/nearest.dart';
import 'package:uautonomy/screens/packs_screen.dart' show plainDescription;
import 'package:uautonomy/widgets/cpr_metronome.dart';
import 'package:uautonomy/widgets/emergency_tools.dart';
import 'package:uautonomy/widgets/family_plan.dart';
import 'package:uautonomy/widgets/go_bag.dart';
import 'package:uautonomy/widgets/med_card.dart';
import 'package:uautonomy/widgets/saved_lists.dart';

void main() {
  setUp(() => KeepScreenOn.enabled = false);
  familyPlanTests();
  unsavedTests();
  englishTests();

  test('номери служб у тексті, але не частини інших чисел', () {
    List<String> phones(String s) => [
      for (final (t, p) in splitPhones(s))
        if (p) t,
    ];
    expect(phones('Викличте 103 і виконуйте вказівки.'), ['103']);
    expect(phones('Дзвоніть 112, а як ні — 101.'), ['112', '101']);
    expect(phones('Lifeline Ukraine 7333 (цілодобово)'), ['7333']);
    expect(phones('100–120 за хвилину, 5–6 см'), isEmpty);
    expect(phones('1030 або 2112 або 103.5'), isEmpty);
    final parts = splitPhones('викличте 103 зараз');
    expect(parts.map((p) => p.$1).join(), 'викличте 103 зараз');
  });

  test('метроном: 30 натискань, потім вдихи, потім новий цикл', () {
    final c = CprCount(perCycle: 30);
    for (var i = 0; i < 30; i++) {
      expect(c.beat(), isFalse);
    }
    expect(c.press, 30);
    expect(c.beat(), isTrue);
    expect(c.breathing, isTrue);
    expect(c.cycles, 1);
    expect(c.beat(), isTrue, reason: 'під час вдихів натискань не рахуємо');
    c.resume();
    expect(c.beat(), isFalse);
    expect(c.press, 1);
  });

  test('метроном: лише натискання, без пауз', () {
    final c = CprCount(perCycle: 15, onlyCompressions: true);
    for (var i = 0; i < 40; i++) {
      expect(c.beat(), isFalse);
    }
    expect(c.press, 40 % 15);
  });

  test('нещодавні: найсвіжіша перша, без повторів, не більше трьох', () {
    RecentCards.set(const []);
    for (final id in ['a', 'b', 'a', 'c', 'd']) {
      RecentCards.opened(id);
    }
    expect(RecentCards.list.items.value, ['d', 'c', 'a']);
  });

  test('опис пакета без технічних хвостів', () {
    expect(
      plainDescription(
        'Модель ШІ для роботи без інтернету (unsloth/gemma-4-E2B-it-GGUF).',
      ),
      'Модель ШІ для роботи без інтернету.',
    );
    expect(
      plainDescription(
        'Офлайн-енциклопедія Kiwix (wikipedia_uk_medicine_maxi_2026-07.zim).',
      ),
      'Офлайн-енциклопедія Kiwix.',
    );
    expect(
      plainDescription('Українська модель MamayLM v1.0 (INSAIT).'),
      'Українська модель MamayLM v1.0 (INSAIT).',
    );
  });

  testWidgets('рюкзак: відмітка зберігається і рахується', (tester) async {
    goBagChecks.set(const []);
    await tester.pumpWidget(const MaterialApp(home: GoBagScreen()));
    await tester.scrollUntilVisible(find.text('Павербанк'), 200);
    await tester.ensureVisible(find.text('Павербанк'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Павербанк'));
    await tester.pump();
    expect(goBagChecks.items.value, ['powerbank']);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: GoBagButton())),
    );
    expect(find.text('Рюкзак і запаси: зібрано 1 із $goBagTotal'), findsOne);
    await tester.pumpWidget(const MaterialApp(home: GoBagScreen()));
    expect(find.text('Зібрано 1 із $goBagTotal'), findsOne);
    await tester.scrollUntilVisible(find.text('У рюкзаку'), 200);
    expect(find.text('1 із 10'), findsOne);
  });

  testWidgets('метроном рахує натискання в такт', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: CprMetronome(perCycle: 30)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('1'), findsOne);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Час 0:0'), findsOne);
    await tester.pumpWidget(const SizedBox());
  });

  // Найменший екран і подвоєний шрифт: раніше написи накривали лічильник.
  for (final size in const [Size(320, 640), Size(640, 320)]) {
    testWidgets('метроном: великий шрифт, ${size.width.toInt()} px', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: const TextScaler.linear(2),
          ),
          child: const MaterialApp(home: CprMetronome(perCycle: 15)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      // Лічильник видно без прокрутки.
      expect(find.text('1').hitTestable(), findsOne);

      // 15 натискань по 545 мс, далі пауза на вдихи.
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 545));
      }
      expect(find.text('2 вдихи').hitTestable(), findsOne);
      expect(tester.takeException(), isNull);
      final breaths = tester.getRect(find.text('2 вдихи'));
      final elapsed = tester.getRect(find.textContaining('Час 0:'));
      expect(breaths.overlaps(elapsed), isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('медкартка: заповнити й показати великими літерами', (
    tester,
  ) async {
    MedCard.save(const {});
    await tester.pumpWidget(const MaterialApp(home: MedCardScreen()));
    await tester.enterText(
      find.widgetWithText(TextField, 'Група крові й резус'),
      'II (A) Rh+',
    );
    await tester.scrollUntilVisible(
      find.text('Зберегти'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Зберегти'));
    await tester.pump();
    expect(MedCard.data.value['blood'], 'II (A) Rh+');
    expect(find.text('II (A) Rh+'), findsOne);
    expect(find.byType(TextField), findsNothing);
  });
}

void familyPlanTests() {
  testWidgets('сімейний план: контакти й місце зустрічі', (tester) async {
    FamilyPlan.save(const FamilyPlanData());
    await tester.pumpWidget(const MaterialApp(home: FamilyPlanScreen()));
    await tester.enterText(find.widgetWithText(TextField, 'Ім’я'), 'Мама');
    await tester.enterText(
      find.widgetWithText(TextField, 'Телефон'),
      '+380501234567',
    );
    await tester.tap(find.text('Додати контакт'));
    await tester.pump();
    expect(find.widgetWithText(TextField, 'Ім’я'), findsNWidgets(2));
    await tester.enterText(
      find.widgetWithText(TextField, 'Поруч з домом'),
      'Біля школи',
    );
    await tester.scrollUntilVisible(
      find.text('Зберегти'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Зберегти'));
    await tester.pump();
    final d = FamilyPlan.data.value;
    expect(d.contacts, [(name: 'Мама', phone: '+380501234567')]);
    expect(d.meetNear, 'Біля школи');
    expect(find.text('Мама'), findsOne);
    expect(find.text('Біля школи'), findsOne);
    expect(
      FamilyPlanData.fromJson(d.toJson()).contacts.single.phone,
      '+380501234567',
    );
  });
}

void englishTests() {
  testWidgets('нові екрани англійською', (tester) async {
    appLang.value = AppLang.en;
    addTearDown(() => appLang.value = AppLang.uk);
    FamilyPlan.save(const FamilyPlanData());
    await tester.pumpWidget(const MaterialApp(home: FamilyPlanScreen()));
    expect(find.text('Family plan'), findsOne);
    expect(find.text('Add contact'), findsOne);
    await tester.pumpWidget(const MaterialApp(home: GoBagScreen()));
    expect(find.text('Go-bag and supplies'), findsOne);
    expect(find.text('Passport'), findsOne);
    expect(directionText(50, 30, 50.01, 30), 'north');
    expect(distanceText(1234), '1.2 km');
    expect(LocateProblem.off.message, startsWith('Location is off'));
  });
}

void unsavedTests() {
  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => screen)),
            child: const Text('відкрити'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('відкрити'));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets('сімейний план: «Назад» не губить введене', (tester) async {
    FamilyPlan.save(const FamilyPlanData());
    addTearDown(() => FamilyPlan.save(const FamilyPlanData()));
    await open(tester, const FamilyPlanScreen());
    // Нічого не ввели: виходимо без запитань.
    await back(tester);
    expect(find.byType(FamilyPlanScreen), findsNothing);

    await tester.tap(find.text('відкрити'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Ім’я'), 'Мама');
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Зберегти зміни?'), findsOne);
    // Дотик повз діалог лишає у формі.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(FamilyPlanScreen), findsOne);

    await back(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Зберегти'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FamilyPlanScreen), findsNothing);
    expect(FamilyPlan.data.value.contacts.single.name, 'Мама');
  });

  testWidgets('медкартка: «Не зберігати» лишає попередній запис', (
    tester,
  ) async {
    MedCard.save(const {'blood': 'II'});
    addTearDown(() => MedCard.save(const {}));
    await open(tester, const MedCardScreen());
    await tester.tap(find.byTooltip('Змінити'));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextField, 'Група крові й резус'),
      'III',
    );
    await tester.pump();
    await back(tester);
    await tester.tap(find.text('Не зберігати'));
    await tester.pumpAndSettle();
    expect(find.byType(MedCardScreen), findsNothing);
    expect(MedCard.data.value['blood'], 'II');
  });
}
