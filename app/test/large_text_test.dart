// Подвоєний системний шрифт на вузькому телефоні: підписи навігації, чипів і
// перемикачів мають бути видні повністю.
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/chat_screen.dart';
import 'package:uautonomy/screens/settings_screen.dart';
import 'package:uautonomy/stats/stats.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/adaptive_nav.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/soft_wrap.dart';

Future<void> _pump(WidgetTester tester, Widget home, double width) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    MaterialApp(theme: buildTheme(Brightness.light), home: home),
  );
  await tester.pumpAndSettle();
}

/// Чи вліз текст: жодне слово не ширше за своє місце, рядки не обрізано.
void _expectWhole(WidgetTester tester, String text) {
  final p = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.text(text), matching: find.byType(RichText)),
  );
  expect(p.didExceedMaxLines, isFalse, reason: text);
  expect(
    p.getMinIntrinsicWidth(double.infinity),
    lessThanOrEqualTo(p.size.width + 0.5),
    reason: text,
  );
  if (!p.softWrap) {
    expect(
      p.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(p.size.width + 0.5),
      reason: text,
    );
  }
}

void main() {
  test('довгі слова мають місця для переносу, короткі ні', () {
    String h(String s) => hyphenate(s).replaceAll('\u00AD', '-');
    expect(h('вибухонебезпечний предмет'), 'вибу-хо-не-без-печ-ний предмет');
    expect(h('водонепроникний'), 'водо-не-про-ник-ний');
    expect(
      h('Наложіть турнікет на 5–7 см вище'),
      'Наложіть турнікет на 5–7 см вище',
    );
  });

  setUpAll(() async {
    // Справжні шрифти: у тестовому всі літери квадратні й удвічі ширші.
    final loader = FontLoader(textFont);
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(
        File('assets/fonts/WixMadeforText-$w.ttf')
            .readAsBytes()
            .then(ByteData.sublistView),
      );
    }
    await loader.load();
  });
  tearDown(() => appLang.value = AppLang.uk);

  for (final width in [320.0, 360.0]) {
    for (final lang in AppLang.values) {
      final tag = '${width.toInt()} px, ${lang.name}';

      testWidgets('нижня панель: $tag', (tester) async {
        appLang.value = lang;
        await _pump(
          tester,
          AdaptiveNav(
            selected: 1,
            onSelect: (_) {},
            onSettings: () {},
            body: const SizedBox(),
          ),
          width,
        );
        expect(tester.takeException(), isNull);
        for (final (_, _, label) in appDestinations) {
          final box = tester.getRect(find.text(label));
          final cell = width / appDestinations.length;
          expect(box.width, lessThanOrEqualTo(cell), reason: label);
          // Не дрібніше за звичайний розмір 12.
          expect(box.height, greaterThan(13), reason: label);
          expect(box.height, lessThan(30), reason: '$label в один рядок');
          _expectWhole(tester, label);
        }
      });

      testWidgets('налаштування: $tag', (tester) async {
        appLang.value = lang;
        await _pump(tester, SettingsScreen(stats: Stats(key: '')), width);
        expect(tester.takeException(), isNull);
        for (final label in ['Українська', 'English', tr('Темна', 'Dark')]) {
          _expectWhole(tester, label);
        }
      });
    }

    testWidgets('джерело під відповіддю не обрізане: $width', (tester) async {
      const title = 'Скільки води запасти і як зберігати';
      await _pump(
        tester,
        Scaffold(
          body: SourceTile(
            number: 1,
            title: title,
            reviewed: false,
            onTap: () {},
          ),
        ),
        width,
      );
      expect(tester.takeException(), isNull);
      _expectWhole(tester, title);
      _expectWhole(tester, 'не перевірено');
    });

    testWidgets('довгий чип переходить на новий рядок: $width', (tester) async {
      const label = 'Поділитися з цього пристрою';
      await _pump(
        tester,
        Scaffold(
          body: Wrap(
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.wifi_tethering),
                label: const ChipText(label),
                selected: true,
                showCheckmark: false,
                onSelected: (_) {},
              ),
            ],
          ),
        ),
        width,
      );
      expect(tester.takeException(), isNull);
      _expectWhole(tester, label);
      final chip = tester.getRect(find.byType(ChoiceChip));
      expect(chip.right, lessThanOrEqualTo(width));
      expect(
        chip.contains(tester.getRect(find.text(label)).bottomLeft),
        isTrue,
      );
    });
  }
}
