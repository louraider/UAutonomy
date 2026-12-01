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
  });
}
