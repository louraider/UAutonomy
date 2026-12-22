import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/screens/step_reader.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/widgets/emergency_tools.dart';
import 'package:uautonomy/widgets/speech.dart';

const _card = CardView(
  id: 'cp-x',
  category: 'civil_protection',
  title: 'Пожежа',
  steps: ['Подзвоніть 101.', 'Виходьте сходами.'],
  warnings: ['Не гасіть самі.'],
  source: 'ДСНС',
  reviewed: true,
);

void main() {
  const channel = MethodChannel('org.uautonomy/tts');
  late List<String> said;
  late bool ukVoice;
  late List<String> langs;
  late List<String> spokenLangs;

  setUp(() {
    KeepScreenOn.enabled = false;
    said = [];
    ukVoice = true;
    langs = [];
    spokenLangs = [];
    Speech.reset();
    Speech.supported = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'init':
              langs.add((call.arguments as Map)['lang'] as String);
              return ukVoice;
            case 'speak':
              said.add((call.arguments as Map)['text'] as String);
              spokenLangs.add((call.arguments as Map)['lang'] as String);
              return true;
            case 'stop':
              said.add('<stop>');
          }
          return null;
        });
  });

  tearDown(() => Speech.supported = false);

  testWidgets('«Слухати кроки» читає крок за кроком і застереження', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: CardScreen(card: _card)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Слухати кроки'));
    await tester.pumpAndSettle();
    expect(find.byType(StepReader), findsOne);
    expect(said, ['Крок 1. Подзвоніть 101.']);
    await tester.tap(find.text('Далі'));
    await tester.pump();
    await tester.tap(find.text('Далі'));
    await tester.pump();
    expect(said.last, 'Чого не робити. Не гасіть самі.');
    await tester.tap(find.byTooltip('Не читати вголос'));
    await tester.pump();
    expect(said.last, '<stop>');
    await tester.tap(find.text('Назад'));
    await tester.pump();
    expect(said.last, '<stop>', reason: 'вимкнено: нового не читає');
  });

  testWidgets('англійською читає англійський текст англійським голосом', (
    tester,
  ) async {
    const en = CardView(
      id: 'cp-x',
      category: 'civil_protection',
      title: 'Пожежа',
      steps: ['Подзвоніть 101.', 'Виходьте сходами.'],
      warnings: ['Не гасіть самі.'],
      source: 'ДСНС',
      reviewed: true,
      en: CardTextView(
        title: 'Fire',
        steps: ['Call 101.', 'Leave by the stairs.'],
        warnings: ['Do not put it out yourself.'],
      ),
    );
    appLang.value = AppLang.en;
    addTearDown(() => appLang.value = AppLang.uk);
    await tester.pumpWidget(const MaterialApp(home: CardScreen(card: en)));
    await tester.pumpAndSettle();
    expect(langs, ['en']);
    await tester.tap(find.text('Listen to steps'));
    await tester.pumpAndSettle();
    expect(said, ['Step 1. Call 101.']);
    expect(spokenLangs.last, 'en');
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(said.last, 'Do not. Do not put it out yourself.');
  });

  testWidgets('без українського голосу кнопки озвучки немає', (tester) async {
    ukVoice = false;
    await tester.pumpWidget(const MaterialApp(home: CardScreen(card: _card)));
    await tester.pumpAndSettle();
    expect(find.text('Слухати кроки'), findsNothing);
    await tester.tap(find.text('По кроках'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Читати вголос'), findsNothing);
    expect(said, isEmpty);
  });
}
