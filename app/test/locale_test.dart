// Системні підписи Flutter (кнопка «Назад», меню виділення тексту, підказки
// для читалки екрана) мають бути українською, а не англійською.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/main.dart' show appLocale;

void main() {
  testWidgets('Системні підписи українською', (tester) async {
    late MaterialLocalizations l;
    await tester.pumpWidget(
      MaterialApp(
        locale: appLocale,
        supportedLocales: const [appLocale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) {
            l = MaterialLocalizations.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(l.backButtonTooltip, 'Назад');
    expect(l.copyButtonLabel, isNot('Copy'));
    expect(l.pasteButtonLabel, isNot('Paste'));
    expect(l.modalBarrierDismissLabel, isNot('Dismiss'));
  });
}
