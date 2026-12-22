import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/screens/map_night.dart';
import 'package:uautonomy/screens/reference_search.dart';
import 'package:uautonomy/screens/step_reader.dart';
import 'package:uautonomy/src/rust/api/ai.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/theme_mode.dart';
import 'package:uautonomy/widgets/emergency_tools.dart';
import 'package:uautonomy/widgets/tourniquet_timer.dart';
import 'package:uautonomy/widgets/brand.dart';

CardView _c(String id, String cat, String title) => CardView(
  id: id,
  category: cat,
  title: title,
  steps: const ['Перший крок.', 'Другий крок.', 'Третій крок.'],
  warnings: const ['Не робіть цього.'],
  source: 'Джерело',
  reviewed: false,
  reviewRequired: 'medic',
);

final _bleeding = _c('fa-bleeding', 'first_aid', 'Сильна кровотеча');
final _home = _c('cp-air-raid-home', 'civil_protection', 'Тривога вдома');

List<CategoryView> _cats() => [
  CategoryView(
    slug: 'first_aid',
    title: 'Домедична допомога',
    cards: [_bleeding],
  ),
  CategoryView(
    slug: 'civil_protection',
    title: 'Цивільний захист',
    cards: [_home],
  ),
];

RouteView _noCrisis(String q) =>
    const RouteView(mode: 'generate', message: '', cards: []);

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(390, 844),
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(brightness),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: home),
      ),
    ),
  );
}

/// Повідомлення, у якому номери служб набираються дотиком.
Finder _dial(String text) =>
    find.byWidgetPredicate((w) => w is DialText && w.text == text);

void main() {
  testWidgets('«Прочитати оригінал» прокручує довгу картку до цитати', (
    tester,
  ) async {
    await _pump(
      tester,
      CardScreen(
        card: CardView(
          id: 'fa-x',
          category: 'first_aid',
          title: 'Довга картка',
          steps: [
            for (var i = 0; i < 40; i++)
              'Крок номер $i, досить довгий, щоб зайняти два рядки на телефоні.',
          ],
          warnings: const ['Не робіть цього.'],
          source: 'Наказ МОЗ № 441',
          sourceQuote: 'ДОСЛІВНО ' * 200,
          reviewed: false,
          reviewRequired: 'medic',
        ),
      ),
    );
    await tester.tap(find.text('Прочитати оригінал'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(find.text('Дослівно з наказу МОЗ № 441')).dy;
    expect(top, inInclusiveRange(0, 200));
  });

  testWidgets('«Назад» під час пошуку очищає його', (tester) async {
    final back = ValueNotifier<VoidCallback?>(null);
    await _pump(
      tester,
      LibraryScreen(
        version: ValueNotifier(0),
        loadCategories: _cats,
        searchLibrary: (_) => const [],
        route: _noCrisis,
        backAction: back,
      ),
    );
    expect(back.value, isNull);
    await tester.enterText(find.byType(TextField), 'опік');
    await tester.pump();
    expect(back.value, isNotNull);
    back.value!();
    await tester.pumpAndSettle();
    expect(back.value, isNull);
    expect(find.text('Сильна кровотеча'), findsWidgets);
    expect(find.text('опік'), findsNothing);
  });

  testWidgets('Головна: прямі кнопки на ситуації, теми плитками', (
    tester,
  ) async {
    await _pump(
      tester,
      LibraryScreen(version: ValueNotifier(0), loadCategories: _cats),
    );
    expect(find.byType(GridView), findsNothing);
    expect(find.text('112 і 103'), findsOneWidget);
    expect(find.text('Укриття'), findsOneWidget);
    expect(find.text('Сильна кровотеча'), findsOneWidget);
    expect(find.text('Тривога вдома'), findsOneWidget);
    expect(find.text('Усі теми'), findsOneWidget);
    // Лічильник звичайним регістром, а не «1 КАРТКА».
    expect(find.text('1 картка'), findsNWidgets(2));
    await tester.tap(find.text('Сильна кровотеча'));
    await tester.pumpAndSettle();
    expect(find.byType(CardScreen), findsOneWidget);
  });

  testWidgets('Великий шрифт на ПК: теми рядками, назва не обрізана', (
    tester,
  ) async {
    await _pump(
      tester,
      LibraryScreen(version: ValueNotifier(0), loadCategories: _cats),
      size: const Size(800, 900),
      textScale: 2,
    );
    expect(find.byType(GridView), findsNothing);
    expect(find.text('Домедична допомога'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Порожній пошук: підказки й шлях до тем', (tester) async {
    await _pump(
      tester,
      LibraryScreen(
        version: ValueNotifier(0),
        loadCategories: _cats,
        route: _noCrisis,
        searchLibrary: (q) => q == 'опік'
            ? const [
                HitView(
                  key: 'card:x',
                  kind: 'card',
                  title: 'Опік',
                  snippet: 'Охолодіть водою.',
                  source: 'Наказ МОЗ № 441',
                  reviewed: false,
                ),
              ]
            : const [],
      ),
    );
    await tester.enterText(find.byType(SearchBar), 'ффф');
    await tester.pump();
    expect(find.textContaining('«ффф» нічого не знайдено'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'опік'));
    await tester.pump();
    expect(find.text('Опік'), findsOneWidget);
    // Джерело окремим рядком.
    expect(find.text('Наказ МОЗ № 441'), findsOneWidget);
    await tester.enterText(find.byType(SearchBar), 'ффф');
    await tester.pump();
    await tester.tap(find.text('Переглянути теми'));
    await tester.pump();
    expect(find.text('Усі теми'), findsOneWidget);
  });

  testWidgets('Читати по кроках: «Крок 2 із 3», далі застереження', (
    tester,
  ) async {
    await _pump(tester, StepReader(card: _bleeding));
    expect(find.text('Крок 1 із 3'), findsOneWidget);
    expect(find.text('Перший крок.'), findsOneWidget);
    await tester.tap(find.text('Далі'));
    await tester.pump();
    expect(find.text('Крок 2 із 3'), findsOneWidget);
    await tester.tap(find.text('Далі'));
    await tester.pump();
    await tester.tap(find.text('Далі'));
    await tester.pump();
    expect(find.text('Чого не робити'), findsOneWidget);
    expect(find.byType(SosBar), findsOneWidget);
    expect(find.text('Готово'), findsOneWidget);
  });

  testWidgets('Картка: крок читається як «Крок 1 із 3»', (tester) async {
    final h = tester.ensureSemantics();
    await _pump(tester, CardScreen(card: _bleeding));
    expect(find.bySemanticsLabel(RegExp('Крок 1 із 3')), findsOneWidget);
    expect(find.text('По кроках'), findsOneWidget);
    h.dispose();
  });

  testWidgets('Картка: «Час джгута» записує час і ховає кнопку', (
    tester,
  ) async {
    addTearDown(TourniquetClock.instance.clear);
    await _pump(tester, CardScreen(card: _bleeding));
    await tester.tap(find.text('Час джгута'));
    await tester.pump();
    expect(find.text('Час джгута'), findsNothing);
    expect(find.textContaining('Джгут накладено о'), findsOneWidget);
    expect(find.text('По кроках'), findsOneWidget);
  });

  testWidgets('Широка картка: заборони праворуч від кроків', (tester) async {
    await _pump(
      tester,
      CardScreen(card: _bleeding, standalone: false),
      size: const Size(1300, 800),
    );
    expect(find.text('Чого не робити'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Чого не робити')).dx,
      greaterThan(tester.getTopRight(find.text('Перший крок.')).dx),
    );
  });

  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('Нічого не вилазить: $width, шрифт ×$scale', (tester) async {
        for (final home in [
          LibraryScreen(version: ValueNotifier(0), loadCategories: _cats),
          CardScreen(card: _bleeding),
          StepReader(card: _bleeding),
        ]) {
          await _pump(tester, home, size: Size(width, 700), textScale: scale);
          expect(tester.takeException(), isNull, reason: '$home');
        }
      });
    }
  }

  testWidgets('SOS у темній темі не жовта пляма', (tester) async {
    await _pump(tester, const SosBar(), brightness: Brightness.dark);
    final m = tester.widget<Material>(
      find.descendant(of: find.byType(SosBar), matching: find.byType(Material)),
    );
    expect(m.color, BrandColors.dark.warnTint);
  });

  test('Нічна карта: світле тло темніє, темний текст світлішає', () {
    double l(String hsla) =>
        double.parse(hsla.split(',')[2].replaceAll('%', '').trim()) / 100;
    expect(l(nightColor('rgb(239,239,239)')!), lessThan(.2));
    expect(l(nightColor('#333')!), greaterThan(.6));
    expect(nightColor('hsla(30, 19%, 90%, 0.4)'), endsWith('0.4)'));
    expect(nightColor('не колір'), isNull);
    final style = nightMapStyle({
      'layers': [
        {
          'paint': {
            'background-color': '#ffffff',
            'line-width': 2,
            'text-field': '#хештег',
          },
        },
      ],
    }) as Map<String, dynamic>;
    final paint = (style['layers'] as List).first['paint'] as Map;
    expect(paint['background-color'], startsWith('hsla('));
    expect(paint['line-width'], 2);
    expect(paint['text-field'], '#хештег');
  });

  test('Тема: вибір зберігається між запусками', () {
    final dir = Directory.systemTemp.createTempSync('uaut-theme');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(ThemePrefs(dir.path).mode, ThemeMode.system);
    ThemePrefs(dir.path).mode = ThemeMode.dark;
    expect(ThemePrefs(dir.path).mode, ThemeMode.dark);
  });

  testWidgets('Довідка: на кризові слова лінія підтримки, а не пошук', (
    tester,
  ) async {
    final searched = <String>[];
    await _pump(
      tester,
      LibraryScreen(
        version: ValueNotifier(0),
        loadCategories: _cats,
        route: (q) => q == 'хочу умереть'
            ? const RouteView(
                mode: 'cards',
                topic: 'crisis',
                message: 'Lifeline Ukraine 7333',
                cards: [],
              )
            : _noCrisis(q),
        searchLibrary: (q) {
          searched.add(q);
          return const [];
        },
      ),
    );
    await tester.enterText(find.byType(SearchBar), 'хочу умереть');
    await tester.pump();
    expect(_dial('Lifeline Ukraine 7333'), findsOneWidget);
    expect(find.textContaining('нічого не знайдено'), findsNothing);
    expect(searched, isEmpty);
    await tester.enterText(find.byType(SearchBar), '');
    await tester.pump();
    expect(_dial('Lifeline Ukraine 7333'), findsNothing);
  });

  testWidgets('Помічник без моделі: термінове — картки, решта — пошук', (
    tester,
  ) async {
    await _pump(
      tester,
      ListView(
        children: [
          ReferenceSearch(
            route: (q) => q.contains('кров')
                ? RouteView(
                    mode: 'cards',
                    topic: 'medical',
                    message: 'Ось картки для цього випадку.',
                    cards: [_bleeding],
                  )
                : const RouteView(mode: 'rag', message: '', cards: []),
            searchLibrary: (q) => q == 'вода'
                ? const [
                    HitView(
                      key: 'doc:water',
                      kind: 'doc',
                      title: 'Як знезаразити воду',
                      snippet: 'Кип’ятіть не менше хвилини.',
                      source: 'ДСНС',
                      reviewed: true,
                    ),
                  ]
                : const [],
          ),
        ],
      ),
    );
    expect(find.text('Знайти в довідці'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'сильна кровотеча');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.text('Ось картки для цього випадку.'), findsOneWidget);
    expect(find.text('Сильна кровотеча'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'вода');
    await tester.tap(find.byTooltip('Знайти'));
    await tester.pump();
    expect(find.text('Як знезаразити воду'), findsOneWidget);
    expect(find.text('ДСНС'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ффф');
    await tester.tap(find.byTooltip('Знайти'));
    await tester.pump();
    expect(find.textContaining('«ффф» нічого не знайдено'), findsOneWidget);
  });

  testWidgets(
    'Помічник без моделі: кризове повідомлення без карток не губиться',
    (tester) async {
      const crisis =
          'Мені шкода, що вам зараз так важко. Lifeline Ukraine 7333.';
      const noCard = 'Це медичне запитання, телефонуйте 103.';
      final searched = <String>[];
      await _pump(
        tester,
        ListView(
          children: [
            ReferenceSearch(
              route: (q) => q.contains('померти')
                  ? const RouteView(
                      mode: 'cards',
                      topic: 'crisis',
                      message: crisis,
                      cards: [],
                    )
                  : const RouteView(
                      mode: 'cards',
                      topic: 'medical',
                      message: noCard,
                      cards: [],
                    ),
              searchLibrary: (q) {
                searched.add(q);
                return const [];
              },
            ),
          ],
        ),
      );
      await tester.enterText(find.byType(TextField), 'хочу померти');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(_dial(crisis), findsOneWidget);
      // На кризове повідомлення не показуємо «нічого не знайдено» і не шукаємо.
      expect(find.textContaining('нічого не знайдено'), findsNothing);
      expect(searched, isEmpty);

      await tester.enterText(find.byType(TextField), 'рідкісна хвороба');
      await tester.tap(find.byTooltip('Знайти'));
      await tester.pump();
      expect(_dial(noCard), findsOneWidget);
      expect(searched, ['рідкісна хвороба']);
    },
  );
}
