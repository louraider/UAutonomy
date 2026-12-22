// Англійська версія: мова за системою, перемикач і картки з перекладом.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/ai/ai_service.dart';
import 'package:uautonomy/content_lang.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/screens/maps_screen.dart';
import 'package:uautonomy/screens/settings_screen.dart';
import 'package:uautonomy/src/rust/api/ai.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/stats/stats.dart';
import 'package:uautonomy/theme.dart';

const _card = CardView(
  id: 'fa-bleeding',
  category: 'first_aid',
  title: 'Сильна кровотеча',
  summary: 'Тисніть на рану з усієї сили.',
  steps: ['Переконайтеся, що вам нічого не загрожує.', 'Тисніть на рану.'],
  warnings: ['Не знімайте джгут до приїзду медиків.'],
  source: 'Наказ МОЗ № 441',
  sourceQuote: 'ДОСЛІВНИЙ ТЕКСТ НАКАЗУ',
  reviewed: false,
  reviewRequired: 'medic',
  en: CardTextView(
    title: 'Severe bleeding',
    summary: 'Press on the wound as hard as you can.',
    steps: ['Make sure you are not in danger.', 'Press on the wound.'],
    warnings: ['Do not remove the tourniquet before the medics arrive.'],
  ),
);

Widget _app(Widget home) =>
    MaterialApp(theme: buildTheme(Brightness.light), home: home);

void main() {
  tearDown(() {
    appLangChoice.value = null;
    appLang.value = AppLang.uk;
  });

  test('Мова за системою: українська для uk/ru/be, інакше англійська', () {
    expect(systemLang(const [Locale('en', 'US')]), AppLang.en);
    expect(systemLang(const [Locale('de'), Locale('uk')]), AppLang.uk);
    expect(systemLang(const [Locale('ru', 'UA')]), AppLang.uk);
    expect(systemLang(const [Locale('pl')]), AppLang.en);
  });

  test('tr і назви розділів', () {
    appLang.value = AppLang.en;
    expect(tr('Довідка', 'Guide'), 'Guide');
    expect(categoryTitle('first_aid', 'Домедична допомога'), 'First aid');
    appLang.value = AppLang.uk;
    expect(tr('Довідка', 'Guide'), 'Довідка');
    expect(categoryTitle('household', 'Блекаут'), 'Блекаут');
  });

  testWidgets('Картка англійською: переклад, примітка, цитата лишається', (
    tester,
  ) async {
    appLang.value = AppLang.en;
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const CardScreen(card: _card)));
    await tester.pumpAndSettle();
    expect(find.text('Severe bleeding'), findsOneWidget);
    expect(find.text('Press on the wound.'), findsOneWidget);
    expect(find.text('Do not'), findsOneWidget);
    expect(find.text('Not yet checked by a doctor'), findsWidgets);
    expect(find.textContaining('Translated from Ukrainian'), findsOneWidget);
    expect(find.textContaining('Verbatim from Ministry of Health'), findsOne);
    expect(find.text('Сильна кровотеча'), findsNothing);
  });

  testWidgets('Без перекладу картка українською з поясненням', (tester) async {
    appLang.value = AppLang.en;
    const plain = CardView(
      id: 'x',
      category: 'household',
      title: 'Вода',
      steps: ['Кип’ятіть.'],
      warnings: [],
      source: 'ДСНС',
      reviewed: true,
    );
    await tester.pumpWidget(_app(const CardScreen(card: plain)));
    await tester.pumpAndSettle();
    expect(find.text('Вода'), findsOneWidget);
    expect(find.textContaining('not been translated yet'), findsOneWidget);
  });

  testWidgets('Українською картка без змін', (tester) async {
    await tester.pumpWidget(_app(const CardScreen(card: _card)));
    await tester.pumpAndSettle();
    expect(find.text('Сильна кровотеча'), findsOneWidget);
    expect(find.text('Чого не робити'), findsOneWidget);
    expect(find.textContaining('Translated'), findsNothing);
  });

  testWidgets('Перемикач мови в налаштуваннях', (tester) async {
    await tester.pumpWidget(_app(SettingsScreen(stats: Stats(key: ''))));
    expect(find.text('Налаштування'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(appLangChoice.value, AppLang.en);
    applyLang();
    await tester.pumpWidget(_app(SettingsScreen(stats: Stats(key: ''))));
    expect(find.text('Settings'), findsOneWidget);
  });

  test('Запитання латиницею — лише картки, без моделі', () {
    expect(isLatinQuestion('how to stop bleeding'), isTrue);
    expect(isLatinQuestion('rhjdjntxf'), isTrue);
    expect(isLatinQuestion('як зупинити кровотечу'), isFalse);
    expect(isLatinQuestion('123'), isFalse);
    appLang.value = AppLang.en;
    final none = latinRoute('zzz', ({required String query}) => const []);
    expect(none.mode, 'cards');
    expect(none.cards, isEmpty);
    expect(none.message, contains('not loaded'));
  });

  test('Повідомлення ядра англійською за темою', () {
    appLang.value = AppLang.en;
    const r = RouteView(
      mode: 'cards',
      topic: 'medical',
      message: 'Це медичне запитання.',
      cards: [_card],
    );
    expect(routeMessage(r), contains('medical question'));
    appLang.value = AppLang.uk;
    expect(routeMessage(r), 'Це медичне запитання.');
  });

  test('Підписи карти англійською: name:en, а де немає, кирилиця', () {
    expect(() => mapTheme(id: 'test-en', english: true), returnsNormally);
    expect(() => mapTheme(id: 'test-uk-night', night: true), returnsNormally);
  });
}
