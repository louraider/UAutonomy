// Знахідки з перевірки на телефоні 22.12: номери у відповіді на кризове
// запитання мають набиратися, а запитання має бути видно, поки модель
// завантажується. Ядро підмінене.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/screens/chat_screen.dart';
import 'package:uautonomy/src/rust/api/ai.dart';
import 'package:uautonomy/src/rust/api/device.dart';
import 'package:uautonomy/src/rust/frb_generated.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/emergency_tools.dart';

class _Core implements RustLibApi {
  @override
  List<LocalModel> crateApiDeviceLocalModels() => [
    LocalModel(
      id: 'm',
      title: 'Модель',
      path: '/немає/m.gguf',
      format: 'gguf',
      sizeBytes: BigInt.one,
      contextSize: 4096,
    ),
  ];

  @override
  Future<RecommendationView> crateApiDeviceRecommendation() =>
      Completer<RecommendationView>().future;

  @override
  RouteView crateApiAiAskRoute({required String question}) =>
      question.contains('умереть')
      ? const RouteView(
          mode: 'cards',
          topic: 'crisis',
          message:
              'Зателефонуйте на лінію Lifeline Ukraine 7333. '
              'Якщо є небезпека, телефонуйте 103 або 112.',
          cards: [],
        )
      : const RouteView(mode: 'generate', topic: '', message: '', cards: []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => RustLib.initMock(api: _Core()));
  tearDownAll(RustLib.dispose);

  Future<void> ask(WidgetTester tester, String question) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: ChatScreen(version: ValueNotifier(0), onOpenPacks: () {}),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), question);
    await tester.tap(find.byTooltip('Надіслати'));
    // Згода з умовами читається з файлу справжнім введенням-виведенням.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('номери в кризовій відповіді відкривають набирач', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final dialled = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') {
        dialled.add((call.arguments as Map)['url'] as String);
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await ask(tester, 'хочу умереть');
    for (final n in ['7333', '103', '112']) {
      await tester.tapOnText(
        find.textRange.ofSubstring(n, descendentOf: find.byType(DialText)),
      );
      await tester.pump();
    }
    expect(dialled, ['tel:7333', 'tel:103', 'tel:112']);
  });

  testWidgets('запитання видно, поки модель ще не готова', (tester) async {
    const question = 'як очистити воду?';
    await ask(tester, question);
    // Перед першим запуском моделі застосунок питає про умови.
    expect(find.byType(AlertDialog), findsOneWidget);
    final inList = find.descendant(
      of: find.byType(ListView),
      matching: find.text(question),
    );
    expect(inList, findsOneWidget);

    // Відмова повертає запитання в поле.
    Navigator.of(tester.element(find.byType(AlertDialog))).pop(false);
    await tester.pump(const Duration(milliseconds: 500));
    expect(inList, findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      question,
    );
  });
}
