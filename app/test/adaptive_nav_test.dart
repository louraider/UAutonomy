import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/adaptive_nav.dart';

Future<void> _pump(
  WidgetTester tester,
  double width,
  ValueChanged<int> go,
) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AdaptiveNav(
        selected: 0,
        onSelect: go,
        onSettings: () => go(-1),
        body: const Text('BODY'),
      ),
    ),
  );
}

void main() {
  testWidgets('телефон: нижня панель', (tester) async {
    await _pump(tester, 390, (_) {});
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('вузьке вікно ПК: бічна смуга без розгортання', (tester) async {
    await _pump(tester, 900, (_) {});
    expect(find.byType(NavigationBar), findsNothing);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isFalse);
    expect(rail.labelType, NavigationRailLabelType.all);
  });

  testWidgets('широке вікно ПК: панель з підписами і налаштуваннями', (
    tester,
  ) async {
    final taps = <int>[];
    await _pump(tester, 1280, taps.add);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isTrue);
    await tester.tap(find.text('Карти'));
    await tester.tap(find.byTooltip('Налаштування і відгук'));
    expect(taps, [2, -1]);
    expect(find.text('BODY'), findsOneWidget);
    expect(find.text('Налаштування'), findsOneWidget);
  });

  for (final (width, wide) in [(390.0, false), (1280.0, true)]) {
    testWidgets('екран поверх вкладки, ширина $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final inner = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AdaptiveNav(
            selected: 0,
            onSelect: (_) {},
            onSettings: () {},
            navigatorKey: inner,
            body: const Text('BODY'),
          ),
        ),
      );
      inner.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await tester.pumpAndSettle();
      expect(find.text('BODY'), findsNothing);
      // На ПК меню видно й тут; на телефоні екран на весь дисплей.
      expect(
        find.text('Карти').hitTestable(),
        wide ? findsOneWidget : findsNothing,
      );
      // Звузили вікно: відкритий екран лишається.
      tester.view.physicalSize = Size(wide ? 390 : 1280, 800);
      await tester.pumpAndSettle();
      expect(inner.currentState!.canPop(), isTrue);
    });
  }
}
