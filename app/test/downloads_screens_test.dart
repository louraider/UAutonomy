// Екран першого запуску й картка «Усе потрібне» на підробленому каталозі.
// З SHOTS=/тека ще й зберігає знімки екранів для перевірки на око.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/downloads/download_widgets.dart';
import 'package:uautonomy/maps/overview_map.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/screens/receive_panel.dart';
import 'package:uautonomy/screens/welcome_screen.dart';
import 'package:uautonomy/theme.dart';

import 'fake_packs.dart';

final _shots = Platform.environment['SHOTS'];
final _key = GlobalKey();

Future<void> _fonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      loader.addFont(File(f).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }

  await family(displayFont, [
    'assets/fonts/WixMadeforDisplay-700.ttf',
    'assets/fonts/WixMadeforDisplay-800.ttf',
  ]);
  await family(textFont, [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      'assets/fonts/WixMadeforText-$w.ttf',
  ]);
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (root != null && icons.existsSync()) {
    await family('MaterialIcons', [icons.path]);
  }
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(390, 900) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        home: home,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _save(WidgetTester tester, String name) async {
  if (_shots == null) return;
  await tester.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (_shots != null) await _fonts();
  });

  testWidgets('Перший запуск: область, набір і одна кнопка', (tester) async {
    final dir = Directory.systemTemp.createTempSync('uaut-welcome');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = FakeBackend(sampleCatalog);
    final m = DownloadManager(b);
    bool? started;
    await _pump(
      tester,
      WelcomeScreen(
        manager: m,
        prefs: DownloadPrefs(dir.path),
        onDone: (s) => started = s,
      ),
    );
    // Першою дією — довідка, набір пакетів чекає на окреме рішення.
    expect(
      find.widgetWithText(FilledButton, 'Відкрити довідку'),
      findsOneWidget,
    );
    expect(find.textContaining('Вікіпедія: медицина'), findsNothing);
    expect(find.text('Крок 1 із 3: Довідка вже працює'), findsOneWidget);
    await _save(tester, 'welcome-0');
    await tester.tap(find.text('Підготувати до роботи без інтернету'));
    await tester.pumpAndSettle();
    // Спершу лише область: енциклопедія й ШІ з'являються після неї.
    expect(find.text('Знайдіть свою область'), findsOneWidget);
    expect(find.textContaining('Вікіпедія: медицина'), findsNothing);
    expect(find.text('Крок 2 із 3: Ваша область'), findsOneWidget);
    expect(find.byType(UkraineOverviewMap), findsOneWidget);
    await _save(tester, 'welcome-1');

    await tester.enterText(find.byType(TextField), 'льв');
    await tester.pump();
    expect(find.widgetWithText(ActionChip, 'Львівська'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Київська'), findsNothing);
    await tester.enterText(find.byType(TextField), 'ки');
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(ActionChip, 'Київська'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Київська'));
    await tester.pumpAndSettle();
    expect(DownloadPrefs(dir.path).region, 'kyivska');
    expect(find.text('Ваша область: Київська'), findsOneWidget);
    expect(find.byType(UkraineOverviewMap), findsNothing);
    await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('Крок 3 із 3: Що завантажити'), findsOneWidget);
    expect(
      find.text('Карта: Київ'),
      findsOneWidget,
      reason: 'Київ разом з областю',
    );
    expect(find.textContaining('Місто Київ має окремий файл'), findsOneWidget);
    // За замовчуванням лише карти: 108 + 21 МБ.
    expect(find.text('Завантажити вибране · 129 МБ'), findsOneWidget);
    expect(find.text('Додати ще'), findsOneWidget);
    await _save(tester, 'welcome-2-region');

    final wiki = find.descendant(
      of: find.widgetWithText(CheckboxListTile, 'Вікіпедія: медицина'),
      matching: find.byType(Checkbox),
    );
    await tester.ensureVisible(wiki);
    await tester.pumpAndSettle();
    await tester.tap(wiki);
    await tester.pump();
    expect(find.text('Завантажити вибране · 552 МБ'), findsOneWidget);

    await tester.ensureVisible(find.text('Завантажити вибране · 552 МБ'));
    await tester.tap(find.text('Завантажити вибране · 552 МБ'));
    await tester.pump();
    expect(started, isTrue);
    expect(m.queue, ['map-kyivska', 'map-kyiv', recommendedEncyclopediaId]);
    expect(b.started, ['map-kyivska']);
  });

  testWidgets('Перший запуск: область можна натиснути на карті', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('uaut-welcome-map');
    addTearDown(() => dir.deleteSync(recursive: true));
    final m = DownloadManager(FakeBackend(sampleCatalog));
    await _pump(
      tester,
      WelcomeScreen(manager: m, prefs: DownloadPrefs(dir.path), onDone: (_) {}),
    );
    await tester.tap(find.text('Підготувати до роботи без інтернету'));
    await tester.pumpAndSettle();
    final map = tester.widget<UkraineOverviewMap>(
      find.byType(UkraineOverviewMap),
    );
    // Області без карти в каталозі натискання не вибирає.
    map.onTap('odeska');
    await tester.pumpAndSettle();
    expect(DownloadPrefs(dir.path).region, isNull);
    expect(find.text('Крок 2 із 3: Ваша область'), findsOneWidget);
    map.onTap('lvivska');
    await tester.pumpAndSettle();
    expect(DownloadPrefs(dir.path).region, 'lvivska');
    expect(find.text('Ваша область: Львівська'), findsOneWidget);
    expect(find.text('Крок 3 із 3: Що завантажити'), findsOneWidget);
  });

  testWidgets('Привітання: «Відкрити довідку» закриває екран без завантажень', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('uaut-welcome-lib');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = FakeBackend(sampleCatalog)
      ..catalogError = 'AnyhowException(dns error: failed to lookup address)';
    final m = DownloadManager(b);
    bool? started;
    await _pump(
      tester,
      WelcomeScreen(
        manager: m,
        prefs: DownloadPrefs(dir.path),
        onDone: (s) => started = s,
      ),
    );
    // Навіть без інтернету кнопка на місці.
    await tester.tap(find.text('Відкрити довідку'));
    await tester.pump();
    expect(started, isFalse);
    expect(m.queue, isEmpty);
  });

  for (final (model, promises) in [('gemma-e2b', true), (null, false)]) {
    testWidgets('Привітання обіцяє помічника ШІ, лише якщо він є в наборі: '
        '$model', (tester) async {
      final dir = Directory.systemTemp.createTempSync('uaut-welcome-ai');
      addTearDown(() => dir.deleteSync(recursive: true));
      final b = FakeBackend(sampleCatalog)..recommendedModel = model;
      final m = DownloadManager(b);
      await _pump(
        tester,
        WelcomeScreen(
          manager: m,
          prefs: DownloadPrefs(dir.path),
          onDone: (_) {},
        ),
      );
      await tester.tap(find.text('Підготувати до роботи без інтернету'));
      await tester.pumpAndSettle();
      expect(find.text(prepareIntro(offersModel: promises)), findsOneWidget);
    });
  }

  testWidgets('Привітання без інтернету не обіцяє помічника ШІ', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('uaut-welcome-off');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = FakeBackend(sampleCatalog)
      ..catalogError = 'AnyhowException(dns error: failed to lookup address)';
    final m = DownloadManager(b);
    await _pump(
      tester,
      WelcomeScreen(manager: m, prefs: DownloadPrefs(dir.path), onDone: (_) {}),
    );
    await tester.tap(find.text('Підготувати до роботи без інтернету'));
    await tester.pumpAndSettle();
    expect(find.textContaining('помічника ШІ'), findsNothing);
  });

  testWidgets('Набір: усе зняли — «Нічого не вибрано», а не «усе є»', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('uaut-none');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = FakeBackend(sampleCatalog)..modelDefault = false;
    final m = DownloadManager(b);
    final prefs = DownloadPrefs(dir.path)..region = 'kyivska';
    await _pump(
      tester,
      Scaffold(
        body: ListView(
          children: [RecommendedSetCard(manager: m, prefs: prefs)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final title in ['Карта: Київська', 'Карта: Київ']) {
      final box = find.descendant(
        of: find.widgetWithText(CheckboxListTile, title),
        matching: find.byType(Checkbox),
      );
      await tester.ensureVisible(box);
      await tester.pumpAndSettle();
      await tester.tap(box);
      await tester.pump();
    }
    expect(find.textContaining('Усе рекомендоване'), findsNothing);
    expect(find.text('Нічого не вибрано'), findsOneWidget);
    final btn = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Завантажити вибране'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(btn.onPressed, isNull);
  });

  testWidgets('«Додати ще»: модель з підказкою і розміром, не позначена', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('uaut-weak');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = FakeBackend(sampleCatalog)..modelDefault = false;
    final m = DownloadManager(b);
    final prefs = DownloadPrefs(dir.path)..region = 'kyivska';
    await _pump(
      tester,
      Scaffold(
        body: ListView(
          children: [RecommendedSetCard(manager: m, prefs: prefs)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('працюватиме повільно'), findsOneWidget);
    expect(find.text('Завантажити вибране · 129 МБ'), findsOneWidget);
    final gemma = find.descendant(
      of: find.widgetWithText(
        CheckboxListTile,
        'Помічник ШІ: Gemma 4 E2B (телефон)',
      ),
      matching: find.byType(Checkbox),
    );
    await tester.ensureVisible(gemma);
    await tester.pumpAndSettle();
    await tester.tap(gemma);
    await tester.pump();
    expect(
      find.text(
        'Завантажити вибране · ${formatBytes(108089217 + 21373033 + 3106738272)}',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Докачка: місце рахуємо лише під те, чого ще немає', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('uaut-partial');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Модель 3,1 ГБ уже майже вся на диску, вільно лише 1 ГБ.
    final b = FakeBackend(sampleCatalog)
      ..freeDisk = 1000 * 1000 * 1000
      ..saved['model-e2b'] = 3000 * 1000 * 1000;
    final m = DownloadManager(b);
    final prefs = DownloadPrefs(dir.path)..region = 'kyiv';
    await _pump(
      tester,
      Scaffold(
        body: ListView(
          children: [RecommendedSetCard(manager: m, prefs: prefs)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Це карта лише міста'), findsOneWidget);
    final gemma = find.descendant(
      of: find.widgetWithText(
        CheckboxListTile,
        'Помічник ШІ: Gemma 4 E2B (телефон)',
      ),
      matching: find.byType(Checkbox),
    );
    await tester.ensureVisible(gemma);
    await tester.pumpAndSettle();
    await tester.tap(gemma);
    await tester.pump();
    expect(find.textContaining('Замало місця'), findsNothing);
    expect(find.textContaining('Вже збережено 3.0 ГБ'), findsOneWidget);
    final need = 21373033 + 3106738272 - 3000 * 1000 * 1000;
    final btn = find.text('Завантажити вибране · ${formatBytes(need)}');
    expect(btn, findsOneWidget);
    await _save(tester, 'partial');
    await tester.ensureVisible(btn);
    await tester.pumpAndSettle();
    await tester.tap(btn);
    await tester.pump();
    expect(m.queue, ['map-kyiv', 'model-e2b']);
  });

  testWidgets('Набір: оновлення карти підписано як нову версію', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('uaut-update');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = FakeBackend(sampleCatalog)
      ..installedList.add(
        pack('map-kyiv', 'map', region: 'kyiv', version: 'стара'),
      );
    final m = DownloadManager(b);
    await m.ensureCatalog();
    final prefs = DownloadPrefs(dir.path)..region = 'kyiv';
    await _pump(
      tester,
      Scaffold(
        body: ListView(
          children: [RecommendedSetCard(manager: m, prefs: prefs)],
        ),
      ),
    );
    expect(find.text('21 МБ · є нова версія'), findsOneWidget);
    expect(find.text('Оновити вибране · 21 МБ'), findsOneWidget);
    expect(find.textContaining('Завантажити вибране'), findsNothing);
  });

  testWidgets('Черга на паузі: набір лише додається до черги', (tester) async {
    final dir = Directory.systemTemp.createTempSync('uaut-paused');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = FakeBackend(sampleCatalog)..saved['map-lvivska'] = 30000000;
    final m = DownloadManager(b);
    await m.ensureCatalog();
    m.enqueue(['map-lvivska']);
    m.pause();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    final prefs = DownloadPrefs(dir.path)..region = 'kyiv';
    await _pump(
      tester,
      Scaffold(
        body: ListView(
          children: [
            DownloadQueueCard(manager: m),
            RecommendedSetCard(manager: m, prefs: prefs),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Завантаження призупинено'), findsOneWidget);
    expect(find.textContaining('Збережено 30 МБ з 70 МБ'), findsOneWidget);
    final add = find.text('Додати до черги · 21 МБ');
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pump();
    expect(m.queue, ['map-lvivska', 'map-kyiv']);
    expect(m.paused, isTrue);
    expect(b.started, ['map-lvivska']);
    // Передумали: призупинений пакет можна прибрати з черги.
    await tester.ensureVisible(find.text('Прибрати з черги'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прибрати з черги'));
    await tester.pump();
    expect(m.queue, ['map-kyiv']);
  });

  testWidgets('Черга: прогрес, пауза, помилка без мережі', (tester) async {
    final b = FakeBackend(sampleCatalog);
    final m = DownloadManager(b);
    await m.ensureCatalog();
    m.enqueue(['map-lvivska', recommendedEncyclopediaId]);
    await _pump(
      tester,
      Scaffold(
        body: ListView(
          children: [
            DownloadQueueCard(manager: m),
            RecommendedSetCard(manager: m, prefs: null),
          ],
        ),
      ),
    );
    b.progress('map-lvivska', 30000000, 69814912);
    await tester.pump();
    expect(find.textContaining('43% · 30 МБ з 70 МБ'), findsWidgets);
    expect(find.textContaining('Далі в черзі: 1'), findsOneWidget);
    await _save(tester, 'queue-1');

    await b.fail(
      'map-lvivska',
      'AnyhowException(io: connection reset by peer)',
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Завантаження призупинено'), findsOneWidget);
    expect(find.textContaining('Немає зв’язку'), findsWidgets);
    await _save(tester, 'queue-2-offline');

    await tester.ensureVisible(find.text('Продовжити'));
    await tester.tap(find.text('Продовжити'));
    await tester.pump();
    expect(b.started, ['map-lvivska', 'map-lvivska']);
  });

  testWidgets('Без інтернету каталог пояснює, що робити', (tester) async {
    final b = FakeBackend(sampleCatalog)
      ..catalogError = 'AnyhowException(dns error: failed to lookup address)';
    final m = DownloadManager(b);
    await _pump(
      tester,
      Scaffold(body: RecommendedSetCard(manager: m, prefs: null)),
    );
    expect(find.textContaining('Немає зв’язку'), findsOneWidget);
    expect(find.textContaining('вкладка «Обмін»'), findsOneWidget);
    expect(find.text('Спробувати ще раз'), findsOneWidget);
    await _save(tester, 'offline');
    b.catalogError = null;
    await tester.tap(find.text('Спробувати ще раз'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Знайдіть свою область'), findsOneWidget);
  });

  testWidgets('Помилка каталогу веде до «Отримати з іншого»', (tester) async {
    final b = FakeBackend(sampleCatalog)
      ..catalogError = 'AnyhowException(dns error: failed to lookup address)';
    final m = DownloadManager(b);
    await _pump(tester, Scaffold(body: CatalogProblem(manager: m)));
    await m.ensureCatalog();
    await tester.pump();
    await tester.tap(find.text('Отримати з іншого пристрою'));
    await tester.pump();
    expect(appTabRequest.value, AppTab.share);
    expect(shareReceiveRequest.value, isTrue);
    appTabRequest.value = null;
    shareReceiveRequest.value = false;
  });

  testWidgets('Отримати з іншого: адреса без http:// відкриває каталог', (
    tester,
  ) async {
    final b = FakeBackend(sampleCatalog);
    final m = DownloadManager(b);
    var opened = 0;
    await _pump(
      tester,
      Scaffold(
        body: ListView(
          children: [ReceivePanel(manager: m, onOpenPacks: () => opened++)],
        ),
      ),
    );
    await _save(tester, 'receive');
    await tester.enterText(find.byType(TextField), '192.168.43.1:8642');
    await tester.tap(find.text('Відкрити каталог пристрою'));
    await tester.pump();
    await tester.pump();
    expect(m.catalogUrl, 'http://192.168.43.1:8642');
    expect(m.catalogStatus, CatalogStatus.ready);
    expect(opened, 1);
  });
}
