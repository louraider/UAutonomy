import 'dart:async';

import 'package:uautonomy/l10n.dart';

/// Тести перевіряють українські тексти, а мова тестового середовища
/// англійська: фіксуємо українську. Англійську перевіряє `l10n_test.dart`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  appLang.value = AppLang.uk;
  await testMain();
}
